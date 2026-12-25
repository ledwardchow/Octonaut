import Foundation

enum ImagePostError: LocalizedError {
    case invalid, upload, unconfirmed

    var errorDescription: String? {
        switch self {
        case .invalid: "Choose 1 to 20 photos, a community and a title."
        case .upload: "The image upload failed. Your post was not submitted."
        case .unconfirmed: "Reddit did not confirm the post. Check your profile before trying again."
        }
    }
}

struct ImageSubmission: Sendable {
    let community: String
    let title: String
    let text: String
    let sendReplies: Bool
    let images: [Data]

    func validate() throws {
        guard RedditReportRule.validCommunity(community),
              !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, title.count <= 300,
              (1...20).contains(images.count),
              images.allSatisfy({ $0.starts(with: [0xff, 0xd8, 0xff]) && $0.count <= 20_000_000 }) else {
            throw ImagePostError.invalid
        }
    }

    func payload(assets: [RedditImageLease]) throws -> (path: String, fields: [String: String]?, json: Data?) {
        guard assets.count == images.count, let first = assets.first else { throw ImagePostError.invalid }
        if assets.count == 1 {
            var fields = ["kind": "image", "url": first.mediaURL.absoluteString, "sr": community,
                          "title": title, "sendreplies": String(sendReplies), "api_type": "json"]
            if !text.isEmpty { fields["text"] = text }
            return ("/api/submit", fields, nil)
        }
        var gallery: [String: Any] = [
            "sr": community, "title": title, "sendreplies": sendReplies, "api_type": "json",
            "items": assets.map { ["media_id": $0.id] }
        ]
        if !text.isEmpty { gallery["text"] = text }
        return ("/api/submit_gallery_post.json", nil, try JSONSerialization.data(withJSONObject: gallery))
    }

    static func checkResponse(_ data: Data) throws {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let json = root["json"] as? [String: Any],
              let errors = json["errors"] as? [Any], errors.isEmpty,
              let result = json["data"] as? [String: Any],
              ["id", "name", "url", "websocket_url"].contains(where: { (result[$0] as? String)?.isEmpty == false })
        else { throw ImagePostError.unconfirmed }
    }
}

struct RedditImageLease: Sendable {
    let id: String
    let mediaURL: URL
    private let destination: URL
    private let fields: [Field]

    private struct Field: Decodable, Sendable {
        let name: String
        let value: String
    }

    private struct Response: Decodable {
        struct Asset: Decodable { let asset_id: String }
        struct Args: Decodable { let action: String; let fields: [Field] }
        let asset: Asset
        let args: Args
    }

    static func decode(_ data: Data) throws -> Self {
        guard let lease = try? JSONDecoder().decode(Response.self, from: data) else { throw ImagePostError.upload }
        let action = lease.args.action
        let allowed = ["reddit-uploaded-media.s3-accelerate.amazonaws.com",
                       "reddit-uploaded-media.s3.amazonaws.com",
                       "reddit-uploaded-media.s3.us-west-2.amazonaws.com"]
        guard let url = URL(string: action.hasPrefix("//") ? "https:" + action : action),
              url.scheme == "https", let host = url.host, allowed.contains(host),
              url.user == nil, url.password == nil, url.port == nil, url.query == nil, url.fragment == nil,
              url.path.isEmpty || url.path == "/",
              !lease.asset.asset_id.isEmpty,
              lease.args.fields.allSatisfy({ $0.name.range(of: #"^[a-zA-Z0-9_.-]+\z"#, options: .regularExpression) != nil }),
              let key = lease.args.fields.first(where: { $0.name == "key" })?.value,
              !key.isEmpty, !key.contains(".."), !key.hasPrefix("/") else { throw ImagePostError.upload }
        return Self(id: lease.asset.asset_id, mediaURL: url.appendingPathComponent(key), destination: url, fields: lease.args.fields)
    }

    func request(image: Data) throws -> URLRequest {
        let boundary = UUID().uuidString
        var body = Data()
        for field in fields {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(field.name)\"\r\n\r\n\(field.value)\r\n".utf8))
        }
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"file\"; filename=\"photo.jpg\"\r\nContent-Type: image/jpeg\r\n\r\n".utf8))
        body.append(image)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        var request = URLRequest(url: destination)
        request.httpMethod = "POST"
        request.httpShouldHandleCookies = false
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = body
        return request
    }
}

final class RejectUploadRedirects: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
