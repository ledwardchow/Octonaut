import Foundation

enum RedditGraphQLRichText {
    static func decode(_ content: [String: RedditJSONValue], thingID: String) -> RichText? {
        let shortID = thingID.hasPrefix("t1_") || thingID.hasPrefix("t3_") ? String(thingID.dropFirst(3)) : thingID
        let markdown = content["markdown"]?.stringValue ?? ""
        let html = content["html"]?.stringValue
        let document = richTextDocument(content["richtext"]) ?? []
        let renderer = Renderer(media: content["richtextMedia"], thingID: shortID)
        let structured = renderer.blocks(document)
        let hasBody = !structured.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

        // Reddit's document carries image positions and formatting that Markdown can omit.
        // Only consult the other representations when the document lost content.
        let missingLink = markdown.contains("](") && !structured.contains("](")
        let missingCaption = renderer.onlyImages && RedditPostMarkdown.hasImageLabel(markdown)
            && markdown.split(whereSeparator: \.isWhitespace).contains { $0 != "img" && !$0.hasPrefix("![") }
        let missingImage = renderer.imageCount == 0 && (markdown.contains("![img]") || markdown.contains("![gif]"))
        if hasBody && !renderer.incomplete && !missingLink && !missingCaption && !missingImage {
            return RichText(plainText: structured)
        }

        let resolved = RedditPostMarkdown.resolvingMediaReferences(
            in: markdown, html: html, singleMediaID: hasBody ? nil : renderer.singleMediaID
        ) { id, isGIF in
            renderer.mediaURL(id: id, isGIF: isGIF) ?? renderer.embeddedImages[id]
        }
        if renderer.incomplete && renderer.imageCount > 0 {
            // Keep usable siblings when the alternative also lacks an image.
            let recovered = RedditPostMarkdown.images(in: RedditPostMarkdown.blocks(from: resolved))
            if recovered.count < renderer.imageCount {
                if renderer.imageCount == 1, renderer.onlyImages, let html,
                   let image = RedditPostMarkdown.imageOnlyHTML(html) { return RichText(plainText: image) }
                return RichText(plainText: structured)
            }
        }
        if !resolved.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return RichText(plainText: resolved) }
        if hasBody { return RichText(plainText: structured) }
        if let html, let image = RedditPostMarkdown.imageOnlyHTML(html) { return RichText(plainText: image) }
        return nil
    }

    private static func richTextDocument(_ value: RedditJSONValue?) -> [RedditJSONValue]? {
        if let string = value?.stringValue {
            let rich = try? JSONDecoder().decode([String: RedditJSONValue].self, from: Data(string.utf8))
            return rich?["document"]?.arrayValue
        }
        return value?.objectValue?["document"]?.arrayValue
    }

    private final class Renderer {
        private let mediaByID: [String: RedditJSONValue]
        private let thingID: String
        private(set) var embeddedImages: [String: URL] = [:]
        private(set) var incomplete = false
        private(set) var imageCount = 0
        private var hasText = false
        var onlyImages: Bool { imageCount > 0 && !hasText }

        init(media: RedditJSONValue?, thingID: String) {
            self.thingID = thingID
            var index = media?.objectValue ?? [:]
            for asset in media?.arrayValue ?? [] {
                if let id = asset.objectValue?["id"]?.stringValue, index[id] == nil { index[id] = asset }
            }
            mediaByID = index
        }

        var singleMediaID: String? { mediaByID.count == 1 ? mediaByID.keys.first : nil }

        func blocks(_ values: [RedditJSONValue]) -> String {
            values.compactMap { value -> String? in
                guard let node = value.objectValue else { incomplete = true; return nil }
                switch node["e"]?.stringValue {
                case "par": return inline(node["c"]?.arrayValue ?? [])
                case "h":
                    let level = min(max(Int(node["l"]?.numberValue ?? 1), 1), 6)
                    return String(repeating: "#", count: level) + " " + inline(node["c"]?.arrayValue ?? [])
                case "blockquote":
                    return blocks(node["c"]?.arrayValue ?? []).split(separator: "\n", omittingEmptySubsequences: false)
                        .map { "> " + $0 }.joined(separator: "\n")
                case "list":
                    let ordered = node["o"]?.boolValue == true
                    return (node["c"]?.arrayValue ?? []).enumerated().compactMap { index, item -> String? in
                        guard let child = item.objectValue else { return nil }
                        let contents = child["c"]?.arrayValue ?? []
                        let text: String
                        if contents.count == 1, contents[0].objectValue?["e"]?.stringValue == "par" {
                            text = inline(contents[0].objectValue?["c"]?.arrayValue ?? [])
                        } else {
                            text = blocks(contents)
                        }
                        let prefix = ordered ? "\(index + 1). " : "- "
                        return prefix + text.replacingOccurrences(of: "\n", with: "\n  ")
                    }.joined(separator: "\n")
                case "li": return blocks(node["c"]?.arrayValue ?? [])
                case "code":
                    let lines = node["c"]?.arrayValue?.compactMap { $0.objectValue?["t"]?.stringValue } ?? []
                    let code = lines.joined(separator: "\n")
                    let fence = String(repeating: "`", count: max(3, longestBacktickRun(code) + 1))
                    return "\(fence)\n\(code)\n\(fence)"
                case "table": return table(node)
                case "img", "gif", "video": return mediaMarkdown(node)
                case "hr": return "---"
                default:
                    incomplete = true
                    if let children = node["c"]?.arrayValue { return inline(children) }
                    return escaped(node["t"]?.stringValue ?? "")
                }
            }.filter { !$0.isEmpty }.joined(separator: "\n\n")
        }

        func inline(_ values: [RedditJSONValue]) -> String {
            values.compactMap { value -> String? in
                guard let node = value.objectValue else { incomplete = true; return nil }
                switch node["e"]?.stringValue {
                case "text": return formatted(node)
                case "link":
                    let label = formatted(node)
                    guard let target = safeURL(node["u"]?.stringValue) else { return label }
                    return "[\(label)](\(target.absoluteString.replacingOccurrences(of: ")", with: "%29")))"
                case "r/", "u/":
                    let name = (node["e"]?.stringValue ?? "") + (node["t"]?.stringValue ?? "")
                    return "[\(node["l"]?.boolValue == true ? "/" : "")\(escaped(name))](https://www.reddit.com/\(name))"
                case "spoilertext": return ">!\(inline(node["c"]?.arrayValue ?? []))!<"
                case "br": return "  \n"
                case "img", "gif", "video": return mediaMarkdown(node)
                default:
                    incomplete = true
                    return escaped(node["t"]?.stringValue ?? "")
                }
            }.joined()
        }

        func formatted(_ node: [String: RedditJSONValue]) -> String {
            let characters = Array((node["t"]?.stringValue ?? "").unicodeScalars).map(String.init)
            guard !characters.isEmpty else { return "" }
            hasText = true
            var flags = Array(repeating: 0, count: characters.count)
            for format in node["f"]?.arrayValue ?? [] {
                guard let parts = format.arrayValue, parts.count >= 3,
                      let bits = parts[0].numberValue.map(Int.init),
                      let offset = parts[1].numberValue.map(Int.init),
                      let length = parts[2].numberValue.map(Int.init),
                      offset >= 0, length > 0, offset <= characters.count,
                      length <= characters.count - offset else { continue }
                for index in offset..<(offset + length) { flags[index] |= bits }
            }
            var result = ""
            var start = 0
            while start < characters.count {
                var end = start + 1
                while end < characters.count && flags[end] == flags[start] { end += 1 }
                let raw = characters[start..<end].joined()
                let bits = flags[start]
                var part = escaped(raw)
                if bits & 64 != 0 { part = "`\(raw.replacingOccurrences(of: "`", with: "\\`"))`" }
                if bits & 8 != 0 { part = "~~\(part)~~" }
                if bits & 2 != 0 { part = "*\(part)*" }
                if bits & 1 != 0 { part = "**\(part)**" }
                result += part
                start = end
            }
            return result
        }

        func table(_ node: [String: RedditJSONValue]) -> String {
            let headers = node["h"]?.arrayValue ?? []
            guard !headers.isEmpty else { return "" }
            let head = headers.map { cell in inline(cell.objectValue?["c"]?.arrayValue ?? []).replacingOccurrences(of: "|", with: "\\|") }
            let alignment = headers.map { cell -> String in
                switch cell.objectValue?["a"]?.stringValue {
                case "C": return ":---:"
                case "R": return "---:"
                default: return "---"
                }
            }
            let rows = (node["c"]?.arrayValue ?? []).map { row in
                let cells = row.arrayValue ?? []
                return "| " + cells.map { cell in inline(cell.objectValue?["c"]?.arrayValue ?? []).replacingOccurrences(of: "|", with: "\\|") }.joined(separator: " | ") + " |"
            }
            return (["| " + head.joined(separator: " | ") + " |", "| " + alignment.joined(separator: " | ") + " |"] + rows).joined(separator: "\n")
        }

        func mediaMarkdown(_ node: [String: RedditJSONValue]) -> String {
            if node["e"]?.stringValue == "video" {
                guard let id = node["id"]?.stringValue else { incomplete = true; return "" }
                let url = "https://reddit.com/link/\(thingID)/video/\(id)/player"
                return "[Video](\(url))"
            }
            imageCount += 1
            let isGIF = node["e"]?.stringValue == "gif"
            let id = node["id"]?.stringValue
            let direct = node["mediaUrl"]?.stringValue.flatMap(RedditPostMarkdown.redditImageURL(from:))
            if let id, let direct { embeddedImages[id] = direct }
            let asset = id.flatMap { mediaURL(id: $0, isGIF: isGIF) }
            let attachment = id == nil ? singleMediaID.flatMap { mediaURL(id: $0, isGIF: isGIF) } : nil
            if let url = asset ?? direct ?? attachment {
                return RedditPostMarkdown.mediaLink(label: isGIF ? "GIF" : "Image", url: url)
            }

            // A real URL from Markdown or HTML should take priority over a guessed extension.
            incomplete = true
            if !isGIF, let id, let guess = RedditPostMarkdown.uploadedImageURL(id: id) {
                return RedditPostMarkdown.mediaLink(label: "Image", url: guess)
            }
            return "Image unavailable"
        }

        func mediaURL(id: String, isGIF: Bool) -> URL? {
            if isGIF, let url = RedditPostMarkdown.giphyURL(id: id) { return url }
            let entry = mediaByID[id]?.objectValue
            let sizes = ["original", "xxxlarge", "xxlarge", "xlarge", "large", "medium", "small"]
            let entries = [entry, entry?["media"]?.objectValue].compactMap { $0 }
            let variants = entries.flatMap { item in sizes.compactMap { item[$0]?.objectValue } }
            let sources = entries + variants
            if isGIF, let animated = sources.lazy.compactMap({
                $0["gif"]?.stringValue.flatMap(RedditPostMarkdown.redditImageURL(from:))
            }).first {
                return animated
            }
            for source in variants + entries {
                let candidates = [source["url"], source["mediaUrl"], source["s"]?.objectValue?["u"]]
                for candidate in candidates {
                    if let raw = candidate?.stringValue, let url = RedditPostMarkdown.redditImageURL(from: raw) {
                        return url
                    }
                }
            }
            return nil
        }

        func safeURL(_ source: String?) -> URL? {
            guard let source, let url = URL(string: source),
                  ["https", "http"].contains(url.scheme?.lowercased() ?? "") else { return nil }
            return url
        }

        func escaped(_ value: String) -> String {
            value.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "*", with: "\\*")
                .replacingOccurrences(of: "_", with: "\\_")
                .replacingOccurrences(of: "[", with: "\\[")
                .replacingOccurrences(of: "]", with: "\\]")
                .replacingOccurrences(of: "`", with: "\\`")
        }

        func longestBacktickRun(_ value: String) -> Int {
            value.split(separator: "`", omittingEmptySubsequences: false).count - 1
        }
    }
}
