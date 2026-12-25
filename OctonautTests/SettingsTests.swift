import XCTest
import SwiftUI
@testable import Octonaut

@Observable
private final class FeedInsetFixture {
    var top: CGFloat = 0
}

@MainActor
final class SettingsTests: XCTestCase {
    func testCommunityReadingAndTemporaryMutes() async {
        let suite = "CommunityReading.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SettingsStore(defaults: defaults)
        let feed = FeedDescriptorModel(kind: .community, name: "Swift")
        let store = OctonautFeatureStore(settings: settings, screenshotMode: true)
        var post = PostCardModel.sample
        post.community = "swift"
        post.isSeen = true
        store.posts = [post]
        await store.refreshPosts(for: feed)
        store.toggleReadPostVisibility(for: feed)
        XCTAssertTrue(store.visibleFeedPosts.isEmpty)
        XCTAssertFalse(settings.hideSeenPosts)
        XCTAssertTrue(SettingsStore(defaults: defaults).hidesReadPosts(in: feed))
        settings.setHideReadPosts(nil, community: "SWIFT")
        settings.muteCommunity("Swift", until: .now.addingTimeInterval(3600))
        XCTAssertEqual(store.visibleFeedPosts.count, 1)
        await store.refreshPosts(for: .home)
        XCTAssertTrue(store.visibleFeedPosts.isEmpty)
        XCTAssertNotNil(SettingsStore(defaults: defaults).mutedUntil["swift"])
        settings.muteCommunity("swift", until: .distantPast)
        XCTAssertEqual(store.visibleFeedPosts.count, 1)
        XCTAssertTrue(SettingsStore(defaults: defaults).mutedUntil.isEmpty)
        settings.hideSeenPosts = true
        settings.setHideReadPosts(false, community: "swift")
        XCTAssertTrue(store.visibleFeedPosts.isEmpty)
        await store.refreshPosts(for: feed)
        XCTAssertEqual(store.visibleFeedPosts.count, 1)
        settings.resetToDefaults()
        XCTAssertTrue(settings.communityReadOverrides.isEmpty)
    }

    func testMuteExpiresWithoutReloadingPosts() async throws {
        let suite = "MuteExpiry.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SettingsStore(defaults: defaults)
        let store = OctonautFeatureStore(settings: settings)
        store.posts = [.sample]
        settings.muteCommunity(PostCardModel.sample.community, until: .now.addingTimeInterval(0.1))
        XCTAssertTrue(store.visibleFeedPosts.isEmpty)
        for _ in 0..<50 where !settings.mutedUntil.isEmpty {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertTrue(settings.mutedUntil.isEmpty)
        XCTAssertEqual(store.visibleFeedPosts.count, 1)
    }

    func testCommentNavigationAndRestoringFolds() async {
        let suite = "CommentReading.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        func openPost() async -> OctonautFeatureStore {
            let store = OctonautFeatureStore(settings: SettingsStore(defaults: defaults), screenshotMode: true)
            store.comments = CommentCardModel.samples
            _ = await store.loadPostDetail(for: .sample)
            return store
        }
        let first = await openPost()
        let parent = first.comments[0]
        let child = parent.children[0]
        XCTAssertEqual(first.threadIndex(at: nil), -1)
        XCTAssertEqual(first.threadIndex(at: child.id), 0)
        XCTAssertEqual(first.threadIndex(at: first.comments[1].id), 1)
        first.toggleComment(id: parent.id, repliesOnly: true)
        let second = await openPost()
        XCTAssertFalse(second.comments[0].isCollapsed)
        XCTAssertTrue(second.comments[0].repliesCollapsed)
        XCTAssertFalse(second.visibleComments.contains { $0.id == child.id })
        second.toggleComment(id: parent.id)
        let third = await openPost()
        XCTAssertTrue(third.comments[0].isCollapsed)
        third.toggleComment(id: parent.id)
        let expanded = await openPost()
        XCTAssertTrue(expanded.visibleComments.contains { $0.id == child.id })
    }

    func testEmptyCommentsRequireSuccessfulLoad() {
        let store = OctonautFeatureStore(reddit: FixtureRedditClient())
        store.comments = []
        for state in [OctonautLoadState.idle, .loading, .failed("Offline"), .loginRequired] {
            store.detailState = state
            XCTAssertFalse(store.showsEmptyComments)
        }
        store.detailState = .loaded
        XCTAssertTrue(store.showsEmptyComments)
        store.comments = CommentCardModel.samples
        XCTAssertFalse(store.showsEmptyComments)
    }

    func testCommentPermalinksHaveIndependentDetailCaches() async {
        let thread = Data(#"[{"data":{"children":[{"kind":"t3","data":{"id":"sample","name":"t3_sample","title":"Cached post","subreddit":"swift","permalink":"/r/swift/comments/sample/title/","author":"reader"}}]}},{"data":{"children":[{"kind":"t1","data":{"id":"reply","name":"t1_reply","parent_id":"t3_sample","body":"Cached comment","author":"reply_author","created_utc":1700000000}}]}}]"#.utf8)
        let client = FixtureRedditClient(postData: thread)
        let store = OctonautFeatureStore(reddit: client)
        let post = PostCardModel.sample
        var branch = post
        branch.shareURL = post.shareURL.appendingPathComponent("specific-comment")
        let fullLoaded = await store.loadPostDetail(for: post)
        let branchLoaded = await store.loadPostDetail(for: branch)
        XCTAssertTrue(fullLoaded)
        XCTAssertTrue(branchLoaded)
        let firstRequests = await client.postRequests()
        XCTAssertEqual(firstRequests, 2, "A comment branch must fetch its own thread")
        _ = await store.loadPostDetail(for: post)
        _ = await store.loadPostDetail(for: branch)
        let cachedRequests = await client.postRequests()
        XCTAssertEqual(cachedRequests, 2, "Both destinations should keep independent cached responses")
    }

    func testComposerRejectsRelativeAndNonWebLinks() {
        for value in ["", "   ", "\t\n", "hello", "/relative/path", "//reddit.com/path", "https://", "file:///tmp/file", "javascript:alert(1)", "mailto:a@example.com", "https://exa mple.com"] {
            XCTAssertNil(ComposerLinkValidation.webURL(value), value)
        }
    }

    func testComposerAcceptsAndTrimsAbsoluteWebLinks() {
        XCTAssertEqual(ComposerLinkValidation.webURL("  https://example.com/a?q=1#part\n")?.absoluteString,
                       "https://example.com/a?q=1#part")
        XCTAssertNotNil(ComposerLinkValidation.webURL("http://example.com"))
        XCTAssertNotNil(ComposerLinkValidation.webURL("HTTPS://example.com"))
    }

    func testDuoPostDisablesBothNativeBackGesturesAndRestoresThem() async throws {
        let host = UIHostingController(rootView: Color.clear.background(DuoPostNavigationGestures(isDisabled: true)))
        let navigation = UINavigationController(rootViewController: UIViewController())
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = navigation
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        navigation.pushViewController(host, animated: false)
        try await Task.sleep(for: .milliseconds(200))

        let edge = try XCTUnwrap(navigation.interactivePopGestureRecognizer)
        let content = try XCTUnwrap(navigation.interactiveContentPopGestureRecognizer)
        XCTAssertFalse(edge.isEnabled)
        XCTAssertFalse(content.isEnabled)

        host.rootView = Color.clear.background(DuoPostNavigationGestures(isDisabled: false))
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertTrue(edge.isEnabled)
        XCTAssertTrue(content.isEnabled)
    }

    func testAppendingFeedPostsAndUpdatingRowsKeepsScrollPosition() async throws {
        let (store, host, window, list) = try await makeScrollableFeed()
        defer { window.isHidden = true }
        let offset = list.contentOffset.y

        store.posts.append(contentsOf: (30..<40).map(syntheticFeedPost))
        store.posts[4].score += 1
        store.posts[8].isSeen = true
        try await Task.sleep(for: .milliseconds(350))
        host.view.layoutIfNeeded()

        XCTAssertEqual(store.posts.count, 40)
        XCTAssertEqual(list.contentOffset.y, offset, accuracy: 8)
    }

    func testRemovingFirstFeedPostDoesNotScrollBackToTop() async throws {
        let (store, host, window, list) = try await makeScrollableFeed()
        defer { window.isHidden = true }
        let offset = list.contentOffset.y

        store.posts.removeFirst()
        try await Task.sleep(for: .milliseconds(350))
        host.view.layoutIfNeeded()

        XCTAssertEqual(store.posts.first?.id, "t3_scroll-1")
        XCTAssertGreaterThan(list.contentOffset.y, offset * 0.5,
                             "Removing an offscreen row must not return the reader to the top")
    }

    func testDelayedFeedImageLoadingKeepsVisibleRowsInPlace() async throws {
        let (store, host, window, list) = try await makeScrollableFeed(includesDelayedImages: true)
        defer { window.isHidden = true }
        list.setContentOffset(CGPoint(x: 0, y: 100), animated: false)
        try await Task.sleep(for: .milliseconds(50))
        let imageURL = try XCTUnwrap(store.posts.first?.mediaURL)
        XCTAssertNil(OctonautImageCache.cachedImage(for: imageURL))
        let offset = list.contentOffset.y
        let anchorPath = IndexPath(item: 1, section: 0)
        let anchorY = try XCTUnwrap(list.layoutAttributesForItem(at: anchorPath)).frame.minY - offset

        for _ in 0..<30 where OctonautImageCache.cachedImage(for: imageURL) == nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        try await Task.sleep(for: .milliseconds(100))
        host.view.layoutIfNeeded()
        XCTAssertNotNil(OctonautImageCache.cachedImage(for: imageURL))
        XCTAssertEqual(list.contentOffset.y, offset, accuracy: 1)
        let loadedY = try XCTUnwrap(list.layoutAttributesForItem(at: anchorPath)).frame.minY - list.contentOffset.y
        XCTAssertEqual(loadedY, anchorY, accuracy: 1)
    }

    func testTallFeedImageKeepsItsSizeWhenSafeAreaChanges() async throws {
        let dependencies = AppDependencies.preview()
        dependencies.settings.autoMarkSeenWhileScrolling = false
        let store = OctonautFeatureStore(screenshotMode: true)
        store.posts = (0..<6).map(syntheticFeedPost)
        let imageURL = URL(string: "octonaut-screenshot://delayed-portrait-sizing/\(UUID().uuidString)")!
        store.posts[0].hasMedia = true
        store.posts[0].mediaKind = "image"
        store.posts[0].mediaAspectRatio = 0.25
        store.posts[0].mediaURL = imageURL
        let inset = FeedInsetFixture()
        let host = UIHostingController(rootView: GeometryReader { root in
            NavigationStack {
                FeedView(descriptor: .popular, store: store, router: OctonautFeatureRouter())
                    .safeAreaInset(edge: .top, spacing: 0) {
                        Color.clear.frame(height: inset.top)
                    }
            }
            .environment(\.octonautRootHeight, root.size.height)
        }.environment(dependencies))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.frame = window.bounds
        try await Task.sleep(for: .milliseconds(150))
        host.view.layoutIfNeeded()

        func findList(_ view: UIView) -> UICollectionView? {
            if let list = view as? UICollectionView { return list }
            return view.subviews.lazy.compactMap(findList).first
        }
        func firstRowHeight(_ list: UICollectionView) throws -> CGFloat {
            list.layoutIfNeeded()
            return try XCTUnwrap(list.layoutAttributesForItem(at: IndexPath(item: 0, section: 0))).frame.height
        }

        let list = try XCTUnwrap(findList(host.view))
        for _ in 0..<30 where OctonautImageCache.cachedImage(for: imageURL) == nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertNotNil(OctonautImageCache.cachedImage(for: imageURL))
        try await Task.sleep(for: .milliseconds(150))
        host.view.layoutIfNeeded()
        let initialViewportHeight = list.bounds.height
        let initialRowHeight = try firstRowHeight(list)
        XCTAssertGreaterThan(initialRowHeight, 500)

        inset.top = 58
        try await Task.sleep(for: .milliseconds(300))
        host.view.layoutIfNeeded()
        XCTAssertEqual(list.bounds.height, initialViewportHeight, accuracy: 1)
        XCTAssertEqual(try firstRowHeight(list), initialRowHeight, accuracy: 2)

        window.frame = CGRect(x: 0, y: 0, width: 400, height: 700)
        host.view.frame = window.bounds
        try await Task.sleep(for: .milliseconds(300))
        host.view.layoutIfNeeded()
        XCTAssertEqual(window.bounds.height, 700, accuracy: 1)
        XCTAssertEqual(list.bounds.height, initialViewportHeight - 100, accuracy: 1)
        XCTAssertLessThan(try firstRowHeight(list), initialRowHeight - 75)
    }

    private func makeScrollableFeed(includesDelayedImages: Bool = false) async throws -> (OctonautFeatureStore, UIViewController, UIWindow, UICollectionView) {
        let dependencies = AppDependencies.preview()
        dependencies.settings.autoMarkSeenWhileScrolling = false
        let store = OctonautFeatureStore(screenshotMode: true)
        store.posts = (0..<30).map(syntheticFeedPost)
        if includesDelayedImages {
            store.posts[0].hasMedia = true
            store.posts[0].mediaKind = "image"
            store.posts[0].mediaAspectRatio = 0.25
            store.posts[0].mediaURL = URL(string: "octonaut-screenshot://delayed-portrait-sizing/\(UUID().uuidString)")
        }
        let host = UIHostingController(rootView: NavigationStack {
            FeedView(descriptor: .popular, store: store, router: OctonautFeatureRouter())
        }.environment(dependencies))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        try await Task.sleep(for: .milliseconds(includesDelayedImages ? 100 : 350))
        host.view.layoutIfNeeded()
        func findList(_ view: UIView) -> UICollectionView? {
            if let list = view as? UICollectionView { return list }
            return view.subviews.lazy.compactMap(findList).first
        }
        let list = try XCTUnwrap(findList(host.view))
        XCTAssertGreaterThan(list.contentSize.height, list.bounds.height + 1000)
        list.setContentOffset(CGPoint(x: 0, y: 1200), animated: false)
        try await Task.sleep(for: .milliseconds(includesDelayedImages ? 50 : 150))
        XCTAssertGreaterThan(list.contentOffset.y, 1000)
        return (store, host, window, list)
    }

    private func syntheticFeedPost(_ index: Int) -> PostCardModel {
        PostCardModel(
            id: "t3_scroll-\(index)", community: "swift", author: "fixture",
            title: "Synthetic post \(index)", body: "Text only feed row \(index).",
            score: index, comments: 0, age: "1h", vote: 0, isSaved: false,
            isSeen: false, isNSFW: false, isSpoiler: false, isSticky: false,
            isVideo: false, hasMedia: false, mediaTitle: "",
            shareURL: URL(string: "https://www.reddit.com/r/swift/comments/scroll\(index)")!
        )
    }

    func testCachedPortraitGalleryTileUsesPortraitHeightOnFirstLayout() throws {
        let url = URL(string: "octonaut-screenshot://portrait-sizing")!
        let image = try XCTUnwrap(OctonautImageCache.cachedImage(for: url))
        XCTAssertEqual(image.size.width / image.size.height, 0.25, accuracy: 0.001)

        var post = syntheticFeedPost(0)
        post.hasMedia = true
        post.mediaKind = "image"
        post.mediaURL = url
        post.mediaAspectRatio = 0.25
        let item = try XCTUnwrap(GalleryMediaItem.items(from: [post]).first)
        let host = UIHostingController(rootView: GalleryMediaTile(item: item, onOpen: {})
            .frame(width: 160)
            .fixedSize(horizontal: false, vertical: true))

        let firstSize = host.sizeThatFits(in: CGSize(width: 160, height: 1000))
        XCTAssertEqual(firstSize.width, 160, accuracy: 1)
        XCTAssertEqual(firstSize.height, 640, accuracy: 1,
                       "A cached portrait tile must reserve its full height before its loading task runs")
    }

    func testFourColumnGalleryKeepsOffsetWhenScrollingBackThroughCachedMedia() async throws {
        let portraitURL = URL(string: "octonaut-screenshot://portrait-sizing")!
        let landscapeURL = URL(string: "octonaut-screenshot://landscape-sizing")!
        XCTAssertNotNil(OctonautImageCache.cachedImage(for: portraitURL))
        XCTAssertNotNil(OctonautImageCache.cachedImage(for: landscapeURL))

        let store = OctonautFeatureStore(screenshotMode: true)
        store.posts = (0..<120).map { index in
            var post = syntheticFeedPost(index)
            let portrait = index % 3 != 0
            post.hasMedia = true
            post.mediaKind = "image"
            post.mediaURL = portrait ? portraitURL : landscapeURL
            post.mediaAspectRatio = portrait ? 0.25 : 4
            return post
        }
        let host = UIHostingController(rootView: NavigationStack {
            GalleryView(descriptor: .popular, store: store, router: OctonautFeatureRouter(), columnCount: 4)
        }.environment(AppDependencies.preview()))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 660, height: 800))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.frame = window.bounds
        try await Task.sleep(for: .milliseconds(250))
        host.view.layoutIfNeeded()

        func findScroll(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, scroll.contentSize.height > 2000 { return scroll }
            return view.subviews.lazy.compactMap(findScroll).first
        }
        let scroll = try XCTUnwrap(findScroll(host.view))
        XCTAssertGreaterThan(scroll.contentSize.height, scroll.bounds.height + 3000)
        scroll.setContentOffset(CGPoint(x: 0, y: 4000), animated: false)
        try await Task.sleep(for: .milliseconds(150))
        scroll.setContentOffset(CGPoint(x: 0, y: 2000), animated: false)
        host.view.layoutIfNeeded()
        let upwardOffset = scroll.contentOffset.y
        try await Task.sleep(for: .milliseconds(250))
        host.view.layoutIfNeeded()

        XCTAssertEqual(scroll.contentOffset.y, upwardOffset, accuracy: 1,
                       "Cached portrait tiles appearing above the viewport must not shift the scroll position")
    }

    func testFourColumnGalleryKeepsPositionWhileDelayedPortraitsLoadAndPostsAppend() async throws {
        let dependencies = AppDependencies.preview()
        let store = OctonautFeatureStore(screenshotMode: true)
        func galleryPosts(_ range: Range<Int>) -> [PostCardModel] {
            range.map { index in
                var post = syntheticFeedPost(index)
                post.hasMedia = true
                post.mediaKind = "image"
                if index.isMultiple(of: 4) {
                    post.mediaURL = URL(string: "octonaut-screenshot://landscape-sizing")!
                    post.mediaAspectRatio = 4
                } else {
                    post.mediaURL = URL(string: "octonaut-screenshot://delayed-portrait-sizing/\(UUID().uuidString)")!
                    post.mediaAspectRatio = 0.25
                }
                return post
            }
        }
        store.posts = galleryPosts(0..<180)
        let host = UIHostingController(rootView: NavigationStack {
            GalleryView(descriptor: .popular, store: store, router: OctonautFeatureRouter(), columnCount: 4)
        }.environment(dependencies))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 660, height: 800))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.frame = window.bounds
        try await Task.sleep(for: .milliseconds(150))
        host.view.layoutIfNeeded()

        func findScroll(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView, scroll.contentSize.height > 2000 { return scroll }
            return view.subviews.lazy.compactMap(findScroll).first
        }
        let scroll = try XCTUnwrap(findScroll(host.view))

        let initialContentHeight = scroll.contentSize.height
        for (down, up) in [(CGFloat(3000), CGFloat(1500)), (4500, 2250), (5500, 2750)] {
            XCTAssertGreaterThan(scroll.contentSize.height, down + scroll.bounds.height)
            scroll.setContentOffset(CGPoint(x: 0, y: down), animated: false)
            try await Task.sleep(for: .milliseconds(80))
            scroll.setContentOffset(CGPoint(x: 0, y: up), animated: false)
            let upwardOffset = scroll.contentOffset.y
            XCTAssertEqual(upwardOffset, up, accuracy: 1)


            for _ in 0..<9 {
                try await Task.sleep(for: .milliseconds(100))
                host.view.layoutIfNeeded()
                XCTAssertEqual(scroll.contentOffset.y, upwardOffset, accuracy: 24,
                               "Decoding tiles above the viewport moved the gallery after scrolling up")
            }
        }

        XCTAssertEqual(scroll.contentSize.height, initialContentHeight, accuracy: 1,
                       "Known image dimensions must keep gallery content height stable during scrolling")
        store.posts.append(contentsOf: galleryPosts(180..<260))
        try await Task.sleep(for: .milliseconds(150))
        host.view.layoutIfNeeded()
        XCTAssertEqual(store.posts.count, 260)
        XCTAssertGreaterThan(scroll.contentSize.height, 7000 + scroll.bounds.height)
        scroll.setContentOffset(CGPoint(x: 0, y: 7000), animated: false)
        try await Task.sleep(for: .milliseconds(80))
        scroll.setContentOffset(CGPoint(x: 0, y: 3500), animated: false)
        let upwardOffset = scroll.contentOffset.y
        XCTAssertEqual(upwardOffset, 3500, accuracy: 1)
        for _ in 0..<9 {
            try await Task.sleep(for: .milliseconds(100))
            host.view.layoutIfNeeded()
            XCTAssertEqual(scroll.contentOffset.y, upwardOffset, accuracy: 24,
                           "Appending posts and decoding tiles moved the gallery after scrolling up")
        }
    }

    func testGalleryKeepsVisibleRowWhenUnknownPortraitsResolve() async throws {
        try await assertGalleryKeepsVisibleRowWhenPortraitsResolve(urlCount: 1)
    }

    func testGalleryKeepsVisibleRowWhenDifferentPortraitsResolveTogether() async throws {
        try await assertGalleryKeepsVisibleRowWhenPortraitsResolve(urlCount: 4)
    }

    private func assertGalleryKeepsVisibleRowWhenPortraitsResolve(urlCount: Int) async throws {
        let urls = (0..<urlCount).map { _ in
            URL(string: "octonaut-screenshot://delayed-portrait-sizing/\(UUID().uuidString)")!
        }
        let url = urls[0]
        let store = OctonautFeatureStore(screenshotMode: true)
        store.posts = (0..<120).map { index in
            var post = syntheticFeedPost(index)
            post.hasMedia = true
            post.mediaKind = "image"
            post.mediaURL = urls[index % urlCount]
            post.mediaAspectRatio = nil
            return post
        }
        let host = UIHostingController(rootView: GalleryView(
            descriptor: .popular, store: store, router: OctonautFeatureRouter(), columnCount: 4
        ).environment(AppDependencies.preview()))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 660, height: 800))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.frame = window.bounds
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        func findScroll(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView { return scroll }
            return view.subviews.lazy.compactMap(findScroll).first
        }
        let scroll = try XCTUnwrap(findScroll(host.view))
        XCTAssertNil(OctonautImageCache.cachedImage(for: url))
        let tileWidth = (scroll.bounds.width - 20) / 4
        let initialOffset: CGFloat = 1200
        let row = floor((initialOffset - 4) / (tileWidth + 4))
        scroll.setContentOffset(CGPoint(x: 0, y: initialOffset), animated: false)
        try await Task.sleep(for: .milliseconds(900))
        host.view.setNeedsLayout()
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertNotNil(OctonautImageCache.cachedImage(for: url))
        XCTAssertEqual(scroll.contentOffset.y, initialOffset + row * tileWidth * 3, accuracy: 2,
                       "The visible row must stay at the same screen position when images above it grow")
    }

    func testInlinePortraitMediaFitsViewportHeight() async throws {
        try await assertInlineMediaSize(image: "portrait-sizing", maximumHeight: 600, expectedHeight: 600)
    }

    func testInlineLandscapeMediaKeepsNaturalHeight() async throws {
        try await assertInlineMediaSize(image: "landscape-sizing", maximumHeight: 600, expectedHeight: 100)
    }

    func testInlinePortraitMediaFitsShortViewport() async throws {
        try await assertInlineMediaSize(image: "portrait-sizing", maximumHeight: 250, expectedHeight: 250)
    }

    func testInlineDetailMediaKeepsUncappedHeight() async throws {
        try await assertInlineMediaSize(image: "portrait-sizing", maximumHeight: nil, expectedHeight: 1600)
    }

    func testInlineImageReservesItsLoadedHeightWhileRequestIsPending() async throws {
        try await assertDelayedInlineImageHeight(aspectRatio: 0.25, expectedHeight: 600)
    }

    func testInlineImageWithoutDimensionsKeepsFallbackHeightAfterLoading() async throws {
        try await assertDelayedInlineImageHeight(aspectRatio: nil, expectedHeight: 225)
    }

    private func assertDelayedInlineImageHeight(aspectRatio: CGFloat?, expectedHeight: CGFloat) async throws {
        let url = URL(string: "octonaut-screenshot://delayed-portrait-sizing/\(UUID().uuidString)")!
        var post = PostCardModel.screenshotCat
        post.mediaURL = url
        post.mediaAspectRatio = aspectRatio
        var height: CGFloat = 0
        let content = OctonautInlineMediaView(post: post, maximumHeight: 600)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            .frame(width: 400)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxHeight: .infinity, alignment: .top)
            .environment(AppDependencies.preview())
        let host = UIHostingController(rootView: content)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.frame = window.bounds
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        host.view.layoutIfNeeded()
        let loadingHeight = height
        XCTAssertNil(OctonautImageCache.cachedImage(for: url))
        XCTAssertEqual(loadingHeight, expectedHeight, accuracy: 1)

        for _ in 0..<30 where OctonautImageCache.cachedImage(for: url) == nil {
            try await Task.sleep(for: .milliseconds(100))
        }
        host.view.layoutIfNeeded()
        XCTAssertNotNil(OctonautImageCache.cachedImage(for: url), "The delayed synthetic image should finish loading")
        XCTAssertEqual(height, loadingHeight, accuracy: 1)
        XCTAssertEqual(height, expectedHeight, accuracy: 1)
    }

    private func assertInlineMediaSize(image: String, maximumHeight: CGFloat?, expectedHeight: CGFloat) async throws {
        var post = PostCardModel.screenshotCat
        post.mediaURL = URL(string: "octonaut-screenshot://\(image)")
        post.mediaAspectRatio = image == "portrait-sizing" ? 0.25 : 4
        var measuredSize = CGSize.zero
        let content = OctonautInlineMediaView(post: post, maximumHeight: maximumHeight)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { measuredSize = $0 }
            .frame(width: 400)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxHeight: .infinity, alignment: .top)
            .environment(AppDependencies.preview())
        let host = UIHostingController(rootView: content)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 400, height: 800))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.frame = window.bounds
        host.view.layoutIfNeeded()
        try await Task.sleep(for: .milliseconds(150))
        host.view.layoutIfNeeded()
        XCTAssertEqual(measuredSize.width, 400, accuracy: 1)
        XCTAssertEqual(measuredSize.height, expectedHeight, accuracy: 1)
    }

    func testDuoSearchKeepsFocusWhenSoftwareKeyboardAppears() async throws {
        let previousFixture = ProcessInfo.processInfo.environment["OCTONAUT_SCREENSHOT"]
        setenv("OCTONAUT_SCREENSHOT", "feeds", 1)
        defer {
            if let previousFixture { setenv("OCTONAUT_SCREENSHOT", previousFixture, 1) }
            else { unsetenv("OCTONAUT_SCREENSHOT") }
        }
        let dependencies = AppDependencies.preview()
        dependencies.settings.feedOnLeftWhenViewingPosts = true
        dependencies.settings.showBottomNavigationOnLargeScreens = false
        let host = UIHostingController(rootView: OctonautTabsView(store: .preview)
            .environment(dependencies).environment(\.horizontalSizeClass, .regular))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        guard UIDevice.current.userInterfaceIdiom == .phone,
              window.bounds.width >= 620, window.bounds.height >= 600 else {
            throw XCTSkip("Requires an unfolded Duo simulator")
        }
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(1))
        var searches: [UITextField] = []
        func inspect(_ view: UIView) {
            if let field = view as? UITextField, field.accessibilityIdentifier == "duo-community-search" {
                searches.append(field)
            }
            view.subviews.forEach(inspect)
        }
        inspect(host.view)
        let search = try XCTUnwrap(searches.first, "Run this keyboard regression on an unfolded Duo simulator")
        let keyboardShown = expectation(forNotification: UIResponder.keyboardDidShowNotification, object: nil) { notification in
            guard let frame = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect else { return false }
            return frame.height > 100
        }
        XCTAssertTrue(search.becomeFirstResponder())
        await fulfillment(of: [keyboardShown], timeout: 5)
        try await Task.sleep(for: .seconds(2))
        XCTAssertTrue(search.isFirstResponder)
        XCTAssertNotNil(search.window)
        search.insertText("swift")
        XCTAssertEqual(search.text, "swift")
        let accessory = try XCTUnwrap(search.inputAccessoryView)
        let done = try XCTUnwrap(accessory.subviews.compactMap { $0 as? UIButton }.first)
        accessory.layoutIfNeeded()
        XCTAssertEqual(accessory.bounds.width, window.bounds.width, accuracy: 1)
        XCTAssertEqual(accessory.bounds.maxX - done.frame.maxX, 16, accuracy: 1)
        XCTAssertEqual(done.frame.minY, 8, accuracy: 1)
        XCTAssertEqual(accessory.bounds.maxY - done.frame.maxY, 8, accuracy: 1)
        XCTAssertGreaterThanOrEqual(done.bounds.height, 44)
        done.sendActions(for: .touchUpInside)
        XCTAssertFalse(search.isFirstResponder)
        XCTAssertEqual(search.text, "swift")
        XCTAssertTrue(search.becomeFirstResponder())
        XCTAssertEqual(search.delegate?.textFieldShouldReturn?(search), true)
        XCTAssertFalse(search.isFirstResponder)

    }

    func testOpeningPostDismissesCommunitySearchWithoutClearingQuery() async throws {
        let router = OctonautFeatureRouter()
        let host = UIHostingController(rootView: NavigationStack {
            PostsRootView(store: .preview, router: router, usesDuoSidebar: true)
        }.environment(AppDependencies.preview()))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        defer { window.isHidden = true }
        try await Task.sleep(for: .seconds(1))
        func findSearch(_ view: UIView) -> UITextField? {
            if let field = view as? UITextField, field.accessibilityIdentifier == "duo-community-search" { return field }
            return view.subviews.lazy.compactMap(findSearch).first
        }
        let search = try XCTUnwrap(findSearch(host.view))
        XCTAssertTrue(search.becomeFirstResponder())
        search.insertText("swift")
        router.push(.post(.screenshotCoast))
        try await Task.sleep(for: .seconds(1))
        XCTAssertFalse(search.isFirstResponder)
        XCTAssertEqual(search.text, "swift")
        router.popToRoot()
        try await Task.sleep(for: .seconds(1))
        XCTAssertEqual(search.text, "swift")
        XCTAssertTrue(search.becomeFirstResponder())
    }

    func testDuoSidebarUsesColumnBounds() async throws {
        let previousFixture = ProcessInfo.processInfo.environment["OCTONAUT_SCREENSHOT"]
        setenv("OCTONAUT_SCREENSHOT", "feeds", 1)
        defer {
            if let previousFixture { setenv("OCTONAUT_SCREENSHOT", previousFixture, 1) }
            else { unsetenv("OCTONAUT_SCREENSHOT") }
        }
        let dependencies = AppDependencies.preview()
        dependencies.settings.feedOnLeftWhenViewingPosts = true
        dependencies.settings.showBottomNavigationOnLargeScreens = false
        let host = UIHostingController(rootView: OctonautTabsView(store: .preview)
            .environment(dependencies).environment(\.horizontalSizeClass, .regular))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 951, height: 669))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.frame = window.bounds
        try await Task.sleep(for: .seconds(1))
        host.view.layoutIfNeeded()
        var searches: [UITextField] = []
        var sidebarLists: [UICollectionView] = []
        func inspect(_ view: UIView) {
            let frame = view.convert(view.bounds, to: window)
            if let search = view as? UITextField, frame.maxX < 240 { searches.append(search) }
            if let list = view as? UICollectionView, frame.minX == 0 { sidebarLists.append(list) }
            for child in view.subviews { inspect(child) }
        }
        inspect(host.view)
        let search = try XCTUnwrap(searches.first)
        let searchFrame = search.convert(search.bounds, to: window)
        XCTAssertGreaterThanOrEqual(searchFrame.maxX, 215)
        XCTAssertTrue(search is UISearchTextField)
        let list = try XCTUnwrap(sidebarLists.first)
        let listFrame = list.convert(list.bounds, to: window)
        XCTAssertEqual(listFrame.width, 240, accuracy: 0.5)
        XCTAssertEqual(listFrame.maxY, window.bounds.maxY, accuracy: 0.5)
        XCTAssertTrue(search.becomeFirstResponder())
        search.text = "swift"
        search.sendActions(for: .editingChanged)
        try await Task.sleep(for: .seconds(1))
        host.view.layoutIfNeeded()
        XCTAssertTrue(search.isFirstResponder)
        XCTAssertNotNil(search.window)
    }

    func testDuoInteriorColumnsDoNotReserveSideNavigationSpace() async throws {
        let previousFixture = ProcessInfo.processInfo.environment["OCTONAUT_SCREENSHOT"]
        defer {
            if let previousFixture { setenv("OCTONAUT_SCREENSHOT", previousFixture, 1) }
            else { unsetenv("OCTONAUT_SCREENSHOT") }
        }
        for fixture in ["feeds", "detail"] {
            setenv("OCTONAUT_SCREENSHOT", fixture, 1)
            let dependencies = AppDependencies.preview()
            dependencies.settings.feedOnLeftWhenViewingPosts = true
            dependencies.settings.showBottomNavigationOnLargeScreens = false
            let root = OctonautTabsView(store: .preview)
                .environment(dependencies)
                .environment(\.horizontalSizeClass, .regular)
            let host = UIHostingController(rootView: root)
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 951, height: 669))
            window.rootViewController = host
            window.makeKeyAndVisible()
            host.view.frame = window.bounds
            try await Task.sleep(for: .seconds(1))
            host.view.layoutIfNeeded()
            var interiorLists: [UICollectionView] = []
            func collect(_ view: UIView) {
                let frame = view.convert(view.bounds, to: window)
                if let list = view as? UICollectionView, frame.width > 1, frame.maxX < window.bounds.maxX - 1 {
                    interiorLists.append(list)
                }
                for child in view.subviews { collect(child) }
            }
            collect(host.view)
            XCTAssertFalse(interiorLists.isEmpty, fixture)
            for list in interiorLists {
                XCTAssertEqual(list.safeAreaInsets.right, 0, accuracy: 0.5, fixture)
            }
            window.isHidden = true
        }
    }

    func testSelectingDifferentPostResetsDetailScroll() async throws {
        let dependencies = AppDependencies.preview()
        let store = OctonautFeatureStore(screenshotMode: true)
        let router = OctonautFeatureRouter()
        var first = post(id: "t3_first", isNSFW: false, isSpoiler: false)
        first.hasMedia = false
        first.body = Array(repeating: "Long post content for scrolling.", count: 100).joined(separator: "\n\n")
        var second = post(id: "t3_second", isNSFW: false, isSpoiler: false)
        second.hasMedia = false
        second.body = first.body
        func detail(_ post: PostCardModel) -> some View {
            PostDetailView(post: post, store: store, router: router)
                .environment(dependencies)
                .environment(\.octonautDuoPostDetail, true)
        }
        let host = UIHostingController(rootView: detail(first))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.first as? UIWindowScene)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        defer { window.isHidden = true }
        func findScroll(_ view: UIView) -> UIScrollView? {
            if let scroll = view as? UIScrollView { return scroll }
            return view.subviews.lazy.compactMap(findScroll).first
        }
        try await Task.sleep(for: .milliseconds(300))
        host.view.layoutIfNeeded()
        let original = try XCTUnwrap(findScroll(host.view))
        XCTAssertGreaterThan(original.contentSize.height, original.bounds.height + 300)
        original.setContentOffset(CGPoint(x: 0, y: 250), animated: false)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertGreaterThan(original.contentOffset.y, 200)

        first.score += 1
        host.rootView = detail(first)
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertGreaterThan(try XCTUnwrap(findScroll(host.view)).contentOffset.y, 200)

        host.rootView = detail(second)
        try await Task.sleep(for: .milliseconds(300))
        host.view.layoutIfNeeded()
        XCTAssertEqual(store.detailPost?.id, second.id)
        let updated = try XCTUnwrap(findScroll(host.view))
        XCTAssertEqual(updated.contentOffset.y, -updated.adjustedContentInset.top, accuracy: 1)
    }

    func testPostRowFitsNarrowColumn() {
        var post = PostCardModel.screenshotCoast
        post.age = "6 hours ago"
        post.hasMedia = false
        post.community = "auscorp"
        post.author = "The_Craftiest_Hobo"
        post.title = "Deloitte strikes again with poor governance"
        let view = OctonautPostRow(post: post, onUserOpen: { _ in }, onVote: { _ in }, onSave: {}, onComments: {})
            .environment(AppDependencies.preview())
        let host = UIHostingController(rootView: view)
        for width in [280.0, 320.0, 350.0, 400.0] {
            let size = host.sizeThatFits(in: CGSize(width: width, height: 1000))
            print("FEED_FIT proposed=\(width) fitted=\(size)")
            XCTAssertLessThanOrEqual(size.width, width + 0.5)
        }
    }

    func testConcurrentAnonymousRequestsShareCookieBootstrap() async throws {
        AnonymousBootstrapProtocol.reset(seedStatuses: [200], delaySeed: true)
        let client = makeAnonymousBootstrapClient()
        try await withThrowingTaskGroup(of: Void.self) { group in
            for _ in 0..<3 {
                group.addTask {
                    _ = try await client.listing(ListingRequest(feed: FeedDescriptor(destination: .community("swift")), responseCachePolicy: .reloadIgnoringCache), account: nil)
                }
            }
            try await group.waitForAll()
        }
        XCTAssertEqual(AnonymousBootstrapProtocol.seedRequests.count, 1)
        XCTAssertEqual(AnonymousBootstrapProtocol.jsonRequests.count, 3)
        let seed = try XCTUnwrap(AnonymousBootstrapProtocol.seedRequests.first)
        XCTAssertEqual(seed.url?.absoluteString, "https://old.reddit.com/")
        XCTAssertEqual(seed.httpMethod, "HEAD")
        XCTAssertNil(seed.value(forHTTPHeaderField: "Cookie"))
        XCTAssertNil(seed.value(forHTTPHeaderField: "X-Modhash"))
    }

    func testSuccessfulAnonymousBootstrapIsSkippedOnLaterRequests() async throws {
        AnonymousBootstrapProtocol.reset(seedStatuses: [200])
        let client = makeAnonymousBootstrapClient()
        for _ in 0..<3 {
            _ = try await client.listing(ListingRequest(feed: FeedDescriptor(destination: .community("swift")), responseCachePolicy: .reloadIgnoringCache), account: nil)
        }
        XCTAssertEqual(AnonymousBootstrapProtocol.seedRequests.count, 1)
        XCTAssertEqual(AnonymousBootstrapProtocol.jsonRequests.count, 3)
    }

    func testRefusedAnonymousBootstrapRetriesThenStopsAfterSuccess() async throws {
        AnonymousBootstrapProtocol.reset(seedStatuses: [403, 200])
        let client = makeAnonymousBootstrapClient()
        for _ in 0..<3 {
            _ = try await client.listing(ListingRequest(feed: FeedDescriptor(destination: .community("swift")), responseCachePolicy: .reloadIgnoringCache), account: nil)
        }
        XCTAssertEqual(AnonymousBootstrapProtocol.seedRequests.count, 2)
        XCTAssertEqual(AnonymousBootstrapProtocol.jsonRequests.count, 3)
    }

    func testTransportFailureDuringAnonymousBootstrapCanRetry() async throws {
        // A nil status returns a synthetic transport error.
        AnonymousBootstrapProtocol.reset(seedStatuses: [nil, 200])
        let client = makeAnonymousBootstrapClient()
        for _ in 0..<3 {
            _ = try await client.listing(ListingRequest(feed: FeedDescriptor(destination: .community("swift")), responseCachePolicy: .reloadIgnoringCache), account: nil)
        }
        XCTAssertEqual(AnonymousBootstrapProtocol.seedRequests.count, 2)
    }

    func testAuthenticatedFeedDoesNotBootstrapAnonymousCookies() async throws {
        AnonymousBootstrapProtocol.reset(seedStatuses: [200])
        let account = AccountID()
        let vault = InMemoryCredentialVault(values: [account: RedditCredential(cookieValue: "synthetic-session")])
        let client = makeAnonymousBootstrapClient(vault: vault)
        _ = try await client.listing(ListingRequest(feed: FeedDescriptor(destination: .url(URL(string: "https://www.reddit.com/r/swift/hot.json")!)), responseCachePolicy: .reloadIgnoringCache), account: account)
        XCTAssertTrue(AnonymousBootstrapProtocol.seedRequests.isEmpty)
        XCTAssertEqual(AnonymousBootstrapProtocol.jsonRequests.first?.value(forHTTPHeaderField: "Cookie"),
                       "reddit_session=synthetic-session")
    }

    func testAnonymousCookiesAreNotSentWithAccountRequests() async throws {
        AnonymousBootstrapProtocol.reset(seedStatuses: [200])
        let account = AccountID()
        let vault = InMemoryCredentialVault(values: [account: RedditCredential(cookieValue: "synthetic-session")])
        let client = makeAnonymousBootstrapClient(vault: vault)
        _ = try await client.listing(ListingRequest(feed: FeedDescriptor(destination: .community("swift")), responseCachePolicy: .reloadIgnoringCache), account: nil)
        _ = try await client.listing(ListingRequest(feed: FeedDescriptor(destination: .url(URL(string: "https://www.reddit.com/r/swift/hot.json")!)), responseCachePolicy: .reloadIgnoringCache), account: account)
        _ = try await client.listing(ListingRequest(feed: FeedDescriptor(destination: .community("swift")), responseCachePolicy: .reloadIgnoringCache), account: nil)

        let requests = AnonymousBootstrapProtocol.jsonRequests
        XCTAssertEqual(requests.count, 3)
        XCTAssertEqual(requests[1].value(forHTTPHeaderField: "Cookie"), "reddit_session=synthetic-session")
        XCTAssertFalse(requests[2].value(forHTTPHeaderField: "Cookie")?.contains("reddit_session") ?? false)
    }

    private func makeAnonymousBootstrapClient(
        vault: InMemoryCredentialVault = InMemoryCredentialVault()
    ) -> URLSessionRedditClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [AnonymousBootstrapProtocol.self]
        return URLSessionRedditClient(credentialVault: vault, sessionConfiguration: configuration)
    }

    func testCustomFeedsStayInCloudWhenUserLogsOutAndReturnForSameUsername() async throws {
        let dependencies = AppDependencies.preview()
        let settings = dependencies.settings
        // The preview suite can contain feeds from other preview runs.
        settings.removeAllData()
        let cloud = MemoryFeedCloud()
        settings.startCustomFeedSync(using: cloud)
        let firstAccount = Account(username: "Reader", health: .healthy)
        try await dependencies.persistence.saveAccount(firstAccount)
        await dependencies.accounts.load()
        settings.customFeeds = [CustomFeed(name: "Tech", communities: ["swift"])]
        let owned = try XCTUnwrap(settings.customFeeds.first)
        XCTAssertEqual(owned.ownerUsername, "reader")
        let cloudBeforeLogout = cloud.values

        try await dependencies.accounts.logOut()
        XCTAssertTrue(settings.customFeeds.isEmpty)
        XCTAssertEqual(cloud.values, cloudBeforeLogout)

        // Logging in creates a new local ID after logout removed the old account.
        let newAccount = Account(username: "READER", health: .healthy)
        try await dependencies.persistence.saveAccount(newAccount)
        await dependencies.accounts.load()
        try await dependencies.accounts.select(newAccount.id)
        XCTAssertEqual(settings.customFeeds, [owned])
    }

    func testCustomFeedSyncAndDeletionAreScopedToUsername() throws {
        let settings = SettingsStore(defaults: UserDefaults(suiteName: "OwnedFeed.A.\(UUID())")!)
        let cloud = MemoryFeedCloud()
        settings.startCustomFeedSync(using: cloud)
        settings.setCustomFeedUser("alice")
        settings.customFeeds = [CustomFeed(name: "Alice's feed", communities: ["swift"])]
        let aliceFeed = try XCTUnwrap(settings.customFeeds.first)
        settings.setCustomFeedUser("bob")
        XCTAssertTrue(settings.customFeeds.isEmpty)
        settings.customFeeds = [CustomFeed(name: "Bob's feed", communities: ["games"])]
        settings.customFeeds = []
        settings.setCustomFeedUser("alice")
        XCTAssertEqual(settings.customFeeds, [aliceFeed])

        let otherDevice = SettingsStore(defaults: UserDefaults(suiteName: "OwnedFeed.B.\(UUID())")!)
        otherDevice.startCustomFeedSync(using: cloud)
        XCTAssertTrue(otherDevice.customFeeds.isEmpty)
        otherDevice.setCustomFeedUser("ALICE")
        XCTAssertEqual(otherDevice.customFeeds, [aliceFeed])
        otherDevice.setCustomFeedUser("bob")
        XCTAssertTrue(otherDevice.customFeeds.isEmpty)
    }

    func testLegacyFeedsAreAssignedOnceAndAnonymousFeedsStaySeparate() throws {
        let defaults = UserDefaults(suiteName: "OwnedFeed.Legacy.\(UUID())")!
        let legacy = CustomFeed(name: "Old feed", communities: ["swift"], ownerUsername: nil)
        defaults.set(try JSONEncoder().encode([legacy]), forKey: "feeds.custom")
        let settings = SettingsStore(defaults: defaults)
        XCTAssertTrue(settings.customFeeds.isEmpty)
        settings.setCustomFeedUser("alice")
        XCTAssertEqual(settings.customFeeds.first?.ownerUsername, "alice")
        settings.setCustomFeedUser("bob")
        XCTAssertTrue(settings.customFeeds.isEmpty)
        settings.setCustomFeedUser(nil)
        settings.customFeeds = [CustomFeed(name: "Anonymous feed", communities: ["games"])]
        settings.setCustomFeedUser("alice")
        XCTAssertEqual(settings.customFeeds.map(\.name), ["Old feed"])
        let restarted = SettingsStore(defaults: defaults)
        XCTAssertEqual(restarted.customFeeds.map(\.name), ["Anonymous feed"])
        restarted.setCustomFeedUser("alice")
        XCTAssertEqual(restarted.customFeeds.map(\.name), ["Old feed"])
    }

    func testFeedVideoAudioDefaultsOffAndPersists() {
        let defaults = UserDefaults(suiteName: "FeedVideoAudio.\(UUID())")!
        let settings = SettingsStore(defaults: defaults)
        XCTAssertFalse(settings.playFeedVideoAudio)

        settings.playFeedVideoAudio = true
        XCTAssertTrue(SettingsStore(defaults: defaults).playFeedVideoAudio)
    }

    func testCustomFeedsSyncCreateEditDeleteAndKeepOfflineCopiesDeleted() throws {
        let aDefaults = UserDefaults(suiteName: "FeedSync.A.\(UUID())")!
        let bDefaults = UserDefaults(suiteName: "FeedSync.B.\(UUID())")!
        let a = SettingsStore(defaults: aDefaults)
        let b = SettingsStore(defaults: bDefaults)
        let cloud = MemoryFeedCloud()
        a.startCustomFeedSync(using: cloud)
        b.startCustomFeedSync(using: cloud)
        let feed = CustomFeed(name: "Games", communities: ["games", "valheim"])
        a.customFeeds = [feed]
        b.mergeCustomFeedsFromCloud()
        XCTAssertEqual(b.customFeeds, [feed])
        b.customFeeds[0].name = "Gaming"
        b.customFeeds[0].communities.append("macgaming")
        a.mergeCustomFeedsFromCloud()
        XCTAssertEqual(a.customFeeds, b.customFeeds)
        a.customFeeds = []
        // A stale device reconnects without making any edits.
        let restartedB = SettingsStore(defaults: bDefaults)
        restartedB.startCustomFeedSync(using: cloud)
        XCTAssertTrue(restartedB.customFeeds.isEmpty)
        XCTAssertTrue(a.customFeeds.isEmpty)
        let deletion = try JSONDecoder().decode(CustomFeedSyncRecord.self, from: XCTUnwrap(cloud.values[CustomFeedSyncRecord.key(for: feed.id)]))
        XCTAssertNil(deletion.feed)
    }

    func testCustomFeedSyncMergesSeparateDeviceEditsAndMigratesLocalFeeds() {
        let a = SettingsStore(defaults: UserDefaults(suiteName: "FeedSync.A.\(UUID())")!)
        let b = SettingsStore(defaults: UserDefaults(suiteName: "FeedSync.B.\(UUID())")!)
        let cloud = MemoryFeedCloud()
        let games = CustomFeed(name: "Games", communities: ["games"])
        let tech = CustomFeed(name: "Tech", communities: ["swift"])
        a.customFeeds = [games]
        a.startCustomFeedSync(using: cloud)
        b.startCustomFeedSync(using: cloud)
        a.customFeeds[0].name = "Gaming"
        b.customFeeds.append(tech)
        b.mergeCustomFeedsFromCloud()
        a.mergeCustomFeedsFromCloud()
        XCTAssertEqual(a.customFeeds, b.customFeeds)
        XCTAssertEqual(a.customFeeds.map(\.name), ["Gaming", "Tech"])
    }

    func testLegacyFeedMigrationHonorsCloudRevisionAndMalformedDataIsIgnored() throws {
        let defaults = UserDefaults(suiteName: "FeedSync.Legacy.\(UUID())")!
        let legacy = CustomFeed(name: "Games", communities: ["games"])
        defaults.set(try JSONEncoder().encode([legacy]), forKey: "feeds.custom")
        let cloud = MemoryFeedCloud()
        var remote = legacy
        remote.name = "Gaming"
        let record = CustomFeedSyncRecord(id: remote.id, feed: remote, modifiedAt: 100)
        cloud.set(try JSONEncoder().encode(record), forKey: CustomFeedSyncRecord.key(for: remote.id))
        cloud.set(Data("broken".utf8), forKey: "customFeed.v1.invalid")
        let store = SettingsStore(defaults: defaults)
        store.startCustomFeedSync(using: cloud)
        XCTAssertEqual(store.customFeeds, [remote])
        XCTAssertEqual(SettingsStore(defaults: defaults).customFeeds, [remote])
    }

    func testCustomFeedSyncConflictOrderIsDeterministic() {
        let feed = CustomFeed(name: "Games", communities: ["games"])
        let edit = CustomFeedSyncRecord(id: feed.id, feed: feed, modifiedAt: 100, revision: "a")
        let deletion = CustomFeedSyncRecord(id: feed.id, feed: nil, modifiedAt: 100, revision: "b")
        XCTAssertTrue(deletion.isNewer(than: edit))
        XCTAssertFalse(edit.isNewer(than: deletion))
    }

    func testAppleAccountChangeDoesNotUploadPreviousAccountsFeeds() {
        let defaults = UserDefaults(suiteName: "FeedSync.Account.\(UUID())")!
        let store = SettingsStore(defaults: defaults)
        let cloud = MemoryFeedCloud()
        store.startCustomFeedSync(using: cloud)
        store.customFeeds = [CustomFeed(name: "Games", communities: ["games"])]
        cloud.values = [:]
        store.mergeCustomFeedsFromCloud(replacingAccount: true)
        XCTAssertTrue(store.customFeeds.isEmpty)
        XCTAssertTrue(cloud.values.isEmpty)
        XCTAssertNotNil(defaults.data(forKey: "feeds.previousAppleAccount.backup"))
    }

    func testAnonymousCombinedFeedFallsBackToOldWebsiteWithPagination() async throws {
        GamesRouteProtocol.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [GamesRouteProtocol.self]
        let client = URLSessionRedditClient(credentialVault: InMemoryCredentialVault(), sessionConfiguration: configuration)
        let page = try await client.listing(
            ListingRequest(feed: FeedDescriptor(destination: .combined(["Swift", "macos"]), sort: .top, topTime: .week),
                           limit: 35, after: "t3_previous", responseCachePolicy: .reloadIgnoringCache),
            account: nil
        )
        XCTAssertEqual(page.items.map { $0.community.name }, ["swift"])
        XCTAssertEqual(page.after, "t3_next")
        let requests = GamesRouteProtocol.requests.filter { $0.url?.path == "/r/swift+macos/top.json" }
        XCTAssertEqual(requests.map { $0.url?.host }, ["www.reddit.com", "old.reddit.com"])
        for request in requests {
            XCTAssertEqual(request.url?.scheme, "https")
            XCTAssertEqual(request.url?.path, "/r/swift+macos/top.json")
            let query = URLComponents(url: try XCTUnwrap(request.url), resolvingAgainstBaseURL: false)?.queryItems ?? []
            XCTAssertTrue(query.contains(URLQueryItem(name: "after", value: "t3_previous")))
            XCTAssertTrue(query.contains(URLQueryItem(name: "t", value: "week")))
            XCTAssertFalse(request.value(forHTTPHeaderField: "Cookie")?.contains("reddit_session") ?? false)
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        }
    }

    func testWebsiteFeedURLsDoNotRetryErrors() async throws {
        for (destination, expectedError) in [(FeedDestination.url(URL(string: "https://www.reddit.com/r/denied/hot.json")!), RedditClientError.accessDenied), (.url(URL(string: "https://www.reddit.com/r/missing")!), .notFound)] {
            GamesRouteProtocol.reset()
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [GamesRouteProtocol.self]
            let account = AccountID()
            let vault = InMemoryCredentialVault(values: [account: RedditCredential(cookieValue: "synthetic-test-session")])
            let client = URLSessionRedditClient(credentialVault: vault, sessionConfiguration: configuration)
            do {
                _ = try await client.listing(ListingRequest(feed: FeedDescriptor(destination: destination)), account: account)
                XCTFail("Expected request failure")
            } catch { XCTAssertEqual(error as? RedditClientError, expectedError) }
            XCTAssertEqual(GamesRouteProtocol.requests.count, 1)
        }
    }

    func testFeedRejectsUntrustedOrInsecureHostsBeforeSendingCredentials() async throws {
        for base in ["http://www.reddit.com", "https://example.com", "https://www.reddit.com:8443"] {
            GamesRouteProtocol.reset()
            let configuration = URLSessionConfiguration.ephemeral
            configuration.protocolClasses = [GamesRouteProtocol.self]
            let account = AccountID()
            let vault = InMemoryCredentialVault(values: [account: RedditCredential(cookieValue: "synthetic-test-session")])
            let client = URLSessionRedditClient(baseURL: URL(string: base)!, credentialVault: vault, sessionConfiguration: configuration)
            do {
                _ = try await client.listing(ListingRequest(feed: FeedDescriptor(destination: .url(URL(string: "https://www.reddit.com/r/swift/hot.json")!))), account: account)
                XCTFail("Expected invalid URL")
            } catch { XCTAssertEqual(error as? RedditClientError, .invalidURL) }
            XCTAssertTrue(GamesRouteProtocol.requests.isEmpty)
        }
    }

    func testSwitchingFeedsClearsPanesAndIgnoresAnOlderResponse() async throws {
        let homeData = Data(#"{"data":{"children":[{"kind":"t3","data":{"id":"old","name":"t3_old","title":"Old feed","subreddit":"oldcommunity","permalink":"/r/oldcommunity/comments/old/title/","author":"reader"}}],"after":null}}"#.utf8)
        let customData = Data(#"{"data":{"children":[{"kind":"t3","data":{"id":"new","name":"t3_new","title":"New feed","subreddit":"swift","permalink":"/r/swift/comments/new/title/","author":"reader"}}],"after":null}}"#.utf8)
        let destination = FeedDestination.combined(["swift", "macos"])
        let client = FixtureRedditClient(
            listingsByDestination: [.home: homeData, destination: customData],
            delaysByDestination: [.home: .milliseconds(180), destination: .milliseconds(20)]
        )
        let store = OctonautFeatureStore(reddit: client)
        let oldLoad = Task { await store.refreshPosts(for: .home) }
        while await client.listingRequests() == 0 { await Task.yield() }
        store.detailPost = .sample
        store.clearVisibleFeed()
        XCTAssertTrue(store.posts.isEmpty)
        XCTAssertTrue(store.comments.isEmpty)
        XCTAssertNil(store.detailPost)
        XCTAssertEqual(store.feedState, .loading)
        let custom = CustomFeed(name: "Technology", communities: ["swift", "macos"])
        await store.refreshPosts(for: custom.descriptor)
        XCTAssertEqual(store.posts.map(\.community), ["swift"])
        await oldLoad.value
        XCTAssertEqual(store.posts.map(\.community), ["swift"])
        XCTAssertEqual(store.feedState, .loaded)
    }

    func testClearingDetailIgnoresAnOutstandingPostLoad() async throws {
        let client = FixtureRedditClient(postDelay: .milliseconds(80))
        let store = OctonautFeatureStore(reddit: client)
        let load = Task { await store.loadPostDetail(for: .sample) }
        while store.detailState != .loading { await Task.yield() }
        store.clearVisibleFeed()
        let succeeded = await load.value
        XCTAssertFalse(succeeded)
        XCTAssertNil(store.detailPost)
        XCTAssertTrue(store.comments.isEmpty)
        XCTAssertEqual(store.detailState, .idle)
    }

    func testReopeningPostUsesCachedCommentsUntilRefresh() async throws {
        let thread = Data(#"[{"data":{"children":[{"kind":"t3","data":{"id":"sample","name":"t3_sample","title":"Cached post","subreddit":"swift","permalink":"/r/swift/comments/sample/title/","author":"reader"}}]}},{"data":{"children":[{"kind":"t1","data":{"id":"reply","name":"t1_reply","parent_id":"t3_sample","body":"Cached comment","author":"reply_author","created_utc":1700000000}}]}}]"#.utf8)
        let client = FixtureRedditClient(postData: thread)
        let store = OctonautFeatureStore(reddit: client)

        let firstLoad = await store.loadPostDetail(for: .sample)
        XCTAssertTrue(firstLoad)
        XCTAssertEqual(store.comments.count, 1)
        store.clearPostDetail()
        let secondLoad = await store.loadPostDetail(for: .sample)
        XCTAssertTrue(secondLoad)
        XCTAssertEqual(store.comments.count, 1)
        let requestsAfterReopen = await client.postRequests()
        XCTAssertEqual(requestsAfterReopen, 1)

        let refreshed = await store.loadPostDetail(for: .sample, forceRefresh: true)
        XCTAssertTrue(refreshed)
        let requestsAfterRefresh = await client.postRequests()
        XCTAssertEqual(requestsAfterRefresh, 2)
    }

    func testCustomFeedLoadsCombinedCommunitiesWithoutAnAccount() async throws {
        let client = FixtureRedditClient(listingData: Data(#"{"data":{"children":[],"after":null}}"#.utf8))
        let store = OctonautFeatureStore(reddit: client)
        let feed = CustomFeed(name: "Technology", communities: ["swift", "macos"])
        await store.refreshPosts(for: feed.descriptor)
        let captured = await client.lastListingRequest
        let request = try XCTUnwrap(captured)
        XCTAssertEqual(request.feed.destination, .combined(["swift", "macos"]))
        XCTAssertEqual(request.accountScope, .anonymous)
        XCTAssertEqual(request.feed.sort, .hot)
    }

    func testCustomFeedsPersistMembershipAndIdentity() throws {
        let suite = "OctonautTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SettingsStore(defaults: defaults)
        XCTAssertTrue(settings.customFeeds.isEmpty)
        let feed = CustomFeed(name: "Technology", communities: ["swift", "macos"])
        settings.customFeeds = [feed]
        let reloaded = SettingsStore(defaults: defaults)
        XCTAssertEqual(reloaded.customFeeds, [feed])
        XCTAssertEqual(feed.descriptor.kind, .custom)
        XCTAssertEqual(feed.descriptor.communities, ["swift", "macos"])
        XCTAssertEqual(feed.descriptor.customFeedID, feed.id)
        var edited = feed
        edited.communities = ["ios"]
        XCTAssertNotEqual(edited.descriptor, feed.descriptor)
        reloaded.customFeeds = []
        XCTAssertTrue(SettingsStore(defaults: defaults).customFeeds.isEmpty)
    }

    func testCustomCommunityNamesRejectRoutesAndNormalizePrefixes() {
        XCTAssertEqual(CustomFeed.communityName(" /r/Swift "), "swift")
        XCTAssertEqual(CustomFeed.communityName("r/iOS"), "ios")
        for invalid in ["", "../swift", "swift+ios", "swift?x=1", "https://example.com", "all", "popular"] {
            XCTAssertNil(CustomFeed.communityName(invalid), invalid)
        }
    }

    func testDefaultsMatchTheReleaseOneBaseline() {
        let defaults = UserDefaults(suiteName: "OctonautTests.\(UUID())")!
        let settings = SettingsStore(defaults: defaults)
        XCTAssertEqual(settings.feedLayout, .full)
        XCTAssertEqual(settings.defaultPostSort.rawValue, "default")
        XCTAssertEqual(settings.defaultTopTime, .day)
        XCTAssertTrue(settings.openRedditLinksInOctonaut)
        XCTAssertTrue(settings.collectLocalUsageStatistics)
        XCTAssertEqual(settings.summaryProvider, .onDevice)
        XCTAssertEqual(settings.summaryEndpoint, "https://openrouter.ai/api/v1")
        XCTAssertEqual(settings.summaryModel, "openai/gpt-5.6-luna")
        XCTAssertFalse(settings.keyExcerptsFallback)
        XCTAssertFalse(settings.showBottomNavigationOnLargeScreens)
    }

    func testLargeScreenNavigationPlacementRoundTripsThroughDefaults() {
        let suite = "OctonautTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SettingsStore(defaults: defaults)

        settings.showBottomNavigationOnLargeScreens = true

        XCTAssertTrue(SettingsStore(defaults: defaults).showBottomNavigationOnLargeScreens)
    }

    func testDuoLayoutEligibilityAndColumnBounds() {
        XCTAssertTrue(DuoLayout.usesPortraitHeader(isPhone: true, size: CGSize(width: 669, height: 951)))
        XCTAssertFalse(DuoLayout.usesPortraitHeader(isPhone: true, size: CGSize(width: 951, height: 669)))
        XCTAssertFalse(DuoLayout.usesPortraitHeader(isPhone: false, size: CGSize(width: 768, height: 1024)))
        XCTAssertFalse(DuoLayout.usesPortraitHeader(isPhone: true, size: CGSize(width: 440, height: 956)))
        XCTAssertTrue(DuoLayout.isEligible(isPhone: true, isRegular: true, rootWidth: 669, rootHeight: 669))
        XCTAssertFalse(DuoLayout.isEligible(isPhone: false, isRegular: true, rootWidth: 1000, rootHeight: 669))
        XCTAssertFalse(DuoLayout.isEligible(isPhone: true, isRegular: false, rootWidth: 669, rootHeight: 669))
        XCTAssertFalse(DuoLayout.isEligible(isPhone: true, isRegular: true, rootWidth: 619, rootHeight: 669))
        XCTAssertFalse(DuoLayout.isEligible(isPhone: true, isRegular: true, rootWidth: 956, rootHeight: 440))
        XCTAssertEqual(DuoLayout.feedWidth(availableWidth: 669, fraction: .infinity), 280, accuracy: 0.001)
        XCTAssertGreaterThanOrEqual(669 - DuoLayout.dividerWidth - DuoLayout.feedWidth(availableWidth: 669, fraction: 1), 320)
        XCTAssertEqual(SettingsStore.safeDuoFeedFraction(.nan), SettingsStore.defaultDuoFeedFraction)
        XCTAssertEqual(DuoLayout.mode(for: []), .browsing)
        XCTAssertEqual(DuoLayout.mode(for: [.post(.screenshotCoast)]), .reading)
        XCTAssertEqual(DuoLayout.mode(for: [.postURL(URL(string: "https://www.reddit.com/comments/example")!)]), .reading)
        XCTAssertEqual(DuoLayout.mode(for: [.gallery(.home)]), .otherDetail)
        XCTAssertEqual(DuoLayout.mode(for: [.web(URL(string: "https://www.reddit.com")!)]), .otherDetail)
        XCTAssertEqual(DuoLayout.feedWidth(availableWidth: 669,
                                           fraction: DuoLayout.savedFraction(availableWidth: 669, desiredFeedWidth: 1000)),
                       348, accuracy: 0.001)
    }

    func testDuoRoutesKeepFeedOriginAcrossFoldAndUnfold() {
        let state = PostsSplitState()
        let post = PostCardModel.screenshotCoast
        let router = OctonautFeatureRouter(path: [.feed(.home), .post(post)])

        state.consumeSelectionRoutes(in: router)
        XCTAssertEqual(router.path, [.post(post)])
        XCTAssertEqual(state.selectedFeed, .home)

        state.restoreCompactFeedOrigin(in: router)
        XCTAssertEqual(router.path, [.feed(.home), .post(post)])
        state.consumeSelectionRoutes(in: router)
        XCTAssertEqual(router.path, [.post(post)])

        let community = FeedDescriptorModel(kind: .community, name: "swift")
        state.selectFeed(community)
        state.restoreCompactFeedOrigin(in: router)
        XCTAssertEqual(router.path, [.feed(community), .post(post)])
        state.consumeSelectionRoutes(in: router)
        XCTAssertEqual(router.path, [.post(post)])
        XCTAssertEqual(state.selectedFeed, community)

        router.path = [.feed(community), .gallery(community)]
        state.consumeSelectionRoutes(in: router)
        XCTAssertEqual(router.path, [.gallery(community)])
        XCTAssertEqual(DuoLayout.mode(for: router.path), .otherDetail)
    }

    func testDuoResizePreviewMatchesSavedWidthAndSwipeDirection() {
        for width: CGFloat in [669, 951, 1100] {
            for proposed: CGFloat in [100, 320, 590, 900] {
                let preview = DuoLayout.feedWidth(availableWidth: width,
                    fraction: Double(proposed / (width - DuoLayout.dividerWidth)))
                let saved = DuoLayout.savedFraction(availableWidth: width, desiredFeedWidth: proposed)
                XCTAssertEqual(DuoLayout.feedWidth(availableWidth: width, fraction: saved), preview, accuracy: 0.001)
            }
        }
        XCTAssertEqual(DuoLayout.feedWidth(availableWidth: 951, fraction: 590 / 950), 570, accuracy: 0.001)
        XCTAssertEqual(DuoLayout.communityWidth(availableWidth: 669, storedWidth: 360), 360)
        XCTAssertEqual(DuoLayout.communityWidth(availableWidth: 620, storedWidth: 360), 339)
        XCTAssertTrue(DuoLayout.shouldClosePost(translation: CGSize(width: 100, height: 20), startX: 50, feedWidth: 320))
        XCTAssertTrue(DuoLayout.shouldClosePost(translation: CGSize(width: 100, height: 20), startX: 500, feedWidth: 320))
        XCTAssertFalse(DuoLayout.shouldClosePost(translation: CGSize(width: 100, height: 100), startX: 50, feedWidth: 320))
        XCTAssertFalse(DuoLayout.shouldClosePost(translation: CGSize(width: -100, height: 0), startX: 50, feedWidth: 320))
        XCTAssertFalse(DuoLayout.shouldClosePost(translation: CGSize(width: 100, height: 0), startX: 310, feedWidth: 320))
    }

    func testDuoPreferencesPersistAndReset() {
        let suite = "DuoLayout.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = SettingsStore(defaults: defaults)
        XCTAssertTrue(settings.feedOnLeftWhenViewingPosts)
        XCTAssertEqual(settings.duoCommunityWidth, SettingsStore.defaultDuoCommunityWidth)
        settings.feedOnLeftWhenViewingPosts = false
        settings.duoFeedFraction = 0.55
        settings.duoCommunityWidth = 300
        XCTAssertEqual(SettingsStore.safeDuoCommunityWidth(.infinity), 240)

        settings.duoFeedFraction = .infinity
        XCTAssertEqual(settings.duoFeedFraction, SettingsStore.defaultDuoFeedFraction)
        XCTAssertEqual(defaults.double(forKey: "appearance.duoFeedFraction"), SettingsStore.defaultDuoFeedFraction)
        settings.duoFeedFraction = 0.55

        let restored = SettingsStore(defaults: defaults)
        XCTAssertFalse(restored.feedOnLeftWhenViewingPosts)
        XCTAssertEqual(restored.duoFeedFraction, 0.55, accuracy: 0.001)
        XCTAssertEqual(restored.duoCommunityWidth, 300)
        restored.resetToDefaults()
        XCTAssertTrue(SettingsStore(defaults: defaults).feedOnLeftWhenViewingPosts)
        XCTAssertEqual(SettingsStore(defaults: defaults).duoFeedFraction, SettingsStore.defaultDuoFeedFraction)
        XCTAssertEqual(SettingsStore(defaults: defaults).duoCommunityWidth, SettingsStore.defaultDuoCommunityWidth)
        defaults.set(Double.infinity, forKey: "appearance.duoCommunityWidth")
        XCTAssertEqual(SettingsStore(defaults: defaults).duoCommunityWidth, SettingsStore.defaultDuoCommunityWidth)
        defaults.set(900.0, forKey: "appearance.duoCommunityWidth")
        XCTAssertEqual(SettingsStore(defaults: defaults).duoCommunityWidth, 360)
    }

    func testHideReadPostsPersistsWithoutInvalidatingFeedCache() {
        let suite = "OctonautTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let settings = SettingsStore(defaults: defaults)
        let before = settings.filterRevision
        settings.hideSeenPosts.toggle()
        XCTAssertTrue(SettingsStore(defaults: UserDefaults(suiteName: suite)!).hideSeenPosts)
        XCTAssertEqual(settings.filterRevision, before)
    }

    func testThemeRoundTripsThroughDefaults() {
        let suite = "OctonautTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let settings = SettingsStore(defaults: defaults)
        settings.theme = .deepOcean
        let reloaded = SettingsStore(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(reloaded.theme, .deepOcean)
    }

    func testShowUsernameInAccountTabRoundTripsThroughDefaults() {
        let suite = "OctonautTests.\(UUID())"
        let settings = SettingsStore(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertTrue(settings.showUsernameInAccountTab)
        settings.showUsernameInAccountTab = false

        let reloaded = SettingsStore(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertFalse(reloaded.showUsernameInAccountTab)
    }

    private func post(id: String = "t3_blur", isNSFW: Bool, isSpoiler: Bool) -> PostCardModel {
        PostCardModel(
            id: id, community: "pics", author: "someone", title: "Title", body: "",
            score: 1, comments: 0, age: "1h", vote: 0, isSaved: false, isSeen: false,
            isNSFW: isNSFW, isSpoiler: isSpoiler, isSticky: false, isVideo: false,
            hasMedia: true, mediaTitle: "",
            shareURL: URL(string: "https://www.reddit.com/r/pics/comments/blur")!
        )
    }

    func testBlurPreferencesGateSensitivityPerKind() {
        let nsfw = post(isNSFW: true, isSpoiler: false)
        let spoiler = post(isNSFW: false, isSpoiler: true)
        let both = post(isNSFW: true, isSpoiler: true)
        let neither = post(isNSFW: false, isSpoiler: false)

        for post in [nsfw, spoiler, both] {
            XCTAssertTrue(post.isSensitive(blurringNSFW: true, blurringSpoilers: true))
            XCTAssertFalse(post.isSensitive(blurringNSFW: false, blurringSpoilers: false))
        }
        XCTAssertFalse(neither.isSensitive(blurringNSFW: true, blurringSpoilers: true))

        // Each toggle only suppresses its own kind.
        XCTAssertFalse(nsfw.isSensitive(blurringNSFW: false, blurringSpoilers: true))
        XCTAssertTrue(spoiler.isSensitive(blurringNSFW: false, blurringSpoilers: true))
        XCTAssertTrue(nsfw.isSensitive(blurringNSFW: true, blurringSpoilers: false))
        XCTAssertFalse(spoiler.isSensitive(blurringNSFW: true, blurringSpoilers: false))

        // A post that is both stays blurred until both toggles are off.
        XCTAssertTrue(both.isSensitive(blurringNSFW: true, blurringSpoilers: false))
        XCTAssertTrue(both.isSensitive(blurringNSFW: false, blurringSpoilers: true))
    }

    func testAutomaticCommentSummaryRoundTripsThroughDefaults() {
        let suite = "OctonautTests.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        let settings = SettingsStore(defaults: defaults)
        XCTAssertFalse(settings.automaticCommentSummaries)
        settings.automaticCommentSummaries = true

        let reloaded = SettingsStore(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertTrue(reloaded.automaticCommentSummaries)
    }

    func testAvailableModelEnablesSummaryCardsWhenUserHasNotChosen() {
        let defaults = UserDefaults(suiteName: "OctonautTests.\(UUID())")!
        let settings = SettingsStore(defaults: defaults)

        settings.applySummaryVisibilityDefaults(modelAvailable: true)

        XCTAssertTrue(settings.showPostSummaries)
        XCTAssertTrue(settings.showCommentSummaries)
    }

    func testAvailabilityDefaultPreservesExplicitSummaryChoices() {
        let defaults = UserDefaults(suiteName: "OctonautTests.\(UUID())")!
        let settings = SettingsStore(defaults: defaults)
        settings.showPostSummaries = false
        settings.showCommentSummaries = false

        settings.applySummaryVisibilityDefaults(modelAvailable: true)

        XCTAssertFalse(settings.showPostSummaries)
        XCTAssertFalse(settings.showCommentSummaries)
    }

    func testSummaryProviderSettingsRoundTripThroughDefaults() {
        let suite = "OctonautTests.\(UUID())"
        let settings = SettingsStore(defaults: UserDefaults(suiteName: suite)!)
        settings.summaryProvider = .openAICompatible
        settings.summaryEndpoint = "https://example.test/v1"
        settings.summaryModel = "summary-model"

        let reloaded = SettingsStore(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertEqual(reloaded.summaryProvider, .openAICompatible)
        XCTAssertEqual(reloaded.summaryEndpoint, "https://example.test/v1")
        XCTAssertEqual(reloaded.summaryModel, "summary-model")
    }

    func testOpenAICompatibleEndpointAddsChatCompletionsPath() {
        let configuration = OpenAICompatibleSummaryConfiguration(
            endpoint: "https://openrouter.ai/api/v1/",
            model: "openai/gpt-5.6-luna"
        )

        XCTAssertEqual(
            configuration.chatCompletionsURL?.absoluteString,
            "https://openrouter.ai/api/v1/chat/completions"
        )
        XCTAssertTrue(configuration.isValid)
    }

    func testOpenRouterRequestsIdentifyOctonaut() throws {
        let configuration = OpenAICompatibleSummaryConfiguration(
            endpoint: "https://openrouter.ai/api/v1",
            model: "openai/gpt-5.6-luna"
        )
        var request = URLRequest(url: try XCTUnwrap(configuration.chatCompletionsURL))

        configuration.addOpenRouterAttributionHeaders(to: &request)

        XCTAssertEqual(
            request.value(forHTTPHeaderField: "HTTP-Referer"),
            "https://github.com/ledwardchow/octonaut"
        )
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-OpenRouter-Title"), "Octonaut")
    }

    func testOtherProvidersDoNotReceiveOpenRouterIdentification() throws {
        let configuration = OpenAICompatibleSummaryConfiguration(
            endpoint: "https://example.test/v1",
            model: "summary-model"
        )
        var request = URLRequest(url: try XCTUnwrap(configuration.chatCompletionsURL))

        configuration.addOpenRouterAttributionHeaders(to: &request)

        XCTAssertNil(request.value(forHTTPHeaderField: "HTTP-Referer"))
        XCTAssertNil(request.value(forHTTPHeaderField: "X-OpenRouter-Title"))
    }

    func testRemoveAllDataClearsDefaultsAndSyncedFeeds() {
        let defaults = UserDefaults(suiteName: "Reset.\(UUID())")!
        defaults.set("leftover", forKey: "unknown.future.setting")
        let store = SettingsStore(defaults: defaults)
        let cloud = MemoryFeedCloud()
        store.startCustomFeedSync(using: cloud)
        store.feedLayout = .compact
        store.customFeeds = [CustomFeed(name: "Games", communities: ["games"])]
        XCTAssertFalse(cloud.values.isEmpty)

        store.removeAllData()

        XCTAssertEqual(store.feedLayout, .full)
        XCTAssertTrue(store.customFeeds.isEmpty)
        XCTAssertTrue(cloud.values.isEmpty)
        XCTAssertNil(defaults.object(forKey: "unknown.future.setting"))
    }

    // MARK: - Profile sections

    func testFailedUnsaveRestoresOnlyItsPostAfterAnotherUnsaveSucceeds() throws {
        let first = post(id: "first", isNSFW: false, isSpoiler: false)
        let second = post(id: "second", isNSFW: false, isSpoiler: false)
        let third = post(id: "third", isNSFW: false, isSpoiler: false)
        var posts = [first, second, third]

        let failed = try XCTUnwrap(UserSectionPostRemoval(postID: first.id, posts: &posts))
        _ = try XCTUnwrap(UserSectionPostRemoval(postID: second.id, posts: &posts))
        failed.restore(in: &posts)

        XCTAssertEqual(posts.map(\.id), ["first", "third"])
        failed.restore(in: &posts)
        XCTAssertEqual(posts.map(\.id), ["first", "third"])
    }

    func testProfileActionsUseOnlyTheSelectedWebsiteSession() async throws {
        UserSectionRouteProtocol.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [UserSectionRouteProtocol.self]
        let selected = AccountID()
        let other = AccountID()
        let vault = InMemoryCredentialVault(values: [
            selected: RedditCredential(cookieValue: "synthetic-selected", modhash: "synthetic-modhash"),
            other: RedditCredential(cookieValue: "synthetic-other")
        ])
        let client = URLSessionRedditClient(credentialVault: vault, sessionConfiguration: configuration)
        for action in [RedditAction.follow(username: "reader", following: true), .block(username: "reader", blocked: true)] {
            _ = try await client.perform(action, account: selected)
        }
        XCTAssertEqual(UserSectionRouteProtocol.requests.count, 2)
        for request in UserSectionRouteProtocol.requests {
            XCTAssertEqual(request.url?.scheme, "https")
            XCTAssertEqual(request.url?.host, "www.reddit.com")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), "reddit_session=synthetic-selected")
            XCTAssertEqual(request.value(forHTTPHeaderField: "X-Modhash"), "synthetic-modhash")
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        }
        do {
            _ = try await client.perform(.follow(username: "reader", following: true), account: AccountID())
            XCTFail("Missing website session should require login")
        } catch {
            XCTAssertEqual(error as? RedditClientError, .authenticationRequired)
        }
        XCTAssertEqual(UserSectionRouteProtocol.requests.count, 2)
    }

    func testUnblockUsesTheSignedInUsersIDAndWebsiteSession() async throws {
        UserSectionRouteProtocol.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [UserSectionRouteProtocol.self]
        let account = AccountID()
        let vault = InMemoryCredentialVault(values: [
            account: RedditCredential(cookieValue: "synthetic-selected", modhash: "synthetic-modhash")
        ])
        let client = URLSessionRedditClient(credentialVault: vault, sessionConfiguration: configuration)
        _ = try await client.perform(.block(username: "reader", blocked: false), account: account)
        let requests = UserSectionRouteProtocol.requests
        XCTAssertEqual(requests.count, 2)
        XCTAssertEqual(requests.first?.url?.path, "/user/me/about.json")
        let mutation = try XCTUnwrap(requests.last)
        XCTAssertEqual(mutation.url?.path, "/api/unfriend")
        XCTAssertEqual(mutation.httpMethod, "POST")
        let body = try XCTUnwrap(mutation.httpBody ?? mutation.httpBodyStream.flatMap { stream in
            stream.open()
            defer { stream.close() }
            var bytes = [UInt8](repeating: 0, count: 4096)
            let count = stream.read(&bytes, maxLength: bytes.count)
            return count > 0 ? Data(bytes.prefix(count)) : nil
        })
        var components = URLComponents()
        components.percentEncodedQuery = String(decoding: body, as: UTF8.self)
        let fields = Dictionary(uniqueKeysWithValues: (components.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        XCTAssertEqual(fields["name"], "reader")
        XCTAssertEqual(fields["type"], "enemy")
        XCTAssertEqual(fields["container"], "t2_abc123")
        for request in requests {
            XCTAssertEqual(request.url?.scheme, "https")
            XCTAssertEqual(request.url?.host, "www.reddit.com")
            XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), "reddit_session=synthetic-selected")
            XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        }
        XCTAssertEqual(mutation.value(forHTTPHeaderField: "X-Modhash"), "synthetic-modhash")
    }

    func testUnblockDoesNotSendAMutationWithoutTheSignedInUsersID() async throws {
        UserSectionRouteProtocol.reset()
        UserSectionRouteProtocol.identityData = Data(#"{"data":{"name":"selected"}}"#.utf8)
        defer { UserSectionRouteProtocol.reset() }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [UserSectionRouteProtocol.self]
        let account = AccountID()
        let vault = InMemoryCredentialVault(values: [account: RedditCredential(cookieValue: "synthetic-selected")])
        let client = URLSessionRedditClient(credentialVault: vault, sessionConfiguration: configuration)
        do {
            _ = try await client.perform(.block(username: "reader", blocked: false), account: account)
            XCTFail("Unblock must require a valid signed-in user ID")
        } catch {
            XCTAssertEqual(error as? RedditClientError, .authenticationRequired)
        }
        XCTAssertEqual(UserSectionRouteProtocol.requests.count, 1)
        XCTAssertEqual(UserSectionRouteProtocol.requests.first?.httpMethod, "GET")
    }

    func testBlockedUsersListingUsesTheSelectedWebsiteSessionAndPaging() async throws {
        UserSectionRouteProtocol.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [UserSectionRouteProtocol.self]
        let account = AccountID()
        let client = URLSessionRedditClient(
            credentialVault: InMemoryCredentialVault(values: [account: RedditCredential(cookieValue: "synthetic-selected")]),
            sessionConfiguration: configuration
        )
        let page = try await client.blockedUsers(after: "t2_previous", account: account)
        XCTAssertEqual(page.items.map(\.username), ["blocked_reader"])
        let request = try XCTUnwrap(UserSectionRouteProtocol.requests.first)
        XCTAssertEqual(request.url?.scheme, "https")
        XCTAssertEqual(request.url?.host, "www.reddit.com")
        XCTAssertEqual(request.url?.path, "/prefs/blocked.json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Cookie"), "reddit_session=synthetic-selected")
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        let query = URLComponents(url: try XCTUnwrap(request.url), resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertTrue(query.contains(URLQueryItem(name: "after", value: "t2_previous")))
        XCTAssertTrue(query.contains(URLQueryItem(name: "limit", value: "100")))
        do {
            _ = try await client.blockedUsers(after: nil, account: AccountID())
            XCTFail("Missing session must require login")
        } catch {
            XCTAssertEqual(error as? RedditClientError, .authenticationRequired)
        }
        XCTAssertEqual(UserSectionRouteProtocol.requests.count, 1)
    }

    func testBlockedUsersCodecHandlesWebsiteUserListsAndWrappedUsers() throws {
        let data = Data(#"{"kind":"UserList","data":{"children":[{"name":"reader","id":"t2_1"},{"kind":"t2","data":{"name":"other","id":"2"}},{"name":"READER","id":"t2_1"}],"after":"t2_next"}}"#.utf8)
        let page = try RedditJSONCodec.decodeBlockedUsers(data)
        XCTAssertEqual(page.items.map(\.username), ["reader", "other"])
        XCTAssertEqual(page.after, "t2_next")
        XCTAssertThrowsError(try RedditJSONCodec.decodeBlockedUsers(Data(#"{"data":{}}"#.utf8)))
        XCTAssertThrowsError(try RedditJSONCodec.decodeBlockedUsers(Data(#"{"data":{"children":[{"name":"../unsafe"}]}}"#.utf8)))
    }

    func testBlockedUsersSettingsLoadsAddsAndRemovesWithoutDuplicates() async {
        let client = FixtureRedditClient(blockedUsers: ["zebra", "reader", "READER"])
        let model = BlockedUsersSettingsModel(reddit: client)
        await model.load(accountID: AccountID(), context: "account")
        XCTAssertEqual(model.users.map(\.username), ["reader", "zebra"])
        let added = await model.setBlocked(true, username: " u/new_reader ")
        XCTAssertTrue(added)
        XCTAssertEqual(model.users.map(\.username), ["new_reader", "reader", "zebra"])
        let removed = await model.setBlocked(false, username: "READER")
        XCTAssertTrue(removed)
        XCTAssertEqual(model.users.map(\.username), ["new_reader", "zebra"])
        XCTAssertNil(BlockedUsersSettingsModel.normalizedUsername("invalid/name"))
        XCTAssertNil(BlockedUsersSettingsModel.normalizedUsername(""))
    }

    func testFailedBlockListChangeKeepsTheUserVisible() async {
        let client = FixtureRedditClient(blockedUsers: ["reader"], actionResult: ActionResult(succeeded: false, message: "Denied"))
        let model = BlockedUsersSettingsModel(reddit: client)
        await model.load(accountID: AccountID(), context: "account")
        let removed = await model.setBlocked(false, username: "reader")
        XCTAssertFalse(removed)
        XCTAssertEqual(model.users.map(\.username), ["reader"])
        XCTAssertEqual(model.errorMessage, "Denied")
        XCTAssertFalse(model.isUpdating)
    }

    func testChangingAccountDiscardsThePreviousBlockedUsersResponse() async {
        let client = FixtureRedditClient(blockedUsers: ["private_reader"], listingDelay: .milliseconds(100))
        let model = BlockedUsersSettingsModel(reddit: client)
        let pending = Task { await model.load(accountID: AccountID(), context: "old-account") }
        while !model.isLoading { await Task.yield() }
        await model.load(accountID: nil, context: "signed-out")
        await pending.value
        XCTAssertTrue(model.users.isEmpty)
        XCTAssertTrue(model.needsLogin)
        XCTAssertFalse(model.isLoading)
    }

    func testAnonymousUserOverviewUsesWebsiteSectionRoute() async throws {
        UserSectionRouteProtocol.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [UserSectionRouteProtocol.self]
        let account = AccountID()
        let vault = InMemoryCredentialVault(values: [account: RedditCredential(cookieValue: "synthetic-test-session")])
        let client = URLSessionRedditClient(credentialVault: vault, sessionConfiguration: configuration)

        let page = try await client.listing(
            ListingRequest(
                feed: FeedDescriptor(
                    destination: .user(username: "Example_Author", section: .overview),
                    sort: .new
                ),
                limit: 35,
                accountScope: .anonymous,
                responseCachePolicy: .reloadIgnoringCache
            ),
            account: nil
        )

        XCTAssertEqual(page.items.map(\.id), ["saved"])
        let request = try XCTUnwrap(UserSectionRouteProtocol.requests.last)
        let url = try XCTUnwrap(request.url)
        XCTAssertEqual(url.path, "/user/Example_Author/overview.json")
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertTrue(query.contains(URLQueryItem(name: "sort", value: "new")))
        // A mixed listing is narrowed to posts, since `listing` only returns posts.
        XCTAssertTrue(query.contains(URLQueryItem(name: "type", value: "links")))
        XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
    }

    func testAnonymousUserOverviewNarrowsWebsiteRouteToComments() async throws {
        UserSectionRouteProtocol.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [UserSectionRouteProtocol.self]
        let account = AccountID()
        let vault = InMemoryCredentialVault(values: [account: RedditCredential(cookieValue: "synthetic-test-session")])
        let client = URLSessionRedditClient(credentialVault: vault, sessionConfiguration: configuration)

        let page = try await client.userComments("Example_Author", section: .overview, after: nil, account: nil)

        XCTAssertEqual(page.items.map(\.id), ["savedcomment"])
        let url = try XCTUnwrap(UserSectionRouteProtocol.requests.last?.url)
        XCTAssertEqual(url.path, "/user/Example_Author/overview.json")
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertTrue(query.contains(URLQueryItem(name: "type", value: "comments")))
    }

    func testProfileSubmittedListingDoesNotAskForALinksOnlyListing() async throws {
        UserSectionRouteProtocol.reset()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [UserSectionRouteProtocol.self]
        let client = URLSessionRedditClient(credentialVault: InMemoryCredentialVault(), sessionConfiguration: configuration)

        _ = try await client.listing(
            ListingRequest(
                feed: FeedDescriptor(
                    destination: .user(username: "Example_Author", section: .submitted),
                    sort: .new
                ),
                responseCachePolicy: .reloadIgnoringCache
            ),
            account: nil
        )

        let url = try XCTUnwrap(UserSectionRouteProtocol.requests.last?.url)
        XCTAssertEqual(url.path, "/user/Example_Author/submitted.json")
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertFalse(query.contains { $0.name == "type" })
    }

    func testFetchUserSectionAsksForTheSavedListingAndReturnsItsRows() async throws {
        let client = FixtureRedditClient(
            listingData: Data(#"{"data":{"children":[{"kind":"t3","data":{"id":"saved","name":"t3_saved","title":"A saved post","subreddit":"swift","permalink":"/r/swift/comments/saved/title/","author":"reader"}}],"after":"t3_next"}}"#.utf8)
        )
        let store = OctonautFeatureStore(reddit: client)

        let page = try await store.fetchUserSection(.saved, username: "Example_Author")

        XCTAssertEqual(page.posts.map(\.id), ["saved"])
        XCTAssertEqual(page.nextPage, "t3_next")
        let captured = await client.lastListingRequest
        let request = try XCTUnwrap(captured)
        XCTAssertEqual(request.feed.destination, .user(username: "Example_Author", section: .saved))
        XCTAssertEqual(request.feed.sort, .new)
    }

    // MARK: - Top time range

    func testTopSortCarriesATimeRangeAndOtherSortsDoNot() async throws {
        let client = FixtureRedditClient(listingData: Data(#"{"data":{"children":[],"after":null}}"#.utf8))
        let store = OctonautFeatureStore(reddit: client)

        await store.applySort(.top, topTime: .week, for: .home)
        var captured = await client.lastListingRequest
        var request = try XCTUnwrap(captured)
        XCTAssertEqual(request.feed.sort, .top)
        XCTAssertEqual(request.feed.topTime, .week)

        await store.applySort(.new, for: .home)
        captured = await client.lastListingRequest
        request = try XCTUnwrap(captured)
        XCTAssertEqual(request.feed.sort, .new)
        XCTAssertNil(request.feed.topTime)
    }

    func testChangingSortRereadsTheFeedAndReturningToOneReusesItsCache() async throws {
        let client = FixtureRedditClient(listingData: Data(#"{"data":{"children":[{"kind":"t3","data":{"id":"one","name":"t3_one","title":"A post","subreddit":"swift","permalink":"/r/swift/comments/one/title/","author":"reader"}}],"after":null}}"#.utf8))
        let store = OctonautFeatureStore(reddit: client)

        await store.refreshPosts(for: .home)
        var requests = await client.listingRequests()
        XCTAssertEqual(requests, 1)

        // A new sort is a different listing, so the cached rows must not answer it.
        await store.applySort(.top, topTime: .day, for: .home)
        requests = await client.listingRequests()
        XCTAssertEqual(requests, 2)

        // A different time range on the same sort is also a different listing.
        await store.applySort(.top, topTime: .year, for: .home)
        requests = await client.listingRequests()
        XCTAssertEqual(requests, 3)

        // Returning to a sort read moments ago is served from the cache.
        await store.applySort(.top, topTime: .day, for: .home)
        requests = await client.listingRequests()
        XCTAssertEqual(requests, 3)
        XCTAssertEqual(store.posts.map(\.id), ["one"])
    }

    func testStoreStartsOnTheDefaultSortAndTopTimeFromSettings() async throws {
        let defaults = UserDefaults(suiteName: "Sorting.\(UUID())")!
        let settings = SettingsStore(defaults: defaults)
        settings.defaultPostSort = .top
        settings.defaultTopTime = .year
        let client = FixtureRedditClient(listingData: Data(#"{"data":{"children":[],"after":null}}"#.utf8))
        let store = OctonautFeatureStore(reddit: client, settings: settings)

        XCTAssertEqual(store.selectedSort, .top)
        XCTAssertEqual(store.selectedTopTime, .year)
        await store.refreshPosts(for: .home)
        let captured = await client.lastListingRequest
        let request = try XCTUnwrap(captured)
        XCTAssertEqual(request.feed.sort, .top)
        XCTAssertEqual(request.feed.topTime, .year)
    }

    func testDefaultSortFallsBackToBestSoTheSortControlHasASelection() {
        let defaults = UserDefaults(suiteName: "Sorting.Default.\(UUID())")!
        let settings = SettingsStore(defaults: defaults)
        XCTAssertEqual(settings.defaultPostSort, .default)
        let store = OctonautFeatureStore(reddit: FixtureRedditClient(), settings: settings)
        XCTAssertEqual(store.selectedSort, .best)
    }

    func testCombinedFeedReadsHotWhereRedditHasNoBestListing() {
        let store = OctonautFeatureStore(reddit: FixtureRedditClient())
        store.selectedSort = .best
        let custom = CustomFeed(name: "Technology", communities: ["swift", "macos"]).descriptor
        XCTAssertEqual(store.effectiveSort(for: custom), .hot)
        XCTAssertEqual(store.effectiveSort(for: .home), .best)
    }

    func testPreviewLineSettingsClampWithoutRecursing() {
        let defaults = UserDefaults(suiteName: "PreviewLines.\(UUID())")!
        let store = SettingsStore(defaults: defaults)

        store.selfTextPreviewLines = 100
        store.linkDescriptionLines = -1

        XCTAssertEqual(store.selfTextPreviewLines, 20)
        XCTAssertEqual(store.linkDescriptionLines, 0)
        XCTAssertEqual(defaults.integer(forKey: "appearance.selfTextPreviewLines"), 20)
        XCTAssertEqual(defaults.integer(forKey: "appearance.linkDescriptionLines"), 0)
    }
}

/// Serves every profile-section route with one post and one comment. These
/// tests never contact Reddit.
private final class UserSectionRouteProtocol: URLProtocol, @unchecked Sendable {
    private static let storage = RequestStorage()
    private final class RequestStorage: @unchecked Sendable {
        let lock = NSLock()
        var values: [URLRequest] = []
        var identityData = Data(#"{"data":{"id":"abc123","name":"selected"}}"#.utf8)
    }
    static var identityData: Data {
        get {
            storage.lock.lock()
            defer { storage.lock.unlock() }
            return storage.identityData
        }
        set {
            storage.lock.lock()
            defer { storage.lock.unlock() }
            storage.identityData = newValue
        }
    }
    static var requests: [URLRequest] {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        return storage.values
    }
    static func reset() {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        storage.values = []
        storage.identityData = Data(#"{"data":{"id":"abc123","name":"selected"}}"#.utf8)
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.storage.lock.lock()
        Self.storage.values.append(request)
        Self.storage.lock.unlock()
        let url = request.url!
        let listingData = Data(#"""
        {"data":{"after":"t3_next","before":null,"children":[
          {"kind":"t3","data":{"id":"saved","name":"t3_saved","title":"A saved post","subreddit":"swift","permalink":"/r/swift/comments/saved/title/","author":"reader"}},
          {"kind":"t1","data":{"id":"savedcomment","name":"t1_savedcomment","parent_id":"t3_saved","body":"A saved comment","subreddit":"swift","author":"reader","link_title":"A saved post","link_permalink":"https://www.reddit.com/r/swift/comments/saved/title/"}}
        ]}}
        """#.utf8)
        let data: Data
        if url.path == "/user/me/about.json" {
            data = Self.identityData
        } else if url.path == "/prefs/blocked.json" {
            data = Data(#"{"kind":"UserList","data":{"children":[{"name":"blocked_reader","id":"t2_blocked"}],"after":null}}"#.utf8)
        } else {
            data = listingData
        }
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// Intercepts every request. These tests never contact Reddit.
private final class GamesRouteProtocol: URLProtocol, @unchecked Sendable {
    private static let storage = RequestStorage()
    private final class RequestStorage: @unchecked Sendable {
        let lock = NSLock()
        var values: [URLRequest] = []
    }
    static var requests: [URLRequest] {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        return storage.values
    }
    static func reset() {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        storage.values = []
    }
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.storage.lock.lock()
        Self.storage.values.append(request)
        Self.storage.lock.unlock()
        let url = request.url!
        let status = url.path.contains("denied") ? 403 : (url.host == "old.reddit.com" ? 200 : 404)
        let data = Data(#"{"data":{"children":[{"kind":"t3","data":{"id":"test","name":"t3_test","title":"Test post","subreddit":"swift","permalink":"/r/swift/comments/test/title/","author":"reader"}}],"after":"t3_next"}}"#.utf8)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor
private final class MemoryFeedCloud: CustomFeedCloudStore {
    var values: [String: Data] = [:]
    func set(_ data: Data, forKey key: String) { values[key] = data }
    func removeObject(forKey key: String) { values.removeValue(forKey: key) }
    func synchronize() -> Bool { true }
}

/// Intercepts every request, including the cookie seed. Never contacts Reddit.
private final class AnonymousBootstrapProtocol: URLProtocol, @unchecked Sendable {
    private final class Storage: @unchecked Sendable {
        let lock = NSLock()
        var requests: [URLRequest] = []
        var seedStatuses: [Int?] = []
        var delaySeed = false
    }
    private static let storage = Storage()

    static func reset(seedStatuses: [Int?], delaySeed: Bool = false) {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        storage.requests = []
        storage.seedStatuses = seedStatuses
        storage.delaySeed = delaySeed
    }

    private static var requests: [URLRequest] {
        storage.lock.lock()
        defer { storage.lock.unlock() }
        return storage.requests
    }
    static var seedRequests: [URLRequest] { requests.filter { $0.url?.path == "/" } }
    static var jsonRequests: [URLRequest] { requests.filter { $0.url?.path != "/" } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let isSeed = request.url?.path == "/"
        Self.storage.lock.lock()
        Self.storage.requests.append(request)
        let status: Int? = isSeed && !Self.storage.seedStatuses.isEmpty
            ? Self.storage.seedStatuses.removeFirst() : 200
        let delaySeed = Self.storage.delaySeed
        Self.storage.lock.unlock()
        if isSeed && delaySeed {
            // Keep the seed in flight while concurrent feed requests enter the actor.
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { self.respond(status: status, isSeed: true) }
        } else {
            respond(status: status, isSeed: isSeed)
        }
    }

    private func respond(status: Int?, isSeed: Bool) {
        guard let status else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotConnectToHost))
            return
        }
        let data = isSeed ? Data()
            : Data(#"{"data":{"children":[],"after":null,"before":null}}"#.utf8)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status,
                            httpVersion: nil,
                            headerFields: ["Set-Cookie": "loid=synthetic-anonymous; Domain=.reddit.com; Path=/; Secure"])!,
                            cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}
