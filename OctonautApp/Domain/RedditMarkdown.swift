import ImageIO
import SwiftUI
import UniformTypeIdentifiers

struct RedditMarkdownTable: Equatable {
    let headers: [String]
    let rows: [[String]]
}

struct RedditMarkdownImage: Hashable, Sendable {
    let url: URL
    let altText: String?
}

enum RedditMarkdownBlock: Equatable {
    case text(String)
    case table(RedditMarkdownTable)
    case image(RedditMarkdownImage)
    case gallery([RedditMarkdownImage])

    var hasMedia: Bool {
        switch self {
        case .image, .gallery: true
        case .text, .table: false
        }
    }
}

struct RedditMarkdownView: View {
    private let blocks: [RedditMarkdownBlock]
    private let hidesMedia: Bool
    private let maximumImageHeight: CGFloat
    @State private var revealsMedia = false

    init(source: String, hidesMedia: Bool = false, groupsImages: Bool = false) {
        let blocks = RedditPostMarkdown.blocks(from: source)
        self.blocks = groupsImages ? RedditPostMarkdown.groupingAdjacentImages(in: blocks) : blocks
        self.hidesMedia = hidesMedia
        self.maximumImageHeight = 520
    }

    init(image: RedditMarkdownImage, hidesMedia: Bool, maximumImageHeight: CGFloat = 260) {
        self.blocks = [.image(image)]
        self.hidesMedia = hidesMedia
        self.maximumImageHeight = maximumImageHeight
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            let firstImage = blocks.firstIndex(where: \.hasMedia)
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                if hidesMedia && !revealsMedia && block.hasMedia {
                    if index == firstImage {
                        Button("Reveal media", systemImage: "eye.slash") { revealsMedia = true }
                            .buttonStyle(.bordered)
                    }
                } else {
                    switch block {
                    case .text(let text):
                        RedditSpoilerText(source: text)
                            .id(text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    case .table(let table):
                        RedditMarkdownTableView(table: table)
                    case .image(let image):
                        RedditMarkdownImageView(image: image, maximumHeight: maximumImageHeight)
                            .id(image)
                    case .gallery(let images):
                        RedditMarkdownGallery(images: images, height: min(320, maximumImageHeight))
                            .id(images)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct RedditMarkdownGallery: View {
    let images: [RedditMarkdownImage]
    let height: CGFloat
    @State private var selectedPage: Int? = 0

    private var page: Int { selectedPage ?? 0 }

    var body: some View {
        VStack(spacing: 4) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(images.indices, id: \.self) { index in
                        RedditMarkdownImageView(image: images[index], maximumHeight: height)
                            .containerRelativeFrame(.horizontal)
                            .id(index)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $selectedPage)
            .scrollIndicators(.hidden)
            .frame(height: height)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            HStack(spacing: 12) {
                Button("Previous image", systemImage: "chevron.left") {
                    withAnimation { selectedPage = page - 1 }
                }
                .disabled(page == 0)
                Text("\(page + 1) of \(images.count)")
                    .font(.caption.monospacedDigit())
                    .accessibilityLabel("Image \(page + 1) of \(images.count)")
                Button("Next image", systemImage: "chevron.right") {
                    withAnimation { selectedPage = page + 1 }
                }
                .disabled(page == images.count - 1)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.bordered)
        }
    }
}

/// Hidden content is replaced, so selection and accessibility cannot disclose it.
private struct RedditSpoilerText: View {
    let source: String
    @State private var revealed: Set<Int> = []

    var body: some View {
        Text(RedditPostMarkdown.attributedString(from: source, revealedSpoilers: revealed))
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "octonaut-spoiler" else { return .systemAction }
                if let index = Int(url.host ?? "") {
                    revealed.insert(index)
                }
                return .handled
            })
    }
}

private struct RedditMarkdownImageView: View {
    let image: RedditMarkdownImage
    let maximumHeight: CGFloat

    var body: some View {
        Link(destination: image.url) {
            RedditMarkdownImageContent(url: image.url, maximumHeight: maximumHeight)
                .background(Color.secondary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(image.altText ?? "Linked Reddit image")
        .accessibilityHint("Opens the image")
    }
}

private struct RedditMarkdownImageContent: View {
    let url: URL
    let maximumHeight: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var isVisible = true
    @State private var frame: CGImage?
    @State private var failed = false
    @State private var frames: RedditImageFrames?

    private var animates: Bool { isVisible && !reduceMotion && scenePhase == .active }

    var body: some View {
        Group {
            if let frame {
                Image(decorative: frame, scale: 1)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: maximumHeight, alignment: .leading)
            } else if failed {
                Label("Image unavailable", systemImage: "photo").padding(12)
            } else {
                ProgressView().frame(maxWidth: .infinity, minHeight: min(180, maximumHeight))
            }
        }
        .onScrollVisibilityChange { isVisible = $0 }
        .task {
#if DEBUG && os(iOS)
            if ProcessInfo.processInfo.environment["OCTONAUT_SCREENSHOT"] == "comment-images",
               url.absoluteString == "https://i.redd.it/octonaut-comment-fixture.png" {
                frame = URL(string: "octonaut-screenshot://landscape-sizing")
                    .flatMap { OctonautImageCache.cachedImage(for: $0)?.cgImage }
                failed = frame == nil
                return
            }
#endif
            do {
                var request = URLRequest(url: url)
                request.httpShouldHandleCookies = false
                let (data, response) = try await URLSession.shared.data(for: request)
                guard (response as? HTTPURLResponse).map({ (200..<300).contains($0.statusCode) }) == true,
                      let decoded = RedditImageFrames(data: data),
                      let first = await decoded.frame(at: 0) else {
                    failed = true
                    return
                }
                try Task.checkCancellation()
                frame = first.image
                if decoded.count > 1 { frames = decoded }
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
        .task(id: animates ? frames?.id : nil) {
            guard animates, let frames else { return }
            var index = 0
            while !Task.isCancelled, let next = await frames.frame(at: index) {
                if Task.isCancelled { return }
                frame = next.image
                do { try await Task.sleep(for: next.delay) } catch { return }
                index = (index + 1) % frames.count
            }
        }
    }
}

actor RedditImageFrames {
    let id = UUID()
    let count: Int
    private let source: CGImageSource

    init?(data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        self.source = source
        let frameCount = CGImageSourceGetCount(source)
        self.count = CGImageSourceGetType(source) == (UTType.gif.identifier as CFString)
            ? frameCount : min(frameCount, 1)
    }

    func frame(at index: Int) -> (image: CGImage, delay: Duration)? {
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1040,
            kCGImageSourceShouldCacheImmediately: true,
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, index, options) else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
        let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Double]
        let delay = gif?[kCGImagePropertyGIFUnclampedDelayTime] ?? gif?[kCGImagePropertyGIFDelayTime] ?? 0.1
        return (image, .seconds(delay.isFinite && delay >= 0.02 ? delay : 0.1))
    }
}

private struct RedditMarkdownTableView: View {
    let table: RedditMarkdownTable

    var body: some View {
        let columnWidths = table.headers.indices.map(columnWidth(at:))
        ScrollView(.horizontal) {
            VStack(spacing: 0) {
                row(table.headers, columnWidths: columnWidths, isHeader: true)
                ForEach(table.rows.indices, id: \.self) { rowIndex in
                    row(table.rows[rowIndex], columnWidths: columnWidths)
                }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.secondary.opacity(0.35), lineWidth: 0.5)
            }
            .clipShape(RoundedRectangle(cornerRadius: 6))
        }
        .scrollIndicators(.visible)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Table with \(table.headers.count) columns and \(table.rows.count) rows")
    }

    private func value(at index: Int, in row: [String]) -> String {
        row.indices.contains(index) ? row[index] : ""
    }

    private func columnWidth(at index: Int) -> CGFloat {
        let longestCell = table.rows.map { value(at: index, in: $0).count }.max() ?? 0
        let characterCount = max(table.headers[index].count, longestCell)
        return min(320, max(88, CGFloat(characterCount) * 8 + 16))
    }

    private func row(
        _ values: [String],
        columnWidths: [CGFloat],
        isHeader: Bool = false
    ) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(table.headers.indices, id: \.self) { index in
                cell(
                    value(at: index, in: values),
                    width: columnWidths[index],
                    isHeader: isHeader
                )
            }
        }
        .background(isHeader ? Color.secondary.opacity(0.14) : Color.clear)
        .overlay {
            GeometryReader { geometry in
                Path { path in
                    path.move(to: CGPoint(x: 0, y: geometry.size.height))
                    path.addLine(to: CGPoint(x: geometry.size.width, y: geometry.size.height))
                    var x: CGFloat = 0
                    for width in columnWidths.dropLast() {
                        x += width + 16
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x, y: geometry.size.height))
                    }
                }
                .stroke(Color.secondary.opacity(0.22), lineWidth: 0.5)
            }
            .allowsHitTesting(false)
        }
    }

    private func cell(_ source: String, width: CGFloat, isHeader: Bool = false) -> some View {
        RedditSpoilerText(source: source)
            .id(source)
            .fontWeight(isHeader ? .semibold : .regular)
            .frame(width: width, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
    }
}

/// Converts the Markdown returned by Reddit into text SwiftUI can render on every platform.
enum RedditPostMarkdown {
    static func previewText(from source: String, maxCharacters: Int = 240) -> String {
        previewText(in: blocks(from: source), maxCharacters: maxCharacters)
    }

    static func previewText(in blocks: [RedditMarkdownBlock], maxCharacters: Int = 240) -> String {
        for block in blocks {
            guard case .text(let text) = block else { continue }
            let rendered = String(attributedString(from: text).characters)
            let preview = rendered.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !preview.isEmpty else { continue }
            guard preview.count > maxCharacters else { return preview }
            return String(preview.prefix(maxCharacters)) + "…"
        }
        return ""
    }

    static func images(in blocks: [RedditMarkdownBlock]) -> [RedditMarkdownImage] {
        blocks.compactMap { if case .image(let image) = $0 { image } else { nil } }
    }

    static func groupingAdjacentImages(in blocks: [RedditMarkdownBlock]) -> [RedditMarkdownBlock] {
        var result: [RedditMarkdownBlock] = []
        var images: [RedditMarkdownImage] = []

        func appendImages() {
            if images.count == 1, let image = images.first {
                result.append(.image(image))
            } else if images.count > 1 {
                result.append(.gallery(images))
            }
            images.removeAll(keepingCapacity: true)
        }

        for block in blocks {
            switch block {
            case .image(let image):
                images.append(image)
            case .text(let text) where text.allSatisfy(\.isWhitespace):
                continue
            default:
                appendImages()
                result.append(block)
            }
        }
        appendImages()
        return result
    }

    static func hasImageLabel(_ text: String) -> Bool {
        text.contains("img") && text.split(whereSeparator: \.isWhitespace).contains("img")
    }

    // Mark actual image nodes so a literal "img" elsewhere in the comment stays text.
    private struct ImageLabels {
        private var links: [String: String] = [:]

        mutating func mark(_ link: String) -> String {
            let marker = UUID().uuidString
            links[marker] = link
            return marker
        }

        func replacing(in markdown: String, matching structured: String) -> String? {
            guard !links.isEmpty else { return nil }
            let trimmed = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
            let words = trimmed.split(whereSeparator: \.isWhitespace)
            let nodes = structured.split(whereSeparator: \.isWhitespace)
            guard words.count == nodes.count else { return nil }
            var result = ""
            var cursor = trimmed.startIndex
            for (word, node) in zip(words, nodes) where word != node {
                guard let image = links[String(node)] else { return nil }
                // Another image in this comment may already be resolved from Markdown.
                if word == image || word == image.replacingOccurrences(of: "![Image](", with: "![img](") { continue }
                guard word == "img" else { return nil }
                result += trimmed[cursor..<word.startIndex]
                result += image
                cursor = word.endIndex
            }
            result += trimmed[cursor...]
            return result
        }
    }

    static func resolvingMediaReferences(
        in markdown: String,
        html: String? = nil,
        singleMediaID: String? = nil,
        lookup: (String, Bool) -> URL?
    ) -> String {
        let standalone = markdown.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasCaptionedImage = html != nil && hasImageLabel(markdown)
        guard standalone == "img" || hasCaptionedImage || markdown.contains("![img]") || markdown.contains("![gif]")
                || markdown.contains("Processing img ") else { return markdown }
        let markup = html.map(decodedMarkup)
        let images = markup.map(imageURLs(inHTML:)) ?? []
        if standalone == "img" {
            if let id = singleMediaID, let source = lookup(id, false),
               let url = redditImageURL(from: source.absoluteString) {
                return mediaLink(label: "Image", url: url)
            }
            if let markup, let matched = matchingImages(in: markup, markdown: markdown) { return matched }
            guard let url = images.first, images.allSatisfy({ $0 == url }) else { return markdown }
            return mediaLink(label: "Image", url: url)
        }
        var activeFence: Fence?
        let lines = markdown.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        let resolved = lines.map { line in
            if let fence = activeFence {
                if isClosingFence(line, matching: fence) { activeFence = nil }
                return line
            }
            if let fence = openingFence(in: line) {
                activeFence = fence
                return line
            }
            let range = NSRange(line.startIndex..., in: line)
            var result = line
            for match in mediaReferenceRegex.matches(in: line, range: range).reversed() {
                let reference = Range(match.range(at: 3), in: line)
                guard let idRange = reference ?? Range(match.range(at: 4), in: line) else { continue }
                let id = String(line[idRange])
                let isGIF = Range(match.range(at: 2), in: line).map { line[$0] == "gif" } ?? false
                // Prefer the supplied format and preview parameters over a guessed JPEG.
                let url = lookup(id, isGIF).flatMap { redditImageURL(from: $0.absoluteString) }
                    ?? images.first {
                        let name = $0.deletingPathExtension().lastPathComponent
                        return name == id || name.hasSuffix("-v0-" + id)
                    }
                    ?? (reference != nil && !isGIF ? uploadedImageURL(id: id) : nil)
                guard let url else { continue }
                if let range = Range(match.range(at: 3), in: result) {
                    result.replaceSubrange(range, with: url.absoluteString.replacingOccurrences(of: ")", with: "%29"))
                } else if let range = Range(match.range, in: result) {
                    result.replaceSubrange(range, with: mediaLink(label: "Image", url: url))
                }
            }
            return result
        }.joined(separator: "\n")
        if hasCaptionedImage, let markup, let matched = matchingImages(in: markup, markdown: resolved) {
            return matched
        }
        return resolved
    }

    // Some responses contain only the upload ID, without a media entry.
    static func uploadedImageURL(id: String) -> URL? {
        guard (12...13).contains(id.utf8.count), id.utf8.allSatisfy({
            (48...57).contains($0) || (97...122).contains($0)
        }) else { return nil }
        return URL(string: "https://i.redd.it/\(id).jpeg")
    }

    static func giphyURL(id: String) -> URL? {
        guard id.hasPrefix("giphy|") else { return nil }
        let gifID = id.dropFirst("giphy|".count)
        guard !gifID.isEmpty, gifID.utf8.allSatisfy({
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0)
        }) else { return nil }
        return URL(string: "https://media.giphy.com/media/\(gifID)/giphy.gif")
    }

    static func mediaLink(label: String, url: URL) -> String {
        "![\(label)](\(url.absoluteString.replacingOccurrences(of: ")", with: "%29")))"
    }

    // The first two alternatives consume escaped characters and inline code.
    private static let mediaReferenceRegex = try! NSRegularExpression(
        pattern: #"\\.|(?<!\x60)(\x60+)(?!\x60).*?(?<!\x60)\1(?!\x60)|!\[(img|gif)\]\(([A-Za-z0-9_|-]+)(?:[ \t]+"(?:[^"\\]|\\.)*")?\)|\bProcessing img ([A-Za-z0-9_-]+)\.\.\."#
    )

    private static let htmlImageLinkRegex = try! NSRegularExpression(
        pattern: #"<(?:img|a)\b[^<>]*?\s(?:src|href)\s*=\s*(["'])(.*?)\1"#,
        options: .caseInsensitive
    )

    static func imageOnlyHTML(_ html: String) -> String? {
        matchingImages(in: decodedMarkup(html), markdown: nil)
    }

    private static let htmlImageTag = try! NSRegularExpression(pattern: #"(?i)<img\b[^>]*>"#)

    private static func matchingImages(in html: String, markdown: String?) -> String? {
        guard !html.localizedCaseInsensitiveContains("spoiler"),
              !html.localizedCaseInsensitiveContains("<code"),
              !html.localizedCaseInsensitiveContains("<pre") else { return nil }
        var labels = ImageLabels()
        var tagged = ""
        var cursor = html.startIndex
        var images: [String] = []
        for match in htmlImageTag.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let range = Range(match.range, in: html),
                  let url = imageURLs(inHTML: String(html[range])).first else { return nil }
            let link = mediaLink(label: "Image", url: url)
            images.append(link)
            tagged += html[cursor..<range.lowerBound]
            tagged += " " + labels.mark(link) + " "
            cursor = range.upperBound
        }
        guard !images.isEmpty else { return nil }
        tagged += html[cursor...]
        let text = tagged.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
        if let markdown { return labels.replacing(in: markdown, matching: text) }
        guard text.split(whereSeparator: \.isWhitespace).count == images.count else { return nil }
        return images.joined(separator: "\n\n")
    }

    private static func decodedMarkup(_ html: String) -> String {
        // Some website responses escape the markup surrounding the image link.
        return html.contains("<") ? html : html
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func imageURLs(inHTML markup: String) -> [URL] {
        return htmlImageLinkRegex.matches(in: markup, range: NSRange(markup.startIndex..., in: markup)).compactMap {
            guard let range = Range($0.range(at: 2), in: markup) else { return nil }
            return redditImageURL(from: String(markup[range]))
        }
    }

    static func blocks(from source: String) -> [RedditMarkdownBlock] {
        guard !source.isEmpty else { return [] }
        let lines = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        var result: [RedditMarkdownBlock] = []
        var textLines: [String] = []
        var index = 0

        func flushText() {
            guard !textLines.isEmpty else { return }
            result.append(.text(textLines.joined(separator: "\n")))
            textLines.removeAll(keepingCapacity: true)
        }

        while index < lines.count {
            guard index + 1 < lines.count,
                  let headers = tableCells(in: lines[index]),
                  headers.count >= 2,
                  isTableSeparator(lines[index + 1], expectedColumns: headers.count) else {
                textLines.append(lines[index])
                index += 1
                continue
            }

            flushText()
            index += 2
            var rows: [[String]] = []
            while index < lines.count,
                  !lines[index].trimmingCharacters(in: .whitespaces).isEmpty,
                  let cells = tableCells(in: lines[index]),
                  cells.count >= 2 {
                rows.append(cells)
                index += 1
            }
            result.append(.table(RedditMarkdownTable(headers: headers, rows: rows)))
        }
        flushText()
        return result.flatMap(expandingImageLinks(in:))
    }

    private static func expandingImageLinks(
        in block: RedditMarkdownBlock
    ) -> [RedditMarkdownBlock] {
        guard case .text(let source) = block else { return [block] }

        let lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var expanded: [RedditMarkdownBlock] = []
        var activeFence: Fence?

        for (index, line) in lines.enumerated() {
            let lineWithSeparator = index < lines.count - 1 ? line + "\n" : line
            if let fence = activeFence {
                appendText(lineWithSeparator, to: &expanded)
                if isClosingFence(line, matching: fence) {
                    activeFence = nil
                }
            } else if let fence = openingFence(in: line) {
                appendText(lineWithSeparator, to: &expanded)
                activeFence = fence
            } else {
                appendImageLinks(in: lineWithSeparator, to: &expanded)
            }
        }
        return expanded
    }

    private static func appendImageLinks(
        in source: String,
        to blocks: inout [RedditMarkdownBlock]
    ) {
        // Keep spoiler contents in text until the user reveals them.
        let spoilers = spoilerRanges(in: source)

        let sourceRange = NSRange(source.startIndex..., in: source)
        var cursor = source.startIndex
        for match in imageLinkRegex.matches(in: source, range: sourceRange) {
            guard let matchRange = Range(match.range, in: source),
                  !spoilers.contains(where: { $0.overlaps(matchRange) }) else { continue }
            let rawURL: String
            let altText: String?
            if match.range(at: 2).location != NSNotFound,
               let urlRange = Range(match.range(at: 2), in: source) {
                rawURL = String(source[urlRange])
                altText = Range(match.range(at: 1), in: source).map {
                    String(source[$0]).trimmingCharacters(in: .whitespacesAndNewlines)
                }
            } else {
                rawURL = String(source[matchRange]).trimmingCharacters(in: trailingURLPunctuation)
                altText = nil
            }

            guard let url = redditImageURL(from: rawURL) else { continue }
            appendText(String(source[cursor..<matchRange.lowerBound]), to: &blocks)
            blocks.append(.image(RedditMarkdownImage(
                url: url,
                altText: altText?.isEmpty == false ? altText : nil
            )))
            cursor = source.index(matchRange.lowerBound, offsetBy: rawURL.count)
            if match.range(at: 2).location != NSNotFound {
                cursor = matchRange.upperBound
            }
        }
        appendText(String(source[cursor...]), to: &blocks)
    }

    private static func appendText(
        _ text: String,
        to blocks: inout [RedditMarkdownBlock]
    ) {
        guard !text.isEmpty else { return }
        if case .text(let existing) = blocks.last {
            blocks[blocks.count - 1] = .text(existing + text)
        } else {
            blocks.append(.text(text))
        }
    }

    private static let trailingURLPunctuation = CharacterSet(charactersIn: ".,;:!?")

    private static let imageLinkRegex: NSRegularExpression = {
        do {
            return try NSRegularExpression(
                pattern: #"!?\[([^\]\r\n]*)\]\((https://[^)\s]+)(?:[ \t]+"(?:[^"\\]|\\.)*")?\)|https://[^\s<>()]+"#
            )
        } catch {
            fatalError("Invalid imageLinkRegex pattern: \(error)")
        }
    }()

    private static let shouldJoinLinkRegex: NSRegularExpression = {
        do {
            return try NSRegularExpression(
                pattern: #"(?:\[[^\]\r\n]+\]\([^)]+\)|https?://[^\s<>]+)$"#
            )
        } catch {
            fatalError("Invalid shouldJoinLinkRegex pattern: \(error)")
        }
    }()

    private static let atxTrailingHeadingRegex: NSRegularExpression = {
        do {
            return try NSRegularExpression(pattern: #"[ \t]+#+[ \t]*$"#)
        } catch {
            fatalError("Invalid atxTrailingHeadingRegex pattern: \(error)")
        }
    }()

    private static let linkSpacingRegex1: NSRegularExpression = {
        do {
            return try NSRegularExpression(
                pattern: #"(\[[^\]\r\n]+\]\([^)]+\))[\r\n]*(?=[\p{L}\p{N}])"#
            )
        } catch {
            fatalError("Invalid linkSpacingRegex1 pattern: \(error)")
        }
    }()

    private static let linkSpacingRegex2: NSRegularExpression = {
        do {
            return try NSRegularExpression(
                pattern: #"(https?://[^\s<>]+)[\r\n]+(?=[\p{L}\p{N}])"#
            )
        } catch {
            fatalError("Invalid linkSpacingRegex2 pattern: \(error)")
        }
    }()

    static func redditImageURL(from source: String) -> URL? {
        let decoded = source.replacingOccurrences(of: "&amp;", with: "&")
        guard let url = URL(string: decoded), url.scheme?.lowercased() == "https" else {
            return nil
        }
        let imageHosts: Set<String> = ["i.redd.it", "preview.redd.it", "external-preview.redd.it"]
        if let host = url.host?.lowercased(), imageHosts.contains(host) {
            return url
        }
        if url.host?.lowercased() == "media.giphy.com",
           url.path.hasPrefix("/media/"), url.pathExtension.lowercased() == "gif" {
            return url
        }

        guard let host = url.host?.lowercased(),
              (host == "reddit.com" || host.hasSuffix(".reddit.com")),
              url.path == "/media",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let nestedURL = components.queryItems?.first(where: { $0.name == "url" })?.value else {
            return nil
        }
        return redditImageURL(from: nestedURL)
    }

    static func attributedString(
        from source: String,
        revealedSpoilers: Set<Int> = []
    ) -> AttributedString {
        let ranges = spoilerRanges(in: source)
        // A fresh token prevents user text from colliding with placeholders.
        let prefix = "OCTONAUT" + UUID().uuidString.replacingOccurrences(of: "-", with: "")
        var protected = source
        for (index, range) in ranges.enumerated().reversed() {
            protected.replaceSubrange(range, with: "\(prefix)S\(index)END")
        }
        var result = renderMarkdown(protected)
        for (index, range) in ranges.enumerated() {
            guard let tokenRange = result.range(of: "\(prefix)S\(index)END") else { continue }
            var replacement: AttributedString
            if revealedSpoilers.contains(index) {
                replacement = renderMarkdown(String(source[range].dropFirst(2).dropLast(2)))
            } else {
                replacement = AttributedString("[Reveal spoiler]")
                replacement.link = URL(string: "octonaut-spoiler://\(index)")
            }
            result.replaceSubrange(tokenRange, with: replacement)
        }
        return result
    }

    /// Recognizes tags outside escaped text, inline code, and fenced code.
    private static func spoilerRanges(in source: String) -> [Range<String.Index>] {
        var ranges: [Range<String.Index>] = []
        var cursor = source.startIndex
        var fence: Fence?
        while cursor < source.endIndex {
            let end = source[cursor...].firstIndex(of: "\n") ?? source.endIndex
            let line = String(source[cursor..<end])
            if let active = fence {
                if isClosingFence(line, matching: active) { fence = nil }
            } else if let opening = openingFence(in: line) {
                fence = opening
            } else {
                var position = cursor
                while position < end {
                    if source[position] == "\\" {
                        position = source.index(after: position)
                        if position < end { position = source.index(after: position) }
                        continue
                    }
                    if source[position] == "`" {
                        let count = source[position..<end].prefix(while: { $0 == "`" }).count
                        let delimiter = String(repeating: "`", count: count)
                        let after = source.index(position, offsetBy: count)
                        if let closing = source.range(of: delimiter, range: after..<end) {
                            position = closing.upperBound
                        } else {
                            position = after
                        }
                        continue
                    }
                    if source[position..<end].hasPrefix(">!"),
                       let closing = source.range(of: "!<", range: source.index(position, offsetBy: 2)..<end) {
                        ranges.append(position..<closing.upperBound)
                        position = closing.upperBound
                    } else {
                        position = source.index(after: position)
                    }
                }
            }
            cursor = end < source.endIndex ? source.index(after: end) : end
        }
        return ranges
    }

    private static func renderMarkdown(_ source: String) -> AttributedString {
        let lines = source
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        var renderedLines: [AttributedString] = []
        var index = 0

        while index < lines.count {
            if let fence = openingFence(in: lines[index]) {
                index += 1
                while index < lines.count, !isClosingFence(lines[index], matching: fence) {
                    renderedLines.append(renderCode(lines[index]))
                    index += 1
                }
                if index < lines.count { index += 1 }
                continue
            }
            if index + 1 < lines.count,
               shouldJoinLinkLine(lines[index], to: lines[index + 1]) {
                renderedLines.append(renderLine(lines[index] + " " + lines[index + 1]))
                index += 2
                continue
            }
            if index + 1 < lines.count,
               let level = setextHeadingLevel(for: lines[index + 1]),
               !lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
                renderedLines.append(
                    renderInline(insertingMissingLinkSpacing(in: lines[index]), headingLevel: level)
                )
                index += 2
                continue
            }
            if let heading = atxHeading(in: lines[index]) {
                renderedLines.append(
                    renderInline(
                        insertingMissingLinkSpacing(in: heading.text),
                        headingLevel: heading.level
                    )
                )
            } else {
                renderedLines.append(renderLine(lines[index]))
            }
            index += 1
        }

        var result = AttributedString()
        for (lineIndex, line) in renderedLines.enumerated() {
            if lineIndex > 0 { result.append(AttributedString("\n")) }
            result.append(line)
        }
        return result
    }

    private struct Fence {
        let marker: Character
        let length: Int
    }

    private static func openingFence(in line: String) -> Fence? {
        let content = line.drop(while: { $0 == " " })
        guard line.count - content.count <= 3,
              let marker = content.first,
              marker == "`" || marker == "~" else { return nil }
        let length = content.prefix(while: { $0 == marker }).count
        guard length >= 3 else { return nil }

        let info = content.dropFirst(length)
        guard marker != "`" || !info.contains("`") else { return nil }
        return Fence(marker: marker, length: length)
    }

    private static func isClosingFence(_ line: String, matching fence: Fence) -> Bool {
        let content = line.drop(while: { $0 == " " })
        guard line.count - content.count <= 3 else { return false }
        let length = content.prefix(while: { $0 == fence.marker }).count
        guard length >= fence.length else { return false }
        return content.dropFirst(length).allSatisfy { $0 == " " || $0 == "\t" }
    }

    private static func renderCode(_ source: String) -> AttributedString {
        var result = AttributedString(source)
        result.font = .system(.subheadline, design: .monospaced)
        return result
    }

    private static func shouldJoinLinkLine(_ line: String, to followingLine: String) -> Bool {
        guard let nextCharacter = followingLine.first,
              nextCharacter.isLetter || nextCharacter.isNumber else { return false }
        return shouldJoinLinkRegex.firstMatch(
            in: line,
            range: NSRange(line.startIndex..., in: line)
        ) != nil
    }

    private static func renderLine(_ source: String) -> AttributedString {
        let content = insertingMissingLinkSpacing(in: source)
        let trimmed = content.drop(while: { $0 == " " })
        let indentation = content.count - trimmed.count
        if indentation <= 3, trimmed.first == ">" {
            let quote = trimmed.dropFirst().drop(while: { $0 == " " || $0 == "\t" })
            return renderInline("▎ " + String(quote))
        }
        if let marker = trimmed.first,
           marker == "-" || marker == "+" || marker == "*",
           trimmed.dropFirst().first == " " || trimmed.dropFirst().first == "\t" {
            let item = trimmed.dropFirst().drop(while: { $0 == " " || $0 == "\t" })
            return renderInline(
                String(repeating: " ", count: indentation) + "• " + String(item)
            )
        }
        return renderInline(content)
    }

    private static func renderInline(_ source: String, headingLevel: Int? = nil) -> AttributedString {
        var result = (try? AttributedString(
            markdown: source,
            options: AttributedString.MarkdownParsingOptions(
                interpretedSyntax: .inlineOnlyPreservingWhitespace,
                failurePolicy: .returnPartiallyParsedIfPossible
            )
        )) ?? AttributedString(source)
        // Text shows only alt text for inline images, including images in revealed spoilers.
        // Foundation can combine adjacent identical images into one run.
        if source.contains("![img]") {
            let replacements = result.runs.compactMap { run -> (Range<AttributedString.Index>, AttributedString)? in
                guard let url = run.imageURL else { return nil }
                let text = String(result[run.range].characters)
                let count = text.utf8.count / 3
                guard count > 0, text == String(repeating: "img", count: count) else { return nil }
                if let image = redditImageURL(from: url.absoluteString) {
                    var link = AttributedString("View image")
                    link.link = image
                    return (run.range, link)
                }
                guard url.scheme == nil else { return nil }
                let labels = Array(repeating: "Image unavailable", count: count).joined(separator: " ")
                return (run.range, AttributedString(labels))
            }
            for (range, replacement) in replacements.reversed() {
                result.replaceSubrange(range, with: replacement)
            }
        }
        if let headingLevel {
            result.font = switch headingLevel {
            case 1: .title3.weight(.bold)
            case 2: .headline
            default: .subheadline.weight(.bold)
            }
        }
        return result
    }

    private static func atxHeading(in line: String) -> (level: Int, text: String)? {
        let content = line.drop(while: { $0 == " " })
        guard line.count - content.count <= 3 else { return nil }
        let level = content.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(level) else { return nil }
        let remainder = content.dropFirst(level)
        guard remainder.first == " " || remainder.first == "\t" else { return nil }
        var text = String(remainder.drop(while: { $0 == " " || $0 == "\t" }))
        let range = NSRange(text.startIndex..., in: text)
        text = atxTrailingHeadingRegex.stringByReplacingMatches(
            in: text,
            range: range,
            withTemplate: ""
        )
        return (level, text)
    }

    private static func setextHeadingLevel(for line: String) -> Int? {
        let marker = line.trimmingCharacters(in: .whitespaces)
        guard !marker.isEmpty else { return nil }
        if marker.allSatisfy({ $0 == "=" }) { return 1 }
        if marker.allSatisfy({ $0 == "-" }) { return 2 }
        return nil
    }

    private static func insertingMissingLinkSpacing(in source: String) -> String {
        let range1 = NSRange(source.startIndex..., in: source)
        let pass1 = linkSpacingRegex1.stringByReplacingMatches(
            in: source,
            range: range1,
            withTemplate: "$1 "
        )
        let range2 = NSRange(pass1.startIndex..., in: pass1)
        return linkSpacingRegex2.stringByReplacingMatches(
            in: pass1,
            range: range2,
            withTemplate: "$1 "
        )
    }

    private static func tableCells(in line: String) -> [String]? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.contains("|") else { return nil }
        var content = trimmed
        if content.hasPrefix("|") { content.removeFirst() }
        if content.hasSuffix("|") { content.removeLast() }
        return content
            .split(separator: "|", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func isTableSeparator(_ line: String, expectedColumns: Int) -> Bool {
        guard let cells = tableCells(in: line), cells.count == expectedColumns else {
            return false
        }
        return cells.allSatisfy { cell in
            let marker = cell.trimmingCharacters(in: .whitespaces)
            return marker.contains("-") && marker.allSatisfy { $0 == "-" || $0 == ":" }
        }
    }
}
