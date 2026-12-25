import XCTest
import UIKit
@testable import Octonaut

@MainActor
final class ReadingAndUploadTests: XCTestCase {
    func testSearchFindsNestedCommentsAndReopensParents() throws {
        let store = OctonautFeatureStore()
        store.comments = CommentCardModel.samples
        store.comments[0].isCollapsed = true
        store.comments[0].children[0].repliesCollapsed = true
        let entries = CommentMatch.index(store.comments)
        let match = try XCTUnwrap(entries.first(where: { $0.matches("NATIVE_BY") }))
        XCTAssertTrue(match.matches("good haptics"))
        XCTAssertEqual(match.path.count, 2)
        XCTAssertFalse(store.visibleComments.contains { $0.id == match.id })
        store.revealComment(path: match.path)
        XCTAssertTrue(store.visibleComments.contains { $0.id == match.id })
        XCTAssertTrue(store.comments[1].isCollapsed)
    }

    func testTranslationTextSkipsImageAddresses() {
        var post = PostCardModel.sample
        post.title = "Olá"
        post.body = "**mundo**\n\n![image](https://i.redd.it/photo.jpg)\n\nfim"
        let text = ReadingText.post(post)
        XCTAssertTrue(text.hasPrefix("Olá"))
        XCTAssertTrue(text.contains("mundo"))
        XCTAssertTrue(text.contains("fim"))
        XCTAssertFalse(text.contains("https://"))
        XCTAssertFalse(text.contains("**"))
    }

    func testPhotoPreparationAndDraft() throws {
        let png = UIGraphicsImageRenderer(size: CGSize(width: 20, height: 30)).pngData { context in
            UIColor.green.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 20, height: 30))
        }
        let prepared = try PostPhoto.prepare(png)
        XCTAssertTrue(prepared.jpeg.starts(with: [0xff, 0xd8, 0xff]))
        XCTAssertThrowsError(try PostPhoto.prepare(Data()))
        let draft = Draft(kind: .post, accountID: AccountID(), title: "Gallery", requiresPhotos: true)
        XCTAssertEqual(DraftRecord(draft: draft).domainValue?.requiresPhotos, true)
    }

    private let jpeg = Data([0xff, 0xd8, 0xff, 0xd9])

    private func submission(count: Int) -> ImageSubmission {
        ImageSubmission(community: "pics", title: "Coast", text: "Body", sendReplies: false,
                        images: Array(repeating: jpeg, count: count))
    }

    func testUploadRejectsUnsafeDestinationsAndInvalidPayloads() throws {
        let base = "reddit-uploaded-media.s3-accelerate.amazonaws.com"
        for url in ["http://\(base)", "https://\(base).example.com", "https://user@\(base)", "https://\(base):81",
                    "https://www.reddit.com", "https://\(base)/another/path"] {
            XCTAssertThrowsError(try RedditImageLease.decode(ImageFixture.lease(url)))
        }
        XCTAssertThrowsError(try submission(count: 0).validate())
        XCTAssertThrowsError(try submission(count: 21).validate())
        XCTAssertThrowsError(try ImageSubmission.checkResponse(Data("{}".utf8)))
        XCTAssertThrowsError(try ImageSubmission.checkResponse(Data(#"{"json":{"errors":[["FAIL"]],"data":{"id":"x"}}}"#.utf8)))
    }

    func testGalleryOrderAndSingleImageFields() throws {
        let first = try RedditImageLease.decode(ImageFixture.lease(id: "one"))
        let second = try RedditImageLease.decode(ImageFixture.lease(id: "two"))
        let one = try submission(count: 1).payload(assets: [first])
        XCTAssertEqual(one.path, "/api/submit")
        XCTAssertEqual(one.fields?["kind"], "image")
        XCTAssertEqual(one.fields?["url"], "https://reddit-uploaded-media.s3-accelerate.amazonaws.com/one.jpg")
        XCTAssertEqual(one.fields?["text"], "Body")
        let many = try submission(count: 2).payload(assets: [second, first])
        XCTAssertEqual(many.path, "/api/submit_gallery_post.json")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(many.json)) as? [String: Any])
        XCTAssertEqual(json["sendreplies"] as? Bool, false)
        let items = try XCTUnwrap(json["items"] as? [[String: String]])
        XCTAssertEqual(items.compactMap { $0["media_id"] }, ["two", "one"])
    }

    func testWebsiteAndUploadRequestsAreIsolated() async throws {
        let account = AccountID()
        let vault = InMemoryCredentialVault(values: [account: RedditCredential(cookieValue: "fixture", modhash: "test")])
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ImageFixture.self]
        let client = URLSessionRedditClient(credentialVault: vault, sessionConfiguration: configuration)
        ImageFixture.reset()
        do {
            try await client.submitImages(submission(count: 1), account: AccountID())
            XCTFail("Missing login")
        } catch RedditClientError.authenticationRequired {}
        XCTAssertTrue(ImageFixture.captured.isEmpty)
        try await client.submitImages(submission(count: 2), account: account)
        let requests = ImageFixture.captured
        XCTAssertEqual(requests.map { $0.url!.path }, ["/api/media/asset.json", "/", "/api/media/asset.json", "/", "/api/submit_gallery_post.json"])
        for request in requests {
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.scheme, "https")
            if request.url?.host == "www.reddit.com" {
                XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), "reddit_session=fixture")
                XCTAssertEqual(request.value(forHTTPHeaderField: "X-Modhash"), "test")
            } else {
                XCTAssertEqual(request.url?.host, "reddit-uploaded-media.s3-accelerate.amazonaws.com")
                for field in ["Cookie", "Authorization", "X-Modhash"] {
                    XCTAssertNil(request.value(forHTTPHeaderField: field))
                }
                XCTAssertTrue(request.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data") == true)
            }
        }
        XCTAssertEqual(requests.last?.value(forHTTPHeaderField: "Content-Type"), "application/json")
    }
}

private final class ImageFixture: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var requests: [URLRequest] = []
    static var captured: [URLRequest] { lock.withLock { requests } }
    static func reset() { lock.withLock { requests.removeAll() } }

    static func lease(_ url: String = "//reddit-uploaded-media.s3-accelerate.amazonaws.com/", id: String = "abc") -> Data {
        Data(#"{"asset":{"asset_id":"\#(id)"},"args":{"action":"\#(url)","fields":[{"name":"key","value":"\#(id).jpg"}]}}"#.utf8)
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.lock.withLock { Self.requests.append(request) }
        let url = request.url!
        let data: Data
        switch url.path {
        case "/api/media/asset.json": data = Self.lease(id: String(Self.captured.count))
        case "/api/submit_gallery_post.json": data = Data(#"{"json":{"errors":[],"data":{"id":"post"}}}"#.utf8)
        default: data = Data()
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
