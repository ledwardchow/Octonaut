import XCTest

@testable import Octonaut

final class RedditGraphQLCommentParityTests: XCTestCase {
    func testStructuredImagesAndFormattingWinAcrossReads() throws {
        let content = #"""
        {"markdown":"Coast [img]","richtext":{"document":[
          {"e":"par","c":[{"e":"text","t":"Coast","f":[[1,0,5]]}]},
          {"e":"img","id":"first"},{"e":"img","id":"second"}]},
          "richtextMedia":[{"id":"second","large":{"url":"https://i.redd.it/two.png"}},
                           {"id":"first","large":{"url":"https://i.redd.it/one.png"}}]}
        """#
        let comment = #"{"__typename":"Comment","id":"t1_reply","content":\#(content)}"#
        let nodes = try decode(#"{"data":{"postInfoById":{"commentForest":{"trees":[{"depth":0,"node":\#(comment)}]}}}}"#)
        guard case .comment(let reply) = nodes.first else { return XCTFail("Missing comment") }
        let profile = try RedditGraphQLCodec.hydratedUserComments(
            data: Data(#"{"data":{"commentsByIds":[\#(comment)]}}"#.utf8),
            edges: [.init(id: "t1_reply", postTitle: "Post")])
        let posts = Data(#"{"data":{"postsInfoByIds":[{"__typename":"SubredditPost","id":"t3_post","title":"Post","isSelfPost":true,"content":\#(content)}]}}"#.utf8)
        let post = try RedditGraphQLCodec.posts(data: posts, orderedIDs: ["t3_post"]).first
        for body in [reply.body, profile.first?.body, post?.body] {
            let text = try XCTUnwrap(body?.plainText)
            XCTAssertTrue(text.hasPrefix("**Coast**"))
            let images = RedditPostMarkdown.images(in: RedditPostMarkdown.blocks(from: text))
            XCTAssertEqual(images.map(\.url.lastPathComponent), ["one.png", "two.png"])
        }
    }

    func testWireDocumentWinsOverPlainMarkdown() {
        let rich = #"{"document":[{"e":"par","c":[{"e":"text","t":"Hello","f":[[1,0,5]]}]}]}"#
        let body = RedditGraphQLRichText.decode(["markdown": .string("Hello"), "richtext": .string(rich)], thingID: "t1_text")
        XCTAssertEqual(body?.plainText, "**Hello**")
    }

    func testUnusableRichTextFallsBackToMarkdownOrHTML() throws {
        for rich in ["{", #"{"document":[{"e":"unknown"}]}"#, #"{"document":[{"e":"par","c":[]}]}"#] {
            let content: [String: RedditJSONValue] = ["markdown": .string("**Keep**"), "richtext": .string(rich)]
            XCTAssertEqual(RedditGraphQLRichText.decode(content, thingID: "t1_text")?.plainText, "**Keep**")
        }
        let missing = #"{"document":[{"e":"img","id":"missing"}]}"#
        for markdown in ["![img](https://i.redd.it/photo.png)", "img"] {
            let content: [String: RedditJSONValue] = [
                "markdown": .string(markdown), "richtext": .string(missing),
                "html": .string("<img src='https://i.redd.it/photo.png'>")
            ]
            let text = try XCTUnwrap(RedditGraphQLRichText.decode(content, thingID: "t1_image")?.plainText)
            XCTAssertEqual(RedditPostMarkdown.images(in: RedditPostMarkdown.blocks(from: text)).first?.url.lastPathComponent, "photo.png")
        }
    }

    func testRealHTMLImageWinsOverGuessedRichTextUploadExtension() throws {
        let rich = #"{"document":[{"e":"img","id":"ab12cd34ef56"}]}"#
        let content: [String: RedditJSONValue] = [
            "markdown": .string("![img](ab12cd34ef56)"), "richtext": .string(rich),
            "html": .string("<img src='https://preview.redd.it/ab12cd34ef56.png'>")
        ]
        let text = try XCTUnwrap(RedditGraphQLRichText.decode(content, thingID: "t1_image")?.plainText)
        XCTAssertEqual(RedditPostMarkdown.images(in: RedditPostMarkdown.blocks(from: text)).first?.url.pathExtension, "png")
    }

    func testMixedImageLabelsAndReferencesKeepBothImages() {
        let first = #"{"e":"img","id":"one","mediaUrl":"https://i.redd.it/one.png"}"#
        let second = #"{"e":"img","id":"two","mediaUrl":"https://i.redd.it/two.png"}"#
        let rich = #"{"document":[\#(first),\#(second)]}"#
        for markdown in ["![img](one)\n\nimg", "img\n\n![img](two)", "![img](https://i.redd.it/one.png) img"] {
            let body = RedditGraphQLRichText.decode(["markdown": .string(markdown), "richtext": .string(rich)], thingID: "t1_pair")
            let blocks = RedditPostMarkdown.blocks(from: body?.plainText ?? "")
            XCTAssertEqual(RedditPostMarkdown.images(in: blocks).map(\.url.lastPathComponent), ["one.png", "two.png"])
        }
    }

    func testHTMLPhotosKeepOrderAndLiteralImageLabel() throws {
        let first = "<a href='https://i.redd.it/one.png'><img src='https://preview.redd.it/one.png'></a>"
        let second = "<img src='https://i.redd.it/two.png'>"
        let html = "<p>img</p>\(first)<p>Caption</p>\(second)"
        let source = "img\n\nimg\n\nCaption\n\nimg"
        for markup in [html, html.replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")] {
            let comment = try XCTUnwrap(RedditJSONCodec.mapUserComment([
                "id": .string("test"), "body": .string(source), "body_html": .string(markup)
            ]))
            let text = try XCTUnwrap(comment.body?.plainText)
            XCTAssertTrue(text.hasPrefix("img\n\n![Image]"))
            XCTAssertTrue(text.contains("\n\nCaption\n\n"))
            let images = RedditPostMarkdown.images(in: RedditPostMarkdown.blocks(from: text))
            XCTAssertEqual(images.map(\.url.lastPathComponent), ["one.png", "two.png"])
        }
    }

    func testHTMLOnlyPhotosDoNotDiscardCaptionsOrRevealSpoilers() {
        let photos = "<img src='https://i.redd.it/one.png'><img src='https://i.redd.it/two.png'>"
        let body = RedditGraphQLRichText.decode(["html": .string(photos)], thingID: "t1_pair")
        let blocks = RedditPostMarkdown.blocks(from: body?.plainText ?? "")
        XCTAssertEqual(RedditPostMarkdown.images(in: blocks).map(\.url.lastPathComponent), ["one.png", "two.png"])
        XCTAssertNil(RedditPostMarkdown.imageOnlyHTML("Caption" + photos))
        XCTAssertNil(RedditPostMarkdown.imageOnlyHTML("<span class='spoiler'>" + photos + "</span>"))
    }

    func testLinkedThumbnailUsesImageSource() {
        let html = "<a href='https://i.redd.it/full.png'><img src='https://preview.redd.it/thumb.png'></a>"
        let body = RedditGraphQLRichText.decode(["markdown": .string("img"), "html": .string(html)], thingID: "t1_link")
        XCTAssertEqual(body?.plainText, "![Image](https://preview.redd.it/thumb.png)")
    }

    func testDocumentParagraphsTakePrecedenceOverMarkdownSpacing() {
        let paragraph = #"{"e":"par","c":[{"e":"text","t":"Caption"}]}"#
        let image = #"{"e":"img","mediaUrl":"https://i.redd.it/photo.png"}"#
        for separator in [" ", "\n", "\r\n\r\n", "\n\n"] {
            let rich = #"{"document":[\#(paragraph),\#(image)]}"#
            let body = RedditGraphQLRichText.decode([
                "markdown": .string("Caption" + separator + "img"), "richtext": .string(rich)
            ], thingID: "t1_photo")
            XCTAssertEqual(body?.plainText, "Caption\n\n![Image](https://i.redd.it/photo.png)")
        }
    }

    func testConfirmedImageWithoutSourceKeepsPlaceInComment() {
        let rich = #"{"document":[{"e":"img","id":"missing"},{"e":"img","mediaUrl":"https://i.redd.it/photo.png"}]}"#
        let body = RedditGraphQLRichText.decode(["markdown": .string("img\n\nimg"), "richtext": .string(rich)], thingID: "t1_photo")
        XCTAssertEqual(body?.plainText, "Image unavailable\n\n![Image](https://i.redd.it/photo.png)")
    }

    func testWebsiteCommentUsesAvailablePreviewWhenOriginalIsUnsupported() throws {
        let source = #"{"id":"test","body":"img","media_metadata":{"file":{"s":{"u":"https://example.org/wrong"},"p":[{"u":"https://preview.redd.it/photo.png"}]}}}"#
        let fields = try JSONDecoder().decode([String: RedditJSONValue].self, from: Data(source.utf8))
        XCTAssertEqual(RedditJSONCodec.mapUserComment(fields)?.body?.plainText, "![Image](https://preview.redd.it/photo.png)")
    }

    func testRepeatedMissingUploadsAndRevealedSpoilerImage() {
        let repeated = RedditPostMarkdown.attributedString(from: "![img](missing)![img](missing)")
        XCTAssertEqual(String(repeated.characters), "Image unavailable Image unavailable")
        let spoiler = ">!![img](https://i.redd.it/photo.png)!<"
        XCTAssertEqual(String(RedditPostMarkdown.attributedString(from: spoiler).characters), "[Reveal spoiler]")
        let revealed = RedditPostMarkdown.attributedString(from: spoiler, revealedSpoilers: [0])
        XCTAssertEqual(String(revealed.characters), "View image")
        XCTAssertEqual(revealed.runs.first?.link?.absoluteString, "https://i.redd.it/photo.png")
    }

    func testCommentImageSourcesReachImageBlocks() throws {
        let cases = [
            #"{"markdown":"![img](photo)","richtext":{"document":[{"e":"par","c":[{"e":"img","id":"photo","mediaUrl":"https://i.redd.it/photo.png"}]}]}}"#,
            #"{"markdown":"![img](photo)","richtextMedia":[{"id":"photo","mediaUrl":"https://i.redd.it/photo.png"}]}"#,
            #"{"markdown":"![img](photo)","richtextMedia":[{"id":"photo","original":{"url":"https://example.org/photo.png"},"small":{"url":"https://i.redd.it/photo.png"}}]}"#,
            #"{"markdown":"img","richtextMedia":[{"id":"photo","original":{"url":"https://i.redd.it/photo.png"}}],"richtext":{"document":[{"e":"img"}]}}"#,
            #"{"markdown":"Caption\n\nimg","html":"<p>Caption</p><p><img src='https://i.redd.it/photo.png'></p>"}"#,
            #"{"html":"<p><img src='https://i.redd.it/photo.png'></p>"}"#,
            #"{"markdown":"![img](photo) >!secret!<","richtextMedia":[{"id":"photo","url":"https://i.redd.it/photo.png"}]}"#
        ]
        for (index, source) in cases.enumerated() {
            let content = try JSONDecoder().decode([String: RedditJSONValue].self, from: Data(source.utf8))
            let body = RedditGraphQLRichText.decode(content, thingID: "t1_image")?.plainText ?? ""
            let blocks = RedditPostMarkdown.blocks(from: body)
            XCTAssertEqual(RedditPostMarkdown.images(in: blocks).map(\.url.absoluteString), ["https://i.redd.it/photo.png"], "Case \(index)")
            if source.contains("Caption") { XCTAssertTrue(body.hasPrefix("Caption")) }
        }
    }

    func testWebsiteHTMLImageAndCaption() throws {
        for caption in ["", "Caption"] {
            let html = "<p>\(caption)</p><img src='https://i.redd.it/photo.png'>"
            let body = caption.isEmpty ? "" : caption + "\n\nimg"
            let comment = try XCTUnwrap(RedditJSONCodec.mapUserComment([
                "id": .string("test"), "body": .string(body), "body_html": .string(html)
            ]))
            let text = try XCTUnwrap(comment.body?.plainText)
            XCTAssertEqual(text, (caption.isEmpty ? "" : caption + "\n\n") + "![Image](https://i.redd.it/photo.png)")
        }
    }

    func testImageBesideSpoilerKeepsHiddenPhotoPrivate() {
        let source = "![img](https://i.redd.it/open.png) >!![img](https://i.redd.it/hidden.png)!<"
        let blocks = RedditPostMarkdown.blocks(from: source)
        XCTAssertEqual(RedditPostMarkdown.images(in: blocks).map(\.url.lastPathComponent), ["open.png"])
        guard case .text(let text) = blocks.last else { return XCTFail("Missing spoiler") }
        XCTAssertEqual(String(RedditPostMarkdown.attributedString(from: text).characters), " [Reveal spoiler]")
    }

    func testMissingImageReferenceDoesNotRenderAsBareAltText() {
        let source = "![img](missing)"
        let rendered = RedditPostMarkdown.attributedString(from: source)
        XCTAssertEqual(String(rendered.characters), "Image unavailable")
        let multiple = RedditPostMarkdown.attributedString(from: "![img](a) and ![img](b)")
        XCTAssertEqual(String(multiple.characters), "Image unavailable and Image unavailable")
        for text in ["img", "`![img](missing)`", "[img](https://example.org)"] {
            XCTAssertFalse(String(RedditPostMarkdown.attributedString(from: text).characters).contains("unavailable"))
        }
    }

    func testImageLabelInCommentThreadReachesCommentCard() throws {
        let nodes = try decode(#"""
        {"data":{"postInfoById":{"commentForest":{"trees":[{"depth":0,"node":{
          "__typename":"Comment","id":"t1_photo","content":{"markdown":"img",
          "html":"<p><img src='https://i.redd.it/coast.png'></p>"}
        }}]}}}}
        """#)
        guard case .comment(let comment) = try XCTUnwrap(nodes.first) else { return XCTFail("Missing comment") }
        let blocks = RedditPostMarkdown.blocks(from: CommentCardModel(comment: comment).body)
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(RedditPostMarkdown.images(in: blocks).first?.url.absoluteString, "https://i.redd.it/coast.png")
    }

    func testImageLabelWithHTMLOnly() throws {
        let html = #"<p><a href="https://preview.redd.it/coast.png?width=640&amp;s=abc">&lt;image&gt;</a></p>"#
        let body = RedditGraphQLRichText.decode(["markdown": .string("img"), "html": .string(html)], thingID: "t1_photo")
        let comment = try XCTUnwrap(RedditJSONCodec.mapUserComment([
            "id": .string("test"), "body": .string("img"), "body_html": .string(html)
        ]))
        for text in [body?.plainText, comment.body?.plainText] {
            let images = RedditPostMarkdown.images(in: RedditPostMarkdown.blocks(from: try XCTUnwrap(text)))
            XCTAssertEqual(images.map(\.url.absoluteString), ["https://preview.redd.it/coast.png?width=640&s=abc"])
        }
    }

    func testImageLabelWithOnlyOneAttachment() throws {
        let source = #"{"markdown":"img","richtextMedia":[{"id":"photo","original":{"url":"https://i.redd.it/photo.png"}}]}"#
        let content = try JSONDecoder().decode([String: RedditJSONValue].self, from: Data(source.utf8))
        let body = RedditGraphQLRichText.decode(content, thingID: "t1_photo")
        XCTAssertEqual(body?.plainText, "![Image](https://i.redd.it/photo.png)")
        let comment = try XCTUnwrap(RedditJSONCodec.mapUserComment([
            "id": .string("test"), "body": .string("img"),
            "media_metadata": .object(["photo": .object(["s": .object(["u": .string("https://i.redd.it/photo.png")])])])
        ]))
        XCTAssertEqual(comment.body?.plainText, body?.plainText)
    }

    func testCommentWithNullOrEmptyRichTextUsesAttachment() throws {
        for rich in ["null", #"{"document":[]}"#] {
            let nodes = try decode(#"""
            {"data":{"postInfoById":{"commentForest":{"trees":[{"depth":0,"node":{
              "__typename":"Comment","id":"t1_photo","content":{"markdown":"img","richtext":\#(rich),
              "richtextMedia":[{"id":"photo","original":{"url":"https://i.redd.it/photo.png"}}]}
            }}]}}}}
            """#)
            guard case .comment(let comment) = try XCTUnwrap(nodes.first) else { return XCTFail("Missing comment") }
            let blocks = RedditPostMarkdown.blocks(from: CommentCardModel(comment: comment).body)
            XCTAssertEqual(RedditPostMarkdown.images(in: blocks).map(\.url.absoluteString), ["https://i.redd.it/photo.png"])
        }
    }

    func testCommentImageBesideCaptionOrEmptyParagraph() throws {
        for caption in ["Caption", ""] {
            let rich = #"{"document":[{"e":"par","c":[{"e":"text","t":"\#(caption)"}]},{"e":"img","mediaUrl":"https://i.redd.it/photo.png"}]}"#
            let markdown = caption + "\n\nimg"
            let body = RedditGraphQLRichText.decode(["markdown": .string(markdown), "richtext": .string(rich)], thingID: "t1_photo")
            XCTAssertEqual(body?.plainText, (caption.isEmpty ? "" : caption + "\n\n") + "![Image](https://i.redd.it/photo.png)")
        }
    }

    func testImageLabelPreservesExplicitTextAndMismatchedCaptions() throws {
        let source = #"{"markdown":"img","richtext":{"document":[{"e":"par","c":[{"e":"text","t":"img"}]}]},"richtextMedia":[{"id":"photo","original":{"url":"https://i.redd.it/photo.png"}}]}"#
        let content = try JSONDecoder().decode([String: RedditJSONValue].self, from: Data(source.utf8))
        XCTAssertEqual(RedditGraphQLRichText.decode(content, thingID: "t1_text")?.plainText, "img")

        let markdown = "Keep this caption\n\nimg"
        let rich = #"{"document":[{"e":"img","mediaUrl":"https://i.redd.it/photo.png"}]}"#
        let body = RedditGraphQLRichText.decode(["markdown": .string(markdown), "richtext": .string(rich)], thingID: "t1_photo")
        XCTAssertEqual(body?.plainText, markdown)
    }

    func testImageLabelWithDirectRichTextURL() throws {
        let rich = #"{"document":[{"e":"img","mediaUrl":"https://i.redd.it/coast.webp"}]}"#
        let body = RedditGraphQLRichText.decode(["markdown": .string("img"), "richtext": .string(rich)], thingID: "t3_photo")
        XCTAssertEqual(body?.plainText, "![Image](https://i.redd.it/coast.webp)")
    }

    func testMatchingHTMLImageBeatsGuessedJPEG() throws {
        let html = #"&lt;img src=&quot;https://preview.redd.it/coast-v0-ab12cd34ef56.png&quot;&gt;"#
        let source = "Caption\n\nProcessing img ab12cd34ef56...\n\n![img](ab12cd34ef56)"
        let body = try XCTUnwrap(RedditGraphQLRichText.decode(["markdown": .string(source), "html": .string(html)], thingID: "t1_photo"))
        let images = RedditPostMarkdown.images(in: RedditPostMarkdown.blocks(from: body.plainText))
        XCTAssertEqual(images.map(\.url.absoluteString), Array(repeating: "https://preview.redd.it/coast-v0-ab12cd34ef56.png", count: 2))
        XCTAssertTrue(body.plainText.hasPrefix("Caption"))
    }

    func testLiteralImageLabelAndCodeRemainText() {
        let html = #"<img src="https://i.redd.it/abc.png">"#
        for text in ["I typed img", "`Processing img abc...`", "Processing img xyz..."] {
            XCTAssertEqual(RedditGraphQLRichText.decode(["markdown": .string(text), "html": .string(html)], thingID: "test")?.plainText, text)
        }
        XCTAssertEqual(RedditGraphQLRichText.decode(["markdown": .string("img"), "html": .string(#"<img src="https://example.org/abc.png">"#)], thingID: "test")?.plainText, "img")
    }

    func testWireRichTextStringRendersFormattingAndLinks() throws {
        let document = #"{"document":[{"e":"par","c":[{"e":"link","t":"Read this","u":"https://example.com","f":[[1,0,9]]}]}]}"#
        let content: [String: RedditJSONValue] = ["richtext": .string(document)]
        let result = try XCTUnwrap(RedditGraphQLRichText.decode(content, thingID: "t1_comment"))
        XCTAssertEqual(result.plainText, "[**Read this**](https://example.com)")
    }

    private func decode(_ json: String, visited: [String] = []) throws -> [CommentTreeNode] {
        try RedditGraphQLComments.decode(
            Data(json.utf8), postFullname: "t3_post", parentFullname: "t3_post",
            sort: .best, account: AccountID(), sessionGeneration: "session", visitedCursors: visited
        )
    }

    func testDeletedAncestorKeepsRepliesAndDoesNotBorrowSiblingID() throws {
        let nodes = try decode(#"{"data":{"postInfoById":{"commentForest":{"trees":[{"depth":0,"node":{"__typename":"DeletedComment"}},{"depth":1,"parentId":"t1_dead","node":{"__typename":"Comment","id":"t1_reply","authorInfo":{"name":"reader"},"content":{"markdown":"Reply"}}},{"depth":0,"node":{"__typename":"DeletedComment"}},{"depth":0,"node":{"__typename":"Comment","id":"t1_sibling","content":{"markdown":"Sibling"}}},{"depth":1,"parentId":"t1_sibling","node":{"__typename":"Comment","id":"t1_child","content":{"markdown":"Child"}}}]}}}}"#)
        XCTAssertEqual(nodes.count, 3)
        guard case .comment(let deleted) = nodes[0] else { return XCTFail("Deleted ancestor lost its children") }
        XCTAssertEqual(deleted.fullname, "t1_dead")
        XCTAssertNil(deleted.author)
        XCTAssertEqual(deleted.body?.plainText, "[deleted]")
        XCTAssertEqual(deleted.children.count, 1)
        guard case .comment(let reply) = deleted.children[0] else { return XCTFail("Missing reply") }
        XCTAssertEqual(reply.fullname, "t1_reply")
        XCTAssertEqual(reply.parentFullname, "t1_dead")
        guard case .deleted(let leaf) = nodes[1] else { return XCTFail("Expected deleted leaf") }
        XCTAssertNotEqual(leaf.id, "t1_sibling")
        guard case .comment(let sibling) = nodes[2] else { return XCTFail("Missing sibling") }
        XCTAssertEqual(sibling.children.count, 1)
    }

    func testISODateFlairAndHiddenScore() throws {
        let nodes = try decode(#"{"data":{"postInfoById":{"commentForest":{"trees":[{"depth":0,"node":{"__typename":"Comment","id":"t1_date","createdAt":"2026-10-04T00:26:11.575000+0000","score":42,"isScoreHidden":true,"authorInfo":{"name":"reader"},"authorFlair":{"text":"Author","template":{"id":"flair-id"}},"content":{"markdown":"Body"}}}]}}}}"#)
        guard case .comment(let comment) = try XCTUnwrap(nodes.first) else { return XCTFail("Missing comment") }
        XCTAssertEqual(comment.createdAt.timeIntervalSince1970, 1_791_073_571.575, accuracy: 0.001)
        XCTAssertEqual(comment.authorFlair?.text, "Author")
        XCTAssertEqual(comment.authorFlair?.id, "flair-id")
        XCTAssertNil(comment.score)
    }

    func testIncompleteRichTextKeepsMarkdownLink() throws {
        let content = try XCTUnwrap(JSONDecoder().decode([String: RedditJSONValue].self, from: Data(#"{"markdown":"**bold** [link](https://example.com)","richtext":{"document":[{"e":"par","c":[{"e":"text","t":"bold"}]}]}}"#.utf8)))
        let result = RedditGraphQLRichText.decode(content, thingID: "t1_text")
        XCTAssertEqual(result?.plainText, "**bold** [link](https://example.com)")
    }

    func testCommentImagesResolveFromRenderedHTMLWhenMetadataIsMissing() throws {
        let nodes = try decode(#"""
        {"data":{"postInfoById":{"commentForest":{"trees":[{"depth":0,"node":{"__typename":"Comment","id":"t1_image",
        "content":{"markdown":"**Before**\n\nProcessing img photo123...\n\n![img](another456)\n\n![img](missing)\n\nAfter",
        "html":"<p><img src='https://preview.redd.it/caption-v0-another456.png'></p><p><a href='https://preview.redd.it/photo123.jpeg?width=640&amp;format=pjpg'>&lt;image&gt;</a><img src='https://example.com/missing.png'></p>"}
        }}]}}}}
        """#)
        guard case .comment(let comment) = try XCTUnwrap(nodes.first) else { return XCTFail("Missing comment") }
        let card = CommentCardModel(comment: comment)
        let images = RedditPostMarkdown.images(in: RedditPostMarkdown.blocks(from: card.body))

        XCTAssertEqual(images.map(\.url.absoluteString), [
            "https://preview.redd.it/photo123.jpeg?width=640&format=pjpg",
            "https://preview.redd.it/caption-v0-another456.png",
        ])
        XCTAssertTrue(card.body.hasPrefix("**Before**"))
        XCTAssertTrue(card.body.contains("![img](missing)"))
        XCTAssertTrue(card.body.hasSuffix("After"))
    }

    func testStructuredCommentImageCanCarryItsOwnURL() throws {
        let content = try JSONDecoder().decode([String: RedditJSONValue].self, from: Data(#"""
        {"richtext":{"document":[{"e":"img","mediaUrl":"https://i.redd.it/comment.png"}]}}
        """#.utf8))
        let body = try XCTUnwrap(RedditGraphQLRichText.decode(content, thingID: "t1_image"))
        XCTAssertEqual(body.plainText, "![Image](https://i.redd.it/comment.png)")
    }

    func testPostMarkdownResolvesEmbeddedImagesAndGiphyInOrder() throws {
        let response = Data(#"""
        {"data":{"postsInfoByIds":[{"__typename":"SubredditPost","id":"t3_post","title":"Post","isSelfPost":true,
        "content":{"markdown":"**Caption**\n\n![img](first) ![gif](giphy|Example42) ![img](second)",
        "richtextMedia":[{"id":"second","small":{"url":"https://preview.redd.it/second.png"}},
        {"id":"first","large":{"url":"https://i.redd.it/first.png"}}]}}]}}
        """#.utf8)
        let post = try XCTUnwrap(RedditGraphQLCodec.posts(data: response, orderedIDs: ["t3_post"]).first)
        let card = PostCardModel(post: post)

        XCTAssertEqual(card.bodyPreview, "Caption")
        let images = RedditPostMarkdown.images(in: RedditPostMarkdown.blocks(from: card.body))
        XCTAssertEqual(card.firstBodyImage, images.first)
        XCTAssertEqual(images.map(\.url.absoluteString), [
            "https://i.redd.it/first.png",
            "https://media.giphy.com/media/Example42/giphy.gif",
            "https://preview.redd.it/second.png",
        ])
        XCTAssertEqual(card.mediaKind, "none")
    }

    func testMarkdownLeavesLiteralAndUnknownMediaReferencesAlone() throws {
        let content = try JSONDecoder().decode([String: RedditJSONValue].self, from: Data(#"""
        {"markdown":"\u0060![img](media)\u0060\n\u0060\u0060\u0060\n![img](media)\n\u0060\u0060\u0060\n\\![img](media)\n![img](missing)\n![img](external)\n![img](media)",
        "richtextMedia":[{"id":"media","url":"https://i.redd.it/image.png"},
        {"id":"external","url":"https://example.com/image.png"}]}
        """#.utf8))
        let source = try XCTUnwrap(content["markdown"]?.stringValue)
        let body = try XCTUnwrap(RedditGraphQLRichText.decode(content, thingID: "t1_text"))
        let literalPrefix = String(source.dropLast("![img](media)".count))

        XCTAssertEqual(body.plainText, literalPrefix + "![img](https://i.redd.it/image.png)")
    }

    func testCommentImageWithoutMetadataReachesCommentCard() throws {
        let nodes = try decode(#"""
        {"data":{"postInfoById":{"commentForest":{"trees":[{"depth":0,"node":{
          "__typename":"Comment","id":"t1_image","content":{"markdown":"![img](ab12cd34ef561)"}
        }}]}}}}
        """#)
        guard case .comment(let comment) = try XCTUnwrap(nodes.first) else { return XCTFail("Missing comment") }
        let blocks = RedditPostMarkdown.blocks(from: CommentCardModel(comment: comment).body)
        XCTAssertEqual(blocks.count, 1)
        XCTAssertEqual(RedditPostMarkdown.images(in: blocks).first?.url.absoluteString, "https://i.redd.it/ab12cd34ef561.jpeg")
    }

    func testCommentImageLabelRequiresStructuredImage() throws {
        let content = try JSONDecoder().decode([String: RedditJSONValue].self, from: Data(#"""
        {"markdown":"img","richtext":{"document":[{"e":"par","c":[{"e":"img","id":"ab12cd34ef56"}]}]},
         "richtextMedia":[{"id":"ab12cd34ef56","media":{"original":{"url":"https://preview.redd.it/original.png"}}}]}
        """#.utf8))
        let body = try XCTUnwrap(RedditGraphQLRichText.decode(content, thingID: "t1_image"))
        XCTAssertEqual(body.plainText, "![Image](https://preview.redd.it/original.png)")
        XCTAssertEqual(RedditGraphQLRichText.decode(["markdown": .string("img")], thingID: "t1_text")?.plainText, "img")
    }

    func testWebsiteCommentOnlyExpandsUploadIDsOutsideCode() throws {
        let source = "`![img](ab12cd34ef56)` ![img](unknown) ![img](ab12cd34ef56)"
        let comment = try XCTUnwrap(RedditJSONCodec.mapUserComment(["id": .string("test"), "body": .string(source)]))
        XCTAssertEqual(comment.body?.plainText, "`![img](ab12cd34ef56)` ![img](unknown) ![img](https://i.redd.it/ab12cd34ef56.jpeg)")
        XCTAssertEqual(RedditGraphQLRichText.decode(["markdown": .string(source)], thingID: "t3_post")?.plainText, comment.body?.plainText)
    }

    func testPostPreviewAndBodyResolveCaptionedUploads() throws {
        let source = #"Before ![img](ab12cd34ef561 "The coast") ![img](cd34ef56ab121)"#
        let post = try XCTUnwrap(RedditJSONCodec.mapPost([
            "id": .string("post"), "title": .string("Photos"), "subreddit": .string("photos"),
            "is_self": .bool(true), "selftext": .string(source),
            "permalink": .string("/r/photos/comments/post/")
        ], kind: "t3"))
        let card = PostCardModel(post: post)
        XCTAssertEqual(card.bodyPreview, "Before")
        let images = RedditPostMarkdown.images(in: RedditPostMarkdown.blocks(from: card.body))
        XCTAssertEqual(card.firstBodyImage, images.first)
        XCTAssertEqual(images.map(\.url.absoluteString), [
            "https://i.redd.it/ab12cd34ef561.jpeg", "https://i.redd.it/cd34ef56ab121.jpeg"
        ])
    }

    func testPostImageLabelUsesStructuredImage() throws {
        let response = Data(#"""
        {"data":{"postsInfoByIds":[{"__typename":"SubredditPost","id":"t3_post","title":"Photo","isSelfPost":true,
        "content":{"markdown":"img","richtext":{"document":[{"e":"img","id":"photo"}]},
        "richtextMedia":[{"id":"photo","original":{"url":"https://i.redd.it/photo.png"}}]}}]}}
        """#.utf8)
        let post = try XCTUnwrap(RedditGraphQLCodec.posts(data: response, orderedIDs: ["t3_post"]).first)
        let card = PostCardModel(post: post)
        XCTAssertEqual(card.bodyPreview, "")
        XCTAssertEqual(card.firstBodyImage?.url.absoluteString, "https://i.redd.it/photo.png")
    }

    func testCommentImageResolvesFromMediaMap() throws {
        let nodes = try decode(#"{"data":{"postInfoById":{"commentForest":{"trees":[{"depth":0,"node":{"__typename":"Comment","id":"t1_image","content":{"markdown":"Look at this ![img](picture)","richtextMedia":{"picture":{"s":{"u":"https://preview.redd.it/picture.png"}}}}}}]}}}}"#)
        guard case .comment(let comment) = try XCTUnwrap(nodes.first) else { return XCTFail("Missing comment") }
        let body = try XCTUnwrap(comment.body?.plainText)

        XCTAssertEqual(body, "Look at this ![img](https://preview.redd.it/picture.png)")
        XCTAssertEqual(RedditPostMarkdown.images(in: RedditPostMarkdown.blocks(from: body)).map(\.url.absoluteString),
                       ["https://preview.redd.it/picture.png"])
    }

    func testStructuredFallbackKeepsCodepointFormattingAndLinks() throws {
        let content = try JSONDecoder().decode([String: RedditJSONValue].self, from: Data(#"{"richtext":{"document":[{"e":"par","c":[{"e":"text","t":"😀é bold","f":[[1,4,4]]},{"e":"link","t":" site","u":"https://example.com"}]}]}}"#.utf8))
        let result = try XCTUnwrap(RedditGraphQLRichText.decode(content, thingID: "t1_text"))
        XCTAssertTrue(result.plainText.contains("😀é **bold**"))
        XCTAssertTrue(result.plainText.contains("[ site](https://example.com)"))
    }

    func testStructuredBlocksAndMediaProduceMarkdown() throws {
        let content = try JSONDecoder().decode([String: RedditJSONValue].self, from: Data(#"{"richtext":{"document":[{"e":"blockquote","c":[{"e":"par","c":[{"e":"text","t":"Quote"}]}]},{"e":"list","o":true,"c":[{"e":"li","c":[{"e":"par","c":[{"e":"text","t":"First"}]}]}]},{"e":"code","c":[{"t":"let x = 1"}]},{"e":"table","h":[{"c":[{"e":"text","t":"Name"}]},{"c":[{"e":"text","t":"Value"}]}],"c":[[{"c":[{"e":"text","t":"A"}]},{"c":[{"e":"text","t":"B"}]}]]},{"e":"img","id":"media"},{"e":"video","id":"video"}]},"richtextMedia":[{"id":"media","large":{"url":"https://i.redd.it/image.jpg"}}]}"#.utf8))
        let result = try XCTUnwrap(RedditGraphQLRichText.decode(content, thingID: "t1_text"))
        XCTAssertTrue(result.plainText.contains("> Quote"))
        XCTAssertTrue(result.plainText.contains("1. First"))
        XCTAssertTrue(result.plainText.contains("```\nlet x = 1\n```"))
        XCTAssertTrue(result.plainText.contains("| Name | Value |"))
        XCTAssertTrue(result.plainText.contains("![Image](https://i.redd.it/image.jpg)"))
        XCTAssertTrue(result.plainText.contains("[Video](https://reddit.com/link/text/video/video/player)"))
    }

    func testRepeatedCursorDoesNotCreateAnotherMoreNode() throws {
        let response = #"{"data":{"postInfoById":{"commentForest":{"trees":[{"depth":0,"more":{"cursor":"same","count":4}}]}}}}"#
        let first = try decode(response)
        guard case .more(let more) = try XCTUnwrap(first.first), case .page(let token) = more.continuation else {
            return XCTFail("Missing cursor")
        }
        XCTAssertEqual(token.parentFullname, "t3_post")
        XCTAssertEqual(token.visitedCursors, ["same"])
        XCTAssertTrue(try decode(response, visited: token.visitedCursors).isEmpty)
    }
}
