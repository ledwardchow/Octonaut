import Foundation
import Observation

extension PostMedia {
    fileprivate var thumbnailURL: URL? {
        switch self {
        case .image(_, let thumbnail, _, _): return thumbnail
        case .video(_, _, let thumbnail, _, _, _): return thumbnail
        case .gallery(let items): return items.first?.thumbnailURL
        case .link(_, let metadata): return metadata?.imageURL
        case .none, .poll, .unsupported: return nil
        }
    }

    fileprivate var galleryURLs: [URL] {
        if case .gallery(let items) = self { return items.map(\.url) }
        if let primaryURL { return [primaryURL] }
        return []
    }

    fileprivate var audioURL: URL? {
        if case .video(_, let audio, _, _, _, _) = self { return audio }
        return nil
    }

    fileprivate var aspectRatio: CGFloat? {
        let dimensions: (Int?, Int?)
        switch self {
        case .image(_, _, let width, let height): dimensions = (width, height)
        case .video(_, _, _, _, let width, let height): dimensions = (width, height)
        default: return nil
        }
        guard let width = dimensions.0, let height = dimensions.1,
              width > 0, height > 0 else { return nil }
        return CGFloat(width) / CGFloat(height)
    }
}

// MARK: - Presentation models

/// These small presentation models are deliberately independent from Reddit DTOs.
/// The Domain layer can map its Post/Comment/Community values into them, while
/// previews and the initial app shell remain usable without a network client.
struct PostCardModel: Identifiable, Hashable, Sendable {
    let id: String
    var community: String
    var author: String
    var authorFlair: Flair?
    var title: String
    var body: String {
        didSet {
            let blocks = RedditPostMarkdown.blocks(from: body)
            bodyPreview = RedditPostMarkdown.previewText(in: blocks)
            firstBodyImage = RedditPostMarkdown.images(in: blocks).first
        }
    }
    var bodyPreview: String
    private(set) var firstBodyImage: RedditMarkdownImage?
    var flair: Flair?
    var score: Int
    var comments: Int
    var age: String
    var vote: Int
    var isSaved: Bool
    var isSeen: Bool
    var isNSFW: Bool
    var isSpoiler: Bool
    var isSticky: Bool
    var isVideo: Bool
    var hasMedia: Bool
    var mediaTitle: String
    var shareURL: URL
    var mediaURL: URL?
    var thumbnailURL: URL?
    var mediaKind: String
    var galleryURLs: [URL]
    var audioURL: URL?
    /// Reddit's own dimensions for the video, when it publishes them.
    var mediaAspectRatio: CGFloat?

#if DEBUG
    static let screenshotCat = PostCardModel(
        id: "t3_screenshot-cat", community: "aww", author: "sunny_window",
        title: "Found the warmest spot in the house",
        body: "", score: 2_418, comments: 126, age: "2h", vote: 0,
        isSaved: false, isSeen: false, isNSFW: false, isSpoiler: false,
        isSticky: false, isVideo: false, hasMedia: true, mediaTitle: "Image",
        shareURL: URL(string: "https://www.reddit.com/r/aww/comments/screenshotcat")!,
        mediaURL: URL(string: "octonaut-screenshot://cat")!,
        mediaKind: "image"
    )

    static let screenshotCoast = PostCardModel(
        id: "t3_screenshot-coast", community: "photography", author: "trailwalker",
        title: "A quiet walk above the coast",
        body: "", score: 1_306, comments: 84, age: "4h", vote: 0,
        isSaved: true, isSeen: false, isNSFW: false, isSpoiler: false,
        isSticky: false, isVideo: false, hasMedia: true, mediaTitle: "Image",
        shareURL: URL(string: "https://www.reddit.com/r/photography/comments/screenshotcoast")!,
        mediaURL: URL(string: "octonaut-screenshot://coast")!,
        mediaKind: "image"
    )

    static let screenshotGallery = PostCardModel(
        id: "t3_screenshot-gallery", community: "photography", author: "trailwalker",
        title: "A sunny afternoon, two favourite views",
        body: "", score: 1_306, comments: 84, age: "4h", vote: 0,
        isSaved: false, isSeen: false, isNSFW: false, isSpoiler: false,
        isSticky: false, isVideo: false, hasMedia: true, mediaTitle: "Gallery",
        shareURL: URL(string: "https://www.reddit.com/r/photography/comments/screenshotgallery")!,
        mediaURL: URL(string: "octonaut-screenshot://coast")!,
        mediaKind: "gallery",
        galleryURLs: [URL(string: "octonaut-screenshot://coast")!, URL(string: "octonaut-screenshot://cat")!]
    )
#endif

    var isSensitive: Bool { isNSFW || isSpoiler }

    /// Sensitivity filtered through the two blur preferences. `isSensitive`
    /// stays unconditional so accessibility labels and badges can still
    /// describe the post when blurring is switched off.
    func isSensitive(blurringNSFW: Bool, blurringSpoilers: Bool) -> Bool {
        (isNSFW && blurringNSFW) || (isSpoiler && blurringSpoilers)
    }

    var fullname: String { IDNormalization.fullname(id, kind: "t3") }
    var prefersMediaFirstPresentation: Bool {
        let mediaLedKinds = ["image", "gallery", "video", "gif", "embeddedVideo"]
        let visibleBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
        return hasMedia
            && mediaLedKinds.contains(mediaKind)
            && (mediaURL != nil || !galleryURLs.isEmpty)
            && visibleBody.count <= 280
            && visibleBody.components(separatedBy: .newlines).count <= 3
    }

    init(
        id: String,
        community: String,
        author: String,
        authorFlair: Flair? = nil,
        title: String,
        body: String,
        flair: Flair? = nil,
        score: Int,
        comments: Int,
        age: String,
        vote: Int,
        isSaved: Bool,
        isSeen: Bool,
        isNSFW: Bool,
        isSpoiler: Bool,
        isSticky: Bool,
        isVideo: Bool,
        hasMedia: Bool,
        mediaTitle: String,
        shareURL: URL,
        mediaURL: URL? = nil,
        thumbnailURL: URL? = nil,
        mediaKind: String = "none",
        galleryURLs: [URL] = [],
        audioURL: URL? = nil,
        mediaAspectRatio: CGFloat? = nil,
        bodyPreview: String? = nil
    ) {
        self.id = id
        self.community = community
        self.author = author
        self.authorFlair = authorFlair
        self.title = title
        self.body = body
        self.flair = flair
        self.score = score
        self.comments = comments
        self.age = age
        self.vote = vote
        self.isSaved = isSaved
        self.isSeen = isSeen
        self.isNSFW = isNSFW
        self.isSpoiler = isSpoiler
        self.isSticky = isSticky
        self.isVideo = isVideo
        self.hasMedia = hasMedia
        self.mediaTitle = mediaTitle
        self.shareURL = shareURL
        self.mediaURL = mediaURL
        self.thumbnailURL = thumbnailURL
        self.mediaKind = mediaKind
        self.galleryURLs = galleryURLs
        self.audioURL = audioURL
        self.mediaAspectRatio = mediaAspectRatio
        let blocks = RedditPostMarkdown.blocks(from: body)
        self.bodyPreview = bodyPreview ?? RedditPostMarkdown.previewText(in: blocks)
        self.firstBodyImage = RedditPostMarkdown.images(in: blocks).first
    }

    init(post: Post) {
        self.init(
            id: post.id,
            community: post.community.name,
            author: post.author?.username ?? "",
            authorFlair: post.authorFlair,
            title: post.title,
            body: Self.displayBody(for: post),
            flair: post.flair,
            score: post.score ?? 0,
            comments: post.commentCount,
            age: post.createdAt.formatted(.relative(presentation: .named)),
            vote: post.vote.direction,
            isSaved: post.isSaved,
            isSeen: post.isHidden,
            isNSFW: post.isNSFW,
            isSpoiler: post.isSpoiler,
            isSticky: post.isSticky,
            isVideo: ["video", "gif", "embeddedVideo"].contains(post.media.kind),
            hasMedia: post.media.kind != "none",
            mediaTitle: post.media.kind.capitalized,
            shareURL: post.permalink,
            mediaURL: post.media.primaryURL,
            thumbnailURL: post.media.thumbnailURL,
            mediaKind: post.media.kind,
            galleryURLs: post.media.galleryURLs,
            audioURL: post.media.audioURL,
            mediaAspectRatio: post.media.aspectRatio
        )
    }

    private static func displayBody(for post: Post) -> String {
        guard let body = post.body?.plainText else { return "" }

        if post.media.kind == "embeddedVideo" || post.media.kind == "video",
           let mediaURL = post.media.primaryURL,
           let range = body.range(of: mediaURL.absoluteString) {
            return body.replacingCharacters(in: range, with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        guard post.media.kind == "image", let mediaURL = post.media.primaryURL else {
            return body
        }

        let visibleLines = body.components(separatedBy: .newlines).filter { line in
            let candidate = line.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "&amp;", with: "&")
            return URL(string: candidate) != mediaURL
        }
        return visibleLines.joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Creates the small amount of identity needed to render a detail route
    /// before the Reddit transport has returned the full post. The detail
    /// task replaces this placeholder with the decoded post when available.
    init(deepLinkURL: URL) {
        let components = deepLinkURL.pathComponents
        let commentsIndex = components.firstIndex {
            $0.caseInsensitiveCompare("comments") == .orderedSame
        }
        let id =
            commentsIndex.flatMap { index in
                components.indices.contains(index + 1) ? components[index + 1] : nil
            } ?? components.last(where: { $0 != "/" && !$0.isEmpty }) ?? deepLinkURL.absoluteString
        let communityIndex = components.firstIndex { $0.caseInsensitiveCompare("r") == .orderedSame }
        let community =
            communityIndex.flatMap { index in
                components.indices.contains(index + 1) ? components[index + 1] : nil
            } ?? "reddit"

        self.init(
            id: id,
            community: community,
            author: "",
            title: "Loading post…",
            body: "",
            score: 0,
            comments: 0,
            age: "",
            vote: 0,
            isSaved: false,
            isSeen: false,
            isNSFW: false,
            isSpoiler: false,
            isSticky: false,
            isVideo: false,
            hasMedia: false,
            mediaTitle: "",
            shareURL: deepLinkURL
        )
    }

    static let sample = PostCardModel(
        id: "t3_sample-1",
        community: "apple",
        author: "example_author",
        title: "What small iOS detail makes your day better?",
        body:
            "A place for practical tips, thoughtful discussion, and the little details that make an app feel native.",
        score: 1_284,
        comments: 218,
        age: "3h",
        vote: 1,
        isSaved: false,
        isSeen: false,
        isNSFW: false,
        isSpoiler: false,
        isSticky: false,
        isVideo: false,
        hasMedia: false,
        mediaTitle: "",
        shareURL: URL(string: "https://www.reddit.com/r/apple/comments/sample")!
    )

    static let mediaSample = PostCardModel(
        id: "t3_sample-2",
        community: "iphone",
        author: "pixel_wrangler",
        title: "A quiet desk setup for a focused afternoon",
        body: "",
        score: 864,
        comments: 74,
        age: "5h",
        vote: 0,
        isSaved: true,
        isSeen: false,
        isNSFW: false,
        isSpoiler: false,
        isSticky: false,
        isVideo: false,
        hasMedia: true,
        mediaTitle: "Image preview",
        shareURL: URL(string: "https://www.reddit.com/r/iphone/comments/sample2")!
    )
}

struct CommunityCardModel: Identifiable, Hashable, Sendable {
    let id: String
    var name: String
    var iconURL: URL?
    var memberCount: Int?
    var isSubscribed: Bool
    var isFavorite: Bool

    init(
        name: String,
        iconURL: URL? = nil,
        memberCount: Int? = nil,
        isSubscribed: Bool = false,
        isFavorite: Bool = false
    ) {
        self.id = name.lowercased()
        self.name = name
        self.iconURL = iconURL
        self.memberCount = memberCount
        self.isSubscribed = isSubscribed
        self.isFavorite = isFavorite
    }

    init(community: Community) {
        self.init(
            name: community.reference.name, iconURL: community.reference.iconURL,
            memberCount: community.subscribers,
            isSubscribed: community.isSubscribed, isFavorite: community.isFavorite)
    }
}

actor SubscribedCommunitiesCache {
    static let shared = SubscribedCommunitiesCache()

    struct Value: Sendable {
        let communities: [Community]
        let isFresh: Bool
    }

    private struct Entry: Codable {
        let storedAt: Date
        let communities: [Community]
    }

    private let directoryURL: URL
    private let freshness: TimeInterval = 15 * 60

    init(fileManager: FileManager = .default) {
        let cachesURL = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        directoryURL = cachesURL.appendingPathComponent("OctonautSubscribedCommunities", isDirectory: true)
        try? fileManager.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }

    func value(for account: AccountID, now: Date = .now) -> Value? {
        guard let data = try? Data(contentsOf: fileURL(for: account)),
              let entry = try? JSONDecoder().decode(Entry.self, from: data) else {
            return nil
        }
        return Value(
            communities: entry.communities,
            isFresh: now.timeIntervalSince(entry.storedAt) < freshness
        )
    }

    func store(_ communities: [Community], for account: AccountID, now: Date = .now) {
        let entry = Entry(storedAt: now, communities: communities)
        guard let data = try? JSONEncoder().encode(entry) else { return }
        try? data.write(to: fileURL(for: account), options: .atomic)
    }

    func remove(for account: AccountID) {
        try? FileManager.default.removeItem(at: fileURL(for: account))
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: directoryURL)
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }

    private func fileURL(for account: AccountID) -> URL {
        directoryURL.appendingPathComponent(account.rawValue.uuidString.lowercased()).appendingPathExtension("json")
    }
}

actor UserProfileCache {
    static let shared = UserProfileCache()

    struct Value: Sendable {
        let profile: UserProfile
        let posts: [Post]
        let comments: [UserComment]
        let isFresh: Bool
    }

    private struct Entry: Codable {
        let storedAt: Date
        let profile: UserProfile
        let posts: [Post]
        let comments: [UserComment]
    }

    private let directoryURL: URL
    private let freshness: TimeInterval

    init(
        fileManager: FileManager = .default,
        directoryURL: URL? = nil,
        freshness: TimeInterval = 60 * 60
    ) {
        let cachesURL = fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? fileManager.temporaryDirectory
        self.directoryURL = directoryURL
            ?? cachesURL.appendingPathComponent("OctonautUserProfiles", isDirectory: true)
        self.freshness = freshness
        try? fileManager.createDirectory(at: self.directoryURL, withIntermediateDirectories: true)
    }

    func value(
        for username: String,
        account: AccountID?,
        now: Date = .now
    ) -> Value? {
        guard let data = try? Data(contentsOf: fileURL(for: username, account: account)),
              let entry = try? JSONDecoder().decode(Entry.self, from: data) else {
            return nil
        }
        return Value(
            profile: entry.profile,
            posts: entry.posts,
            comments: entry.comments,
            isFresh: now.timeIntervalSince(entry.storedAt) < freshness
        )
    }

    func store(
        profile: UserProfile,
        posts: [Post],
        comments: [UserComment],
        for username: String,
        account: AccountID?,
        now: Date = .now
    ) {
        let entry = Entry(storedAt: now, profile: profile, posts: posts, comments: comments)
        let scopeDirectory = scopeDirectoryURL(for: account)
        try? FileManager.default.createDirectory(at: scopeDirectory, withIntermediateDirectories: true)
        guard let data = try? JSONEncoder().encode(entry) else { return }
        try? data.write(to: fileURL(for: username, account: account), options: .atomic)
    }

    func remove(for account: AccountID) {
        try? FileManager.default.removeItem(at: scopeDirectoryURL(for: account))
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: directoryURL)
        try? FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true)
    }

    private func fileURL(for username: String, account: AccountID?) -> URL {
        let normalizedUsername = username.lowercased().map { character in
            character.isLetter || character.isNumber || character == "_" || character == "-"
                ? character : "_"
        }
        return scopeDirectoryURL(for: account)
            .appendingPathComponent(String(normalizedUsername))
            .appendingPathExtension("json")
    }

    private func scopeDirectoryURL(for account: AccountID?) -> URL {
        directoryURL.appendingPathComponent(account?.description ?? "anonymous", isDirectory: true)
    }
}

struct CommentCardModel: Identifiable, Hashable, Sendable {
    let id: String
    var author: String
    var authorFlair: Flair?
    var body: String
    var score: Int
    var age: String
    var vote: Int
    var depth: Int
    var isModerator: Bool
    var isCollapsed: Bool
    var repliesCollapsed = false
    var children: [CommentCardModel]
    var isMoreNode: Bool
    var isDeleted: Bool
    var moreCount: Int?
    var moreFailed: Bool
    var moreParentFullname: String?
    var moreContinuation: CommentContinuation?

    var moreChildIDs: [String] {
        guard case .children(let ids) = moreContinuation else { return [] }
        return ids
    }

    var hasCommentPage: Bool {
        if case .page = moreContinuation { return true }
        return false
    }

    func isOriginalPoster(postAuthor: String) -> Bool {
        guard !author.isEmpty, !postAuthor.isEmpty else { return false }
        return author.caseInsensitiveCompare(postAuthor) == .orderedSame
    }

    init(
        id: String,
        author: String,
        authorFlair: Flair? = nil,
        body: String,
        score: Int,
        age: String,
        vote: Int,
        depth: Int,
        isModerator: Bool,
        isCollapsed: Bool,
        children: [CommentCardModel],
        isMoreNode: Bool = false,
        isDeleted: Bool = false,
        moreCount: Int? = nil,
        moreFailed: Bool = false,
        moreParentFullname: String? = nil,
        moreContinuation: CommentContinuation? = nil
    ) {
        self.id = id
        self.author = author
        self.authorFlair = authorFlair
        self.body = body
        self.score = score
        self.age = age
        self.vote = vote
        self.depth = depth
        self.isModerator = isModerator
        self.isCollapsed = isCollapsed
        self.children = children
        self.isMoreNode = isMoreNode
        self.isDeleted = isDeleted
        self.moreCount = moreCount
        self.moreFailed = moreFailed
        self.moreParentFullname = moreParentFullname
        self.moreContinuation = moreContinuation
    }

    init(comment: CommentNode, depth: Int = 0, isCollapsed: Bool = false) {
        self.init(
            id: comment.id,
            author: comment.author?.username ?? "",
            authorFlair: comment.authorFlair,
            body: comment.body?.plainText ?? "",
            score: comment.score ?? 0,
            age: comment.createdAt.formatted(.relative(presentation: .named)),
            vote: comment.vote.direction,
            depth: depth,
            isModerator: comment.isDistinguished,
            isCollapsed: isCollapsed,
            children: comment.children.map { child in
                switch child {
                case .comment(let node): return CommentCardModel(comment: node, depth: depth + 1)
                case .more(let more): return CommentCardModel.more(more, depth: depth + 1)
                case .deleted(let deleted): return CommentCardModel.deleted(deleted, depth: depth + 1)
                }
            }
        )
    }

    static func more(_ node: MoreCommentsNode, depth: Int) -> CommentCardModel {
        CommentCardModel(
            id: node.id, author: "", body: "", score: 0, age: "", vote: 0, depth: depth,
            isModerator: false, isCollapsed: false, children: [], isMoreNode: true,
            moreCount: node.count ?? node.childIDs.count,
            moreParentFullname: node.parentFullname,
            moreContinuation: node.continuation)
    }

    static func deleted(_ node: DeletedCommentNode, depth: Int) -> CommentCardModel {
        CommentCardModel(
            id: node.id, author: "", body: node.reason.isEmpty ? "[deleted]" : node.reason, score: 0,
            age: "", vote: 0, depth: depth, isModerator: false, isCollapsed: false, children: [],
            isDeleted: true)
    }

    static let samples: [CommentCardModel] = [
        CommentCardModel(
            id: "t1_comment-1", author: "swift_reader",
            body:
                "The little haptic when a copy action succeeds is one of my favourites. It is quick and never gets in the way.",
            score: 523, age: "2h", vote: 1, depth: 0, isModerator: false, isCollapsed: false,
            children: [
                CommentCardModel(
                    id: "t1_comment-1a", author: "native_by_design",
                    body: "Good haptics are almost invisible until an app leaves them out.", score: 83,
                    age: "1h", vote: 0, depth: 1, isModerator: false, isCollapsed: false, children: [])
            ]),
        CommentCardModel(
            id: "t1_comment-2", author: "AutoModerator",
            body: "This is an automated message. Please read the community rules before participating.",
            score: 1, age: "5h", vote: 0, depth: 0, isModerator: true, isCollapsed: true, children: []),
        CommentCardModel(
            id: "t1_comment-3", author: "paperback",
            body:
                "For me it is being able to keep a draft around when I leave a sheet. Small, but it makes reading and replying feel connected.",
            score: 271, age: "4h", vote: 0, depth: 0, isModerator: false, isCollapsed: false, children: []
        ),
    ]
}

struct UserCommentCardModel: Identifiable, Hashable, Sendable {
    let id: String
    var author: String
    var body: String
    var score: Int
    var age: String
    var vote: Int
    var postTitle: String
    var postURL: URL?
    var community: String

    init(comment: UserComment) {
        id = comment.id
        author = comment.author?.username ?? "[deleted]"
        body = comment.body?.plainText ?? "[deleted]"
        score = comment.score ?? 0
        age = comment.createdAt.formatted(.relative(presentation: .named))
        vote = comment.vote.direction
        postTitle = comment.postTitle ?? "Reddit post"
        postURL = comment.postPermalink
        community = comment.community?.name ?? "reddit"
    }
}

struct InboxCardModel: Identifiable, Hashable, Sendable {
    enum Kind: String, Hashable, Sendable { case reply, mention, message }
    let id: String
    var kind: Kind
    var title: String
    var subtitle: String
    var preview: String
    var author: String
    var age: String
    var score: Int?
    var isUnread: Bool
    var postURL: URL? = nil
    var conversationID: String? = nil
}

struct AccountCardModel: Identifiable, Hashable, Sendable {
    let id: String
    var username: String
    var accountAge: String
    var postKarma: Int
    var commentKarma: Int
    var isActive: Bool
    var needsLogin: Bool

    init(
        id: String,
        username: String,
        accountAge: String,
        postKarma: Int,
        commentKarma: Int,
        isActive: Bool,
        needsLogin: Bool
    ) {
        self.id = id
        self.username = username
        self.accountAge = accountAge
        self.postKarma = postKarma
        self.commentKarma = commentKarma
        self.isActive = isActive
        self.needsLogin = needsLogin
    }

    init(account: Account, isActive: Bool = false) {
        self.init(
            id: account.id.rawValue.uuidString, username: account.username,
            accountAge: account.createdAt.formatted(.relative(presentation: .named)), postKarma: 0,
            commentKarma: 0, isActive: isActive, needsLogin: account.health == .needsLogin)
    }
}

struct FeedDescriptorModel: Hashable, Sendable {
    enum Kind: String, Hashable, Sendable { case home, popular, all, community, multireddit, custom }
    var kind: Kind
    var name: String
    var customFeedID: UUID? = nil
    var communities: [String] = []

    static let home = FeedDescriptorModel(kind: .home, name: "Home")
    static let popular = FeedDescriptorModel(kind: .popular, name: "Popular")
    static let all = FeedDescriptorModel(kind: .all, name: "All")

    /// The reddit.com page for this feed, or nil when it has no public URL.
    var shareURL: URL? {
        let path: String
        switch kind {
        case .home: path = "/"
        case .popular: path = "/r/popular/"
        case .all: path = "/r/all/"
        case .community: path = "/r/\(name)/"
        case .custom:
            guard !communities.isEmpty else { return nil }
            path = "/r/\(communities.joined(separator: "+"))/"
        case .multireddit: return nil
        }
        guard let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return nil }
        return URL(string: "https://www.reddit.com\(encoded)")
    }
}

enum ComposerKind: String, CaseIterable, Identifiable, Hashable, Sendable {
    case post
    case comment
    case message
    case edit

    var id: String { rawValue }
    var title: String {
        switch self {
        case .post: "New Post"
        case .comment: "Reply"
        case .message: "New Message"
        case .edit: "Edit"
        }
    }
}

enum SettingsDestination: String, CaseIterable, Identifiable, Hashable, Sendable {
    case general, theme, appearance, intelligence, account, blockedUsers, dataUse, statistics, advanced, about

    var id: String { rawValue }
    var title: String {
        switch self {
        case .general: "General"
        case .theme: "Theme"
        case .appearance: "Appearance"
        case .intelligence: "Intelligence"
        case .account: "Account"
        case .blockedUsers: "Blocked Users"
        case .dataUse: "Data Use"
        case .statistics: "Statistics"
        case .advanced: "Advanced"
        case .about: "About"
        }
    }
}

/// Reddit's saved, upvoted, downvoted, and hidden listings hold posts and
/// comments together. A screen showing one of them picks a side.
enum UserSectionContent: String, CaseIterable, Identifiable, Hashable, Sendable {
    case posts = "Posts"
    case comments = "Comments"
    var id: String { rawValue }
}

/// Keeps only the removed row, so rollback preserves other saved-list edits.
struct UserSectionPostRemoval {
    let post: PostCardModel
    let index: Int

    init?(postID: String, posts: inout [PostCardModel]) {
        guard let index = posts.firstIndex(where: { $0.id == postID }) else { return nil }
        self.index = index
        post = posts.remove(at: index)
    }

    func restore(in posts: inout [PostCardModel]) {
        guard !posts.contains(where: { $0.id == post.id }) else { return }
        posts.insert(post, at: min(index, posts.count))
    }
}

/// One page of a profile section, owned by the screen that requested it.
struct UserSectionPage: Sendable {
    var posts: [PostCardModel] = []
    var comments: [UserCommentCardModel] = []
    var nextPage: String?
}

enum FeatureSearchScope: String, CaseIterable, Identifiable, Hashable, Sendable {
    case posts = "Posts"
    case communities = "Communities"
    case users = "Users"
    var id: String { rawValue }
}

enum OctonautUserDestination {
    static func route(for username: String) -> FeatureRoute? {
        guard !username.isEmpty, username.count <= 20,
              username.unicodeScalars.allSatisfy({
                  CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-").contains($0)
              }) else { return nil }
        return .account(username)
    }

    static func profileURL(for username: String) -> URL? {
        guard route(for: username) != nil else { return nil }
        return URL(string: "https://www.reddit.com/user/\(username)/")
    }
}

enum FeatureRoute: Hashable {
    var requiresLogin: Bool {
        switch self {
        case .account, .userSection, .conversation, .composer: true
        default: false
        }
    }

    case feed(FeedDescriptorModel)
    case post(PostCardModel)
    case postURL(URL)
    case community(String)
    case search(String)
    case conversation(String)
    case account(String)
    case userSection(username: String, section: UserSection)
    case settings(SettingsDestination)
    case composer(ComposerKind)
    case gallery(FeedDescriptorModel)
    case mediaURL(URL)
    case web(URL)
}

/// Converts URLs received from Share sheets, universal links, and copied
/// Reddit links into feature routes. Keeping this parser pure makes it safe to
/// use from the app shell and straightforward to test without a network call.
enum OctonautFeatureURLRouter {
    private static let redditHosts: Set<String> = [
        "reddit.com", "www.reddit.com", "old.reddit.com", "new.reddit.com", "m.reddit.com",
    ]
    private static let mediaHosts: Set<String> = [
        "i.redd.it", "preview.redd.it", "external-preview.redd.it", "v.redd.it",
    ]

    static func route(_ url: URL) -> FeatureRoute? {
        guard let host = url.host?.lowercased() else { return nil }

        if url.scheme?.lowercased() == "octonaut" {
            let path = url.pathComponents.filter { $0 != "/" && !$0.isEmpty }
            switch host {
            case "feed":
                switch path.first?.lowercased() {
                case "home": return .feed(.home)
                case "all": return .feed(.all)
                default: return .feed(.popular)
                }
            case "community":
                guard let name = path.first else { return nil }
                return .community(name)
            case "post":
                guard let identifier = path.first else { return nil }
                return .postURL(URL(string: "https://www.reddit.com/comments/\(identifier)")!)
            case "user":
                guard let username = path.first else { return nil }
                return .account(username)
            case "search":
                let query =
                    URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: {
                        $0.name == "q"
                    })?.value
                    ?? path.first
                    ?? ""
                return .search(query)
            case "settings":
                return .settings(.general)
            default:
                return nil
            }
        }

        if host == "redd.it" {
            guard let identifier = url.pathComponents.last(where: { $0 != "/" && !$0.isEmpty }) else {
                return nil
            }
            return .postURL(URL(string: "https://www.reddit.com/comments/\(identifier)") ?? url)
        }

        if mediaHosts.contains(host) {
            return .mediaURL(url)
        }

        guard redditHosts.contains(host) else { return nil }
        let components = url.pathComponents
        let lowercased = components.map { $0.lowercased() }

        if let commentsIndex = lowercased.firstIndex(of: "comments"),
            components.indices.contains(commentsIndex + 1)
        {
            return .postURL(url)
        }

        if let galleryIndex = lowercased.firstIndex(of: "gallery"),
            components.indices.contains(galleryIndex + 1)
        {
            return .postURL(url)
        }

        if let communityIndex = lowercased.firstIndex(of: "r"),
            components.indices.contains(communityIndex + 1)
        {
            let name = components[communityIndex + 1]
            guard !name.isEmpty else { return .web(url) }
            return .community(name)
        }

        return .web(url)
    }
}

enum FeatureSheet: Identifiable, Hashable {
    case quickCommunitySearch
    case quickAccountSwitcher
    case composer(ComposerKind, community: String?)

    var id: String {
        switch self {
        case .quickCommunitySearch: "quick-community-search"
        case .quickAccountSwitcher: "quick-account-switcher"
        case .composer(let kind, let community): "composer-\(kind.rawValue)-\(community ?? "none")"
        }
    }
}

@MainActor
@Observable
final class OctonautFeatureStore {
    enum DetachedPostActionKind: Hashable {
        case vote
        case save
    }

    private struct DetachedPostActionKey: Hashable {
        let accountID: AccountID
        let postID: String
        let kind: DetachedPostActionKind
    }

    private let screenshotMode: Bool
    private struct FeedCacheEntry {
        var posts: [PostCardModel]
        let filteredPostCount: Int
        let nextPage: String?
        let communityFailures: [FeedCommunityFailure]
        let filterRevision: Int
        let storedAt: Date
    }
    private struct DetailCacheKey: Hashable {
        let postID: String
        let permalink: URL
        let sort: String
        let accountID: AccountID?
    }
    private struct DetailCacheEntry {
        let post: PostCardModel
        let comments: [CommentCardModel]
        let storedAt: Date
    }

    /// A feed's rows depend on the selected sort as much as on the feed
    /// itself, so the sort belongs in the cache key. Keying on the descriptor
    /// alone served Top rows to a reader who had since switched to New.
    private struct FeedCacheKey: Hashable {
        let descriptor: FeedDescriptorModel
        let sort: PostSort
        let topTime: TopTime?
    }

    @ObservationIgnored private let reddit: (any RedditClient)?
    @ObservationIgnored private let authenticated: (any AuthenticatedRedditService)?
    @ObservationIgnored private let intelligence: (any IntelligenceService)?
    @ObservationIgnored private let settings: SettingsStore?
    @ObservationIgnored private let persistence: (any PersistenceStore)?
    @ObservationIgnored private let semanticFilter: SemanticFilterEngine?
    /// The selected account is optional because public feeds and previews do
    /// not need credentials. The app can update this value when its account
    /// coordinator changes selection.
    private var accountID: AccountID?
    private var accountGeneration: UInt = 0
    private var nextPage: String?
    @ObservationIgnored private var feedRequestID = UUID()
    @ObservationIgnored private var detailRequestID = UUID()
    private var loadedFeed: FeedDescriptorModel?
    @ObservationIgnored private var feedCache: [FeedCacheKey: FeedCacheEntry] = [:]
    @ObservationIgnored private let feedCacheFreshness: TimeInterval = 15 * 60
    /// The feed whose remembered sort has already been resolved, so arriving
    /// at a feed reads the record once rather than on every appearance -- and
    /// so a sort chosen while reading is not immediately overwritten by the
    /// stored one.
    @ObservationIgnored private var sortResolvedForFeedKey: String?
    @ObservationIgnored private var sortResolvedSettingsRevision: UInt?
    @ObservationIgnored private var detailCache: [DetailCacheKey: DetailCacheEntry] = [:]
    @ObservationIgnored private let detailCacheFreshness: TimeInterval = 10 * 60
    @ObservationIgnored private let detailCacheCapacity = 20
    @ObservationIgnored private var visibleDetailKey: DetailCacheKey?
    @ObservationIgnored private var communitiesRefreshTask: Task<Void, Never>?
    @ObservationIgnored private var communitiesRefreshID: UUID?
    private struct SubscriptionKey: Hashable {
        let accountID: AccountID
        let communityID: String
    }
    private var subscriptionsSaving: Set<SubscriptionKey> = []
    var posts: [PostCardModel] = [
        .sample,
        .mediaSample,
        PostCardModel(
            id: "t3_sample-3", community: "swift", author: "concurrency",
            title: "Swift 6 migration: what did you change first?",
            body:
                "A practical discussion about strict concurrency, actors, and the changes that paid off.",
            score: 642, comments: 96, age: "7h", vote: 0, isSaved: false, isSeen: true, isNSFW: false,
            isSpoiler: false, isSticky: false, isVideo: false, hasMedia: false, mediaTitle: "",
            shareURL: URL(string: "https://www.reddit.com/r/swift/comments/sample3")!),
        PostCardModel(
            id: "t3_sample-4", community: "technology", author: "daylight_savings",
            title: "What are you reading this week?",
            body: "Share a useful paper, book, or long-form article.", score: 414, comments: 61,
            age: "9h", vote: -1, isSaved: false, isSeen: false, isNSFW: false, isSpoiler: false,
            isSticky: true, isVideo: false, hasMedia: false, mediaTitle: "",
            shareURL: URL(string: "https://www.reddit.com/r/technology/comments/sample4")!),
    ]
    var communities: [CommunityCardModel] = [
        CommunityCardModel(name: "apple", memberCount: 5_100_000, isSubscribed: true, isFavorite: true),
        CommunityCardModel(name: "swift", memberCount: 260_000, isSubscribed: true),
        CommunityCardModel(
            name: "iphone", memberCount: 4_300_000, isSubscribed: true, isFavorite: true),
        CommunityCardModel(name: "technology", memberCount: 16_000_000),
    ]
    var inbox: [InboxCardModel] = [
        InboxCardModel(
            id: "inbox-1", kind: .reply, title: "Re: What small iOS detail makes your day better?",
            subtitle: "r/apple • swift_reader",
            preview: "The little haptic when a copy action succeeds is one of my favourites.",
            author: "swift_reader", age: "2h", score: 523, isUnread: true),
        InboxCardModel(
            id: "inbox-2", kind: .mention, title: "You were mentioned in a comment",
            subtitle: "r/swift • native_by_design",
            preview: "I agree with @example_author on this approach.", author: "native_by_design",
            age: "5h", score: 83, isUnread: true),
        InboxCardModel(
            id: "inbox-3", kind: .message, title: "Welcome to the community", subtitle: "mod_team",
            preview: "Thanks for joining. Please take a moment to read the rules.", author: "mod_team",
            age: "1d", score: nil, isUnread: false),
    ]
    var accounts: [AccountCardModel] = [
        AccountCardModel(
            id: "account-1", username: "example_author", accountAge: "6 years", postKarma: 12_480,
            commentKarma: 48_320, isActive: true, needsLogin: false)
    ]
    var comments = CommentCardModel.samples
    var feedState: OctonautLoadState = .loaded
    /// Set when loading the next page fails after the client's own retries.
    /// The loaded posts stay on screen and the feed footer offers a retry.
    private(set) var nextPageError: String?
    private(set) var feedCommunityFailures: [FeedCommunityFailure] = []
    /// The newest vote or save sent for each item. A failure only rolls back
    /// the UI when no later tap on the same item has superseded it.
    @ObservationIgnored private var latestMutation: [String: UUID] = [:]
    @ObservationIgnored private var pendingDetachedPostActions: Set<DetachedPostActionKey> = []
    var communitiesState: OctonautLoadState = .loaded
    var inboxState: OctonautLoadState = .loaded
    var searchText = ""
    var selectedSort: PostSort = .best
    var selectedTopTime: TopTime = .day
    var detailState: OctonautLoadState = .idle
    var showsEmptyComments: Bool { detailState == .loaded && comments.isEmpty }
    var detailPost: PostCardModel?
    var moreLoadingIDs: Set<String> = []
    var moreFailedIDs: Set<String> = []
    var filteredPostCount = 0
    private var newlySeenPostIDs: Set<String> = []
    private var seenVisibilityRevision: UInt?
    @ObservationIgnored private var seenWriteRevision: UInt = 0
    @ObservationIgnored private var seenWrite: Task<Void, Never>?
    @ObservationIgnored private var storedSeenPostIDs: Set<String> = []
    @ObservationIgnored private var failedSeenChanges: [String: SeenChange] = [:]

    private struct SeenChange {
        let isSeen: Bool
        let date: Date
    }

    var visibleFeedPosts: [PostCardModel] {
        guard let settings else { return posts }
        let hideRead = settings.hidesReadPosts(in: loadedFeed)
        let mutes = loadedFeed?.kind == .community ? [:] : settings.mutedUntil
        guard hideRead || !mutes.isEmpty else { return posts }
        let now = Date.now
        let keepVisible = seenVisibilityRevision == settings.hideSeenPostsRevision
        return posts.filter { post in
            if !mutes.isEmpty, let until = mutes[post.community.lowercased()], until > now { return false }
            return !hideRead || !post.isSeen || (keepVisible && newlySeenPostIDs.contains(post.id))
        }
    }
    var visibleFeedFilteredPostCount: Int {
        filteredPostCount + posts.count - visibleFeedPosts.count
    }
    var userProfile: UserProfile?
    var userProfilePosts: [PostCardModel] = []
    var userProfileComments: [UserCommentCardModel] = []
    var userProfileState: OctonautLoadState = .idle
    var loadedUserProfileUsername = ""
    var loadedUserProfileAccountContext = ""
    /// Unread inbox fullnames fetched for the badge, so it is right before
    /// the Inbox has been opened and whatever filter the Inbox shows.
    private(set) var unreadInboxIDs: Set<String> = []
    @ObservationIgnored private var unreadRequestID = UUID()
    var unreadCount: Int {
        // Rows the Inbox has loaded are newer than the badge fetch.
        let read = Set(inbox.lazy.filter { !$0.isUnread }.map(\.id))
        let unread = Set(inbox.lazy.filter(\.isUnread).map(\.id))
        return unreadInboxIDs.subtracting(read).union(unread).count
    }
    var accountContextKey: String {
        "\(accountID?.description ?? "anonymous"):\(accountGeneration)"
    }

    /// Adapter initializer for the Domain layer. Live clients can feed their
    /// decoded values here without making SwiftUI views know about DTOs.
    init(
        domainPosts: [Post] = [],
        domainComments: [CommentTreeNode] = [],
        domainCommunities: [Community] = [],
        domainAccounts: [Account] = [],
        reddit: (any RedditClient)? = nil,
        authenticated: (any AuthenticatedRedditService)? = nil,
        accountID: AccountID? = nil,
        intelligence: (any IntelligenceService)? = nil,
        settings: SettingsStore? = nil,
        persistence: (any PersistenceStore)? = nil,
        screenshotMode: Bool = false
    ) {
        self.screenshotMode = screenshotMode
        self.reddit = reddit
        self.authenticated = authenticated
        self.accountID = accountID
        self.intelligence = intelligence
        self.settings = settings
        self.persistence = persistence
        self.semanticFilter = intelligence.map(SemanticFilterEngine.init(service:))
        if let settings {
            selectedSort = defaultSort
            selectedTopTime = settings.defaultTopTime
        }
        if reddit != nil {
            // Live stores start empty. Sample rows are reserved for previews.
            if domainPosts.isEmpty { posts = [] }
            if domainComments.isEmpty { comments = [] }
            if domainCommunities.isEmpty { communities = [] }
        }
        if reddit != nil, domainAccounts.isEmpty {
            accounts = []
            inbox = []
        }
        if !domainPosts.isEmpty { posts = domainPosts.map(PostCardModel.init) }
        if !domainComments.isEmpty {
            comments = domainComments.compactMap { node in
                guard case .comment(let comment) = node else { return nil }
                return CommentCardModel(comment: comment)
            }
        }
        if !domainCommunities.isEmpty { communities = domainCommunities.map(CommunityCardModel.init) }
        if !domainAccounts.isEmpty {
            accounts = domainAccounts.enumerated().map { index, account in
                AccountCardModel(account: account, isActive: index == 0)
            }
            self.accountID = accountID ?? domainAccounts.first?.id
        }
        if screenshotMode {
#if DEBUG
            posts = [.screenshotCat, .screenshotCoast, .sample]
            if ProcessInfo.processInfo.environment["OCTONAUT_SCREENSHOT"] == "comments-pagination" {
                posts = [PostCardModel(post: FixtureData.posts[0])]
            }
            if ProcessInfo.processInfo.environment["OCTONAUT_SCREENSHOT"] == "media-sizing" {
                var portrait = PostCardModel.screenshotCat
                portrait.title = "Portrait media, 1:4"
                portrait.mediaURL = URL(string: "octonaut-screenshot://portrait-sizing")
                var landscape = PostCardModel.screenshotCoast
                landscape.title = "Landscape media, 4:1"
                landscape.mediaURL = URL(string: "octonaut-screenshot://landscape-sizing")
                var gallery = PostCardModel.sample
                gallery.title = "Packed portrait gallery"
                gallery.hasMedia = true
                gallery.mediaKind = "gallery"
                gallery.galleryURLs = Array(repeating: URL(string: "octonaut-screenshot://portrait-sizing")!, count: 5)
                posts = [gallery, portrait, landscape]
            }
            comments = [
                CommentCardModel(
                    id: "t1_coast-1", author: "morning_light",
                    body: "The colours are lovely. That path looks peaceful.",
                    score: 284, age: "1h", vote: 1, depth: 0, isModerator: false,
                    isCollapsed: false, children: []
                ),
                CommentCardModel(
                    id: "t1_coast-2", author: "sea_air",
                    body: "I would happily spend an afternoon walking there.",
                    score: 96, age: "48m", vote: 0, depth: 0, isModerator: false,
                    isCollapsed: false, children: []
                )
            ]
            if ProcessInfo.processInfo.environment["OCTONAUT_SCREENSHOT"] == "comment-images" {
                let content: [String: RedditJSONValue] = [
                    "markdown": .string("The colours are lovely. That path looks peaceful.\n\nProcessing img octonaut-comment-fixture..."),
                    "html": .string(#"<p><a href="https://i.redd.it/octonaut-comment-fixture.png">&lt;image&gt;</a></p>"#),
                ]
                if let body = RedditGraphQLRichText.decode(content, thingID: comments[0].id) {
                    comments[0].body = body.plainText
                }
            }
            if ProcessInfo.processInfo.environment["OCTONAUT_SCREENSHOT"] == "reading" {
                comments += (1...16).map { index in
                    CommentCardModel(
                        id: "t1_thread-\(index)", author: "reader_\(index)", body: "Thread \(index)",
                        score: index, age: "1h", vote: 0, depth: 0, isModerator: false,
                        isCollapsed: false, children: [
                            CommentCardModel(
                                id: "t1_reply-\(index)", author: "visitor", body: "Reply to thread \(index)",
                                score: 1, age: "10m", vote: 0, depth: 1, isModerator: false,
                                isCollapsed: false, children: [])
                        ])
                }
            }
#endif
        }
    }

    /// Keeps the feature store aligned with the account coordinator. The
    /// coordinator remains the source of truth; this value binds feed reads
    /// to the selected session and lets stale responses be discarded.
    func synchronizeAccount(id: AccountID?, generation: UInt, accounts domainAccounts: [Account]) {
        if screenshotMode { return }
        let selectionChanged = accountID != id || accountGeneration != generation
        accountID = id
        accountGeneration = generation
        accounts = domainAccounts.map { AccountCardModel(account: $0, isActive: $0.id == id) }

        guard selectionChanged else { return }
        communitiesRefreshTask?.cancel()
        communitiesRefreshTask = nil
        communitiesRefreshID = nil
        // Session blocks belong to the account that made them.
        blockedAuthors.removeAll()
        feedCache.removeAll()
        detailCache.removeAll()
        visibleDetailKey = nil
        nextPage = nil
        feedCommunityFailures = []
        loadedFeed = nil
        newlySeenPostIDs.removeAll()
        detailPost = nil
        detailState = .idle
        moreLoadingIDs.removeAll()
        moreFailedIDs.removeAll()
        comments.removeAll()
        inbox.removeAll()
        userProfile = nil
        userProfilePosts.removeAll()
        userProfileComments.removeAll()
        userProfileState = .idle
        loadedUserProfileUsername = ""
        loadedUserProfileAccountContext = ""
        nextPageError = nil
        filteredPostCount = 0
        unreadInboxIDs.removeAll()
        unreadRequestID = UUID()
        communities.removeAll()
        communitiesState = id == nil ? .empty : .idle
        inboxState = id == nil ? .empty : .idle
        if reddit != nil {
            posts.removeAll()
            feedState = .idle
        }
    }

    private func isCurrentAccount(_ id: AccountID?, generation: UInt) -> Bool {
        accountID == id && accountGeneration == generation
    }

    /// Lowercased usernames blocked from the selected account this session.
    /// Their posts and comments are removed from loaded content right away and
    /// filtered out of later loads, rather than waiting for Reddit to stop
    /// returning them.
    private(set) var blockedAuthors: Set<String> = []

    func isBlockedAuthor(_ username: String) -> Bool {
        !blockedAuthors.isEmpty && blockedAuthors.contains(username.lowercased())
    }

    /// Hides a newly blocked author's posts and comments everywhere the store
    /// holds them. Unblocking stops the filtering and drops cached pages so
    /// their content can return on the next load.
    func applyBlock(_ blocked: Bool, username: String) {
        let author = username.lowercased()
        guard blocked else {
            guard blockedAuthors.remove(author) != nil else { return }
            feedCache.removeAll()
            detailCache.removeAll()
            visibleDetailKey = nil
            return
        }
        blockedAuthors.insert(author)
        let visibleCount = posts.count
        posts.removeAll { isBlockedAuthor($0.author) }
        filteredPostCount += visibleCount - posts.count
        comments = withoutBlockedAuthors(comments)
        userProfilePosts.removeAll { isBlockedAuthor($0.author) }
        userProfileComments.removeAll { isBlockedAuthor($0.author) }
        if let detailPost, isBlockedAuthor(detailPost.author) {
            self.detailPost = nil
            comments.removeAll()
        }
        feedCache = feedCache.mapValues { entry in
            let kept = entry.posts.filter { !isBlockedAuthor($0.author) }
            return FeedCacheEntry(
                posts: kept,
                filteredPostCount: entry.filteredPostCount + entry.posts.count - kept.count,
                nextPage: entry.nextPage,
                communityFailures: entry.communityFailures,
                filterRevision: entry.filterRevision,
                storedAt: entry.storedAt
            )
        }
        detailCache = detailCache.filter { !isBlockedAuthor($0.value.post.author) }.mapValues { entry in
            DetailCacheEntry(post: entry.post, comments: withoutBlockedAuthors(entry.comments), storedAt: entry.storedAt)
        }
    }

    /// Drops blocked authors' comments along with their reply threads, which
    /// would otherwise hang off a missing parent.
    private func withoutBlockedAuthors(_ values: [CommentCardModel]) -> [CommentCardModel] {
        guard !blockedAuthors.isEmpty else { return values }
        return values.compactMap { comment in
            guard comment.isMoreNode || comment.isDeleted || !isBlockedAuthor(comment.author) else { return nil }
            var comment = comment
            comment.children = withoutBlockedAuthors(comment.children)
            return comment
        }
    }

    /// Invalidate pending work before changing the visible selection.
    func clearVisibleFeed(isLoading: Bool = true) {
        feedRequestID = UUID()
        loadedFeed = nil
        newlySeenPostIDs.removeAll()
        feedCommunityFailures = []
        posts = []
        nextPage = nil
        nextPageError = nil
        filteredPostCount = 0
        feedState = isLoading ? .loading : .idle
        clearPostDetail()
    }

    func clearPostDetail() {
        saveVisibleDetail()
        detailRequestID = UUID()
        visibleDetailKey = nil
        detailPost = nil
        comments = []
        moreLoadingIDs.removeAll()
        moreFailedIDs.removeAll()
        detailState = .idle
    }

    func refreshPosts(for descriptor: FeedDescriptorModel = .popular, forceRefresh: Bool = false) async {
        if Task.isCancelled { return }
        if screenshotMode {
            if forceRefresh || loadedFeed != descriptor { newlySeenPostIDs.removeAll() }
            loadedFeed = descriptor
            return
        }
        let requestID = UUID()
        feedRequestID = requestID
        nextPageError = nil
        let selectedAccountID = accountID
        let selectedGeneration = accountGeneration
        let seenVisibilityAtStart = settings?.hideSeenPostsRevision
        let seenBeforeRefresh = forceRefresh && loadedFeed == descriptor ? newlySeenPostIDs : []
        defer {
            if loadedFeed == descriptor,
               isCurrentAccount(selectedAccountID, generation: selectedGeneration),
               settings?.hideSeenPostsRevision == seenVisibilityAtStart {
                newlySeenPostIDs.subtract(seenBeforeRefresh)
            }
        }
        if forceRefresh { enqueueSeenChanges() }
        let sortSettingsRevision = settings?.feedSortPreferenceRevision
        // Resolve before computing the cache key, but keep the lookup tied to this load.
        await resolveStoredSort(for: descriptor, requestID: requestID)
        guard feedRequestID == requestID, !Task.isCancelled,
              isCurrentAccount(selectedAccountID, generation: selectedGeneration),
              settings?.feedSortPreferenceRevision == sortSettingsRevision else { return }
        let filterRevision = Int(settings?.filterRevision ?? 0)
        let cacheKey = feedCacheKey(for: descriptor)
        var hasWarmContent = loadedFeed == descriptor && !posts.isEmpty
        if !forceRefresh,
           let cached = feedCache[cacheKey],
           cached.filterRevision == filterRevision {
            if loadedFeed != descriptor { newlySeenPostIDs.removeAll() }
            posts = cached.posts
            filteredPostCount = cached.filteredPostCount
            nextPage = cached.nextPage
            feedCommunityFailures = cached.communityFailures
            loadedFeed = descriptor
            feedState = posts.isEmpty && nextPage == nil ? .empty : .loaded
            hasWarmContent = !posts.isEmpty
            if Date.now.timeIntervalSince(cached.storedAt) < feedCacheFreshness {
                return
            }
        }

        feedState = hasWarmContent ? .loaded : .loading
        if !hasWarmContent {
            feedCommunityFailures = []
            posts = []
            loadedFeed = nil
            newlySeenPostIDs.removeAll()
            nextPage = nil
            filteredPostCount = 0
        }
        guard let reddit else {
            try? await Task.sleep(for: .milliseconds(240))
            guard feedRequestID == requestID, !Task.isCancelled else { return }
            feedState = posts.isEmpty && nextPage == nil ? .empty : .loaded
            return
        }

        do {
            let listing = try await reddit.listing(
                ListingRequest(
                    feed: domainFeed(for: descriptor),
                    limit: 35,
                    accountScope: selectedAccountID.map(AccountScope.account) ?? .anonymous,
                    responseCachePolicy: forceRefresh ? .reloadIgnoringCache : .useCache
                ),
                account: selectedAccountID
            )
            guard feedRequestID == requestID, !Task.isCancelled, isCurrentAccount(selectedAccountID, generation: selectedGeneration)
            else { return }
            let filtered = await applyFilters(to: listing.uniqueItems())
            guard feedRequestID == requestID, !Task.isCancelled, isCurrentAccount(selectedAccountID, generation: selectedGeneration)
            else { return }
            let seenIDs = await loadSeenPostIDs()
            guard feedRequestID == requestID, !Task.isCancelled, isCurrentAccount(selectedAccountID, generation: selectedGeneration)
            else { return }
            posts = cardModels(for: filtered.posts, seenIDs: seenIDs)
            newlySeenPostIDs.removeAll()
            filteredPostCount = filtered.removedCount
            nextPage = listing.after
            feedCommunityFailures = listing.communityFailures
            loadedFeed = descriptor
            feedState = posts.isEmpty && nextPage == nil ? .empty : .loaded
            feedCache[cacheKey] = FeedCacheEntry(
                posts: posts,
                filteredPostCount: filteredPostCount,
                nextPage: nextPage,
                communityFailures: feedCommunityFailures,
                filterRevision: filterRevision,
                storedAt: .now
            )
        } catch is CancellationError {
            return
        } catch {
            guard feedRequestID == requestID, isCurrentAccount(selectedAccountID, generation: selectedGeneration) else { return }
            let failure = OctonautLoadState.failure(error)
            let keepsWarmContent = hasWarmContent && failure != .loginRequired
            // Warm posts keep their own cursor, so scrolling can still load the next page.
            if !keepsWarmContent { nextPage = nil }
            feedState = keepsWarmContent ? .loaded : failure
        }
    }

    func refreshCommunities(forceRefresh: Bool = false) async {
        if screenshotMode { return }
        if !forceRefresh, let communitiesRefreshTask {
            await communitiesRefreshTask.value
            return
        }

        if forceRefresh {
            communitiesRefreshTask?.cancel()
        }

        let refreshID = UUID()
        communitiesRefreshID = refreshID
        let task = Task { [weak self] in
            guard let self else { return }
            await self.performCommunitiesRefresh(forceRefresh: forceRefresh)
            if self.communitiesRefreshID == refreshID {
                self.communitiesRefreshTask = nil
                self.communitiesRefreshID = nil
            }
        }
        communitiesRefreshTask = task
        await task.value
    }

    private func performCommunitiesRefresh(forceRefresh: Bool) async {
        guard let reddit else {
            communitiesState = communities.isEmpty ? .empty : .loaded
            return
        }
        guard let selectedAccountID = accountID else {
            communities = []
            communitiesState = .empty
            return
        }

        let selectedGeneration = accountGeneration
        let favorites = localFavoriteCommunityNames(accountID: selectedAccountID)
        if communities.isEmpty {
            communities = favorites.sorted().map {
                CommunityCardModel(name: $0, isSubscribed: true, isFavorite: true)
            }
        }

        if !forceRefresh {
            let cached = await SubscribedCommunitiesCache.shared.value(for: selectedAccountID)
            guard !Task.isCancelled,
                  isCurrentAccount(selectedAccountID, generation: selectedGeneration)
            else { return }
            if let cached {
                applyCommunities(cached.communities, favorites: favorites)
                communitiesState = communities.isEmpty ? .empty : .loaded
                if cached.isFresh { return }
            }
        }

        guard !Task.isCancelled,
              isCurrentAccount(selectedAccountID, generation: selectedGeneration)
        else { return }
        communitiesState = .loading
        do {
            var values: [Community] = []
            var after: String?
            var seenCursors = Set<String>()
            repeat {
                let page = try await reddit.subscribedCommunities(after: after, account: selectedAccountID)
                guard !Task.isCancelled,
                    isCurrentAccount(selectedAccountID, generation: selectedGeneration)
                else { return }
                values.append(contentsOf: page.items)
                guard let next = page.after, seenCursors.insert(next).inserted else {
                    after = nil
                    break
                }
                after = next
            } while after != nil

            applyCommunities(values, favorites: favorites)
            await SubscribedCommunitiesCache.shared.store(values, for: selectedAccountID)
            communitiesState = communities.isEmpty ? .empty : .loaded
        } catch is CancellationError {
            return
        } catch {
            guard isCurrentAccount(selectedAccountID, generation: selectedGeneration) else { return }
            communitiesState = .failure(error)
        }
    }

    private func applyCommunities(_ values: [Community], favorites: Set<String>) {
        var seenIDs = Set<String>()
        communities =
            values
            .sorted {
                $0.reference.name.localizedCaseInsensitiveCompare($1.reference.name) == .orderedAscending
            }
            .filter { seenIDs.insert($0.id).inserted }
            .map { community in
                var model = CommunityCardModel(community: community)
                model.isSubscribed = true
                model.isFavorite = favorites.contains(model.id)
                return model
            }
    }

    func refreshInbox() async {
        guard reddit == nil else {
            inbox = []
            inboxState = .empty
            return
        }
        inboxState = .loading
        try? await Task.sleep(for: .milliseconds(240))
        guard !Task.isCancelled else { return }
        inboxState = inbox.isEmpty ? .empty : .loaded
    }

    /// Reads the selected account's unread items for the inbox badge.
    func refreshUnreadCount() async {
        guard !screenshotMode, let authenticated, let selectedAccountID = accountID else { return }
        let requestID = UUID()
        unreadRequestID = requestID
        let selectedGeneration = accountGeneration
        guard let listing = try? await authenticated.fetchUnreadForBadge(accountID: selectedAccountID),
              unreadRequestID == requestID, !Task.isCancelled,
              isCurrentAccount(selectedAccountID, generation: selectedGeneration) else { return }
        unreadInboxIDs = Set(listing.items.filter { !$0.isRead }.map(\.fullname))
    }

    func loadUserProfile(username: String, forceRefresh: Bool = false) async {
        let normalizedUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalizedUsername.isEmpty else {
            userProfileState = .failed("A username is required.")
            return
        }
        let selectedAccountID = accountID
        let selectedGeneration = accountGeneration
        let currentAccountContext = accountContextKey
        let isSameProfile =
            loadedUserProfileUsername.caseInsensitiveCompare(normalizedUsername) == .orderedSame
            && loadedUserProfileAccountContext == currentAccountContext
        loadedUserProfileUsername = normalizedUsername
        loadedUserProfileAccountContext = currentAccountContext

        let cached = forceRefresh ? nil : await UserProfileCache.shared.value(
            for: normalizedUsername, account: selectedAccountID
        )
        guard !Task.isCancelled,
              isCurrentAccount(selectedAccountID, generation: selectedGeneration),
              loadedUserProfileUsername == normalizedUsername else { return }
        if let cached {
            applyUserProfileCache(cached)
            if cached.isFresh { return }
        } else if !isSameProfile || userProfile == nil {
            userProfile = nil
            userProfilePosts.removeAll()
            userProfileComments.removeAll()
            userProfileState = .loading
        }

        guard let reddit else {
            userProfile = UserProfile(
                reference: UserReference(username: normalizedUsername),
                avatarURL: nil,
                createdAt: .now.addingTimeInterval(-6 * 365 * 24 * 60 * 60),
                karma: 60_800,
                about: RichText(plainText: "A fixture profile for offline previews."),
                isBlocked: false,
                isFollowing: false
            )
            userProfilePosts = posts.filter {
                $0.author.caseInsensitiveCompare(normalizedUsername) == .orderedSame
            }
            userProfileComments = []
            userProfileState = .loaded
            return
        }

        let hasCachedContent = userProfile != nil
        if !hasCachedContent { userProfileState = .loading }
        do {
            async let profileRequest = reddit.userProfile(normalizedUsername, account: selectedAccountID)
            async let postsRequest = initialProfilePosts(
                from: reddit, username: normalizedUsername, account: selectedAccountID,
                generation: selectedGeneration, forceRefresh: forceRefresh)
            async let commentsRequest = initialProfileComments(
                from: reddit, username: normalizedUsername, account: selectedAccountID,
                generation: selectedGeneration)
            let (profile, submitted, comments) = try await (profileRequest, postsRequest, commentsRequest)
            guard !Task.isCancelled,
                isCurrentAccount(selectedAccountID, generation: selectedGeneration),
                loadedUserProfileUsername == normalizedUsername
            else { return }
            userProfile = profile
            userProfilePosts = submitted.map(PostCardModel.init).filter { !isBlockedAuthor($0.author) }
            userProfileComments = comments.map(UserCommentCardModel.init).filter { !isBlockedAuthor($0.author) }
            userProfileState = .loaded
            await UserProfileCache.shared.store(
                profile: profile,
                posts: submitted,
                comments: comments,
                for: normalizedUsername,
                account: selectedAccountID
            )
        } catch is CancellationError {
            return
        } catch {
            // A slow failure for a profile the reader has left must not
            // replace the profile now on screen.
            guard isCurrentAccount(selectedAccountID, generation: selectedGeneration),
                  loadedUserProfileUsername == normalizedUsername else { return }
            if !hasCachedContent {
                userProfileState = .failure(error)
            }
        }
    }

    private func initialProfilePosts(
        from reddit: any RedditClient, username: String, account: AccountID?,
        generation: UInt, forceRefresh: Bool
    ) async throws -> [Post] {
        var items: [Post] = []
        var seenIDs = Set<String>()
        var seenCursors = Set<String>()
        var after: String?
        for _ in 0..<5 {
            guard !Task.isCancelled, isCurrentAccount(account, generation: generation),
                  loadedUserProfileUsername == username else { throw CancellationError() }
            let page = try await reddit.listing(
                ListingRequest(
                    feed: FeedDescriptor(destination: .user(username: username, section: .submitted), sort: .new),
                    limit: 50, after: after,
                    accountScope: account.map(AccountScope.account) ?? .anonymous,
                    responseCachePolicy: forceRefresh ? .reloadIgnoringCache : .useCache
                ), account: account)
            for post in page.items where seenIDs.insert(post.fullname).inserted { items.append(post) }
            if items.count >= 50 { break }
            guard let next = page.after, seenCursors.insert(next).inserted else { break }
            after = next
        }
        return Array(items.prefix(50))
    }

    private func initialProfileComments(
        from reddit: any RedditClient, username: String, account: AccountID?, generation: UInt
    ) async throws -> [UserComment] {
        var items: [UserComment] = []
        var seenIDs = Set<String>()
        var seenCursors = Set<String>()
        var after: String?
        for _ in 0..<5 {
            guard !Task.isCancelled, isCurrentAccount(account, generation: generation),
                  loadedUserProfileUsername == username else { throw CancellationError() }
            let page = try await reddit.userComments(username, section: .comments, after: after, account: account)
            for comment in page.items where seenIDs.insert(comment.fullname).inserted { items.append(comment) }
            if items.count >= 50 { break }
            guard let next = page.after, seenCursors.insert(next).inserted else { break }
            after = next
        }
        return Array(items.prefix(50))
    }

    /// Reads one page of a profile section such as Saved or Upvoted. The page
    /// is returned rather than stored: each pushed section screen keeps its own
    /// rows, so opening Upvoted from Saved cannot overwrite what is behind it.
    ///
    /// Feed filters are deliberately not applied. A keyword or blocked-community
    /// rule exists to shape a feed, and silently dropping a post the reader
    /// saved on purpose would be a worse answer than showing it.
    func fetchUserSection(
        _ section: UserSection,
        username: String,
        content: UserSectionContent = .posts,
        after: String? = nil,
        forceRefresh: Bool = false
    ) async throws -> UserSectionPage {
        guard let reddit else { return UserSectionPage() }
        let scope = accountID.map(AccountScope.account) ?? .anonymous
        switch content {
        case .posts:
            let listing = try await reddit.listing(
                ListingRequest(
                    feed: FeedDescriptor(
                        destination: .user(username: username, section: section),
                        sort: .new
                    ),
                    limit: 35,
                    after: after,
                    accountScope: scope,
                    responseCachePolicy: forceRefresh ? .reloadIgnoringCache : .useCache
                ),
                account: accountID
            )
            return UserSectionPage(
                posts: listing.uniqueItems().map(PostCardModel.init),
                nextPage: listing.after == after ? nil : listing.after
            )
        case .comments:
            let listing = try await reddit.userComments(
                username, section: section, after: after, account: accountID)
            return UserSectionPage(
                comments: listing.uniqueItems().map(UserCommentCardModel.init),
                nextPage: listing.after == after ? nil : listing.after
            )
        }
    }

    private func applyUserProfileCache(_ cached: UserProfileCache.Value) {
        userProfile = cached.profile
        userProfilePosts = cached.posts.map(PostCardModel.init).filter { !isBlockedAuthor($0.author) }
        userProfileComments = cached.comments.map(UserCommentCardModel.init).filter { !isBlockedAuthor($0.author) }
        userProfileState = .loaded
    }

    @discardableResult
    func loadPostDetail(
        for post: PostCardModel,
        sort: String = "Best",
        preservingVisibleComments: Bool = false,
        forceRefresh: Bool = false,
        markAsSeen: Bool = false
    ) async -> Bool {
        if screenshotMode {
            detailPost = post
            if markAsSeen { markSeen(postID: post.id, seen: true) }
            if ProcessInfo.processInfo.environment["OCTONAUT_SCREENSHOT"] == "comments-pagination" {
                comments = FixtureData.commentPaginationTree.map { node in
                    switch node {
                    case .comment(let comment): CommentCardModel(comment: comment)
                    case .more(let more): CommentCardModel.more(more, depth: 0)
                    case .deleted(let deleted): CommentCardModel.deleted(deleted, depth: 0)
                    }
                }
            }
            restoreCommentFolds()
            detailState = .loaded
            return true
        }
        let key = DetailCacheKey(postID: post.id, permalink: post.shareURL, sort: sort.lowercased(), accountID: accountID)
        saveVisibleDetail()
        let previouslySeen = posts.first(where: { $0.id == post.id })?.isSeen
            ?? (detailPost?.id == post.id ? detailPost?.isSeen : nil)
        if !forceRefresh, let cached = detailCache[key],
           Date.now.timeIntervalSince(cached.storedAt) < detailCacheFreshness {
            detailRequestID = UUID()
            detailPost = cached.post
            if let previouslySeen { detailPost?.isSeen = previouslySeen }
            if markAsSeen { markSeen(postID: post.id, seen: true) }
            comments = cached.comments
            restoreCommentFolds()
            visibleDetailKey = key
            moreLoadingIDs.removeAll()
            moreFailedIDs.removeAll()
            detailState = .loaded
            return true
        }
        let hasVisibleThread = visibleDetailKey?.postID == post.id
            && visibleDetailKey?.permalink == post.shareURL && detailState == .loaded && !comments.isEmpty
        detailCache.removeValue(forKey: key)
        let requestID = UUID()
        detailRequestID = requestID
        visibleDetailKey = nil
        if !preservingVisibleComments && !hasVisibleThread {
            detailState = .loading
            detailPost = post
            if let previouslySeen { detailPost?.isSeen = previouslySeen }
        }
        if markAsSeen { markSeen(postID: post.id, seen: true) }
        guard let reddit else {
            try? await Task.sleep(for: .milliseconds(180))
            guard detailRequestID == requestID, !Task.isCancelled else { return false }
            detailState = .loaded
            return true
        }
        if !preservingVisibleComments && !hasVisibleThread {
            comments = []
        }

        let selectedAccountID = accountID
        let selectedGeneration = accountGeneration
        do {
            let thread = try await reddit.post(
                post.shareURL,
                sort: CommentSort(rawValue: sort.lowercased()),
                account: selectedAccountID
            )
            guard detailRequestID == requestID, !Task.isCancelled, isCurrentAccount(selectedAccountID, generation: selectedGeneration)
            else { return false }
            var freshPost = PostCardModel(post: thread.post)
            if detailPost?.id == freshPost.id, let isSeen = detailPost?.isSeen {
                freshPost.isSeen = isSeen
            }
            detailPost = freshPost
            // Bring the feed row in line with what Reddit just reported.
            if let index = posts.firstIndex(where: { $0.id == freshPost.id }) {
                posts[index].vote = freshPost.vote
                posts[index].score = freshPost.score
                posts[index].isSaved = freshPost.isSaved
                updateLoadedFeedCache()
            }
            comments = withoutBlockedAuthors(thread.comments.map { node in
                switch node {
                case .comment(let comment): return CommentCardModel(comment: comment)
                case .more(let more): return CommentCardModel.more(more, depth: 0)
                case .deleted(let deleted): return CommentCardModel.deleted(deleted, depth: 0)
                }
            })
            restoreCommentFolds()
            moreFailedIDs.removeAll()
            detailState = .loaded
            visibleDetailKey = key
            detailCache[key] = DetailCacheEntry(post: detailPost ?? post, comments: comments, storedAt: .now)
            trimDetailCache()
            return true
        } catch is CancellationError {
            return false
        } catch {
            guard detailRequestID == requestID, isCurrentAccount(selectedAccountID, generation: selectedGeneration) else { return false }
            if (!preservingVisibleComments && !hasVisibleThread) || OctonautLoadState.failure(error) == .loginRequired {
                detailState = .failure(error)
            }
            return false
        }
    }

    func loadMoreComments(_ commentID: String, for post: PostCardModel, sort: String = "Best") async {
        guard !moreLoadingIDs.contains(commentID) else { return }
        guard let placeholder = comment(withID: commentID, in: comments),
              placeholder.isMoreNode,
              let parentFullname = placeholder.moreParentFullname,
              let continuation = placeholder.moreContinuation else {
            moreFailedIDs.insert(commentID)
            return
        }
        let requestID = detailRequestID
        moreLoadingIDs.insert(commentID)
        moreFailedIDs.remove(commentID)
        defer { if detailRequestID == requestID { moreLoadingIDs.remove(commentID) } }

        guard let reddit else {
            try? await Task.sleep(for: .milliseconds(180))
            guard detailRequestID == requestID else { return }
            moreFailedIDs.insert(commentID)
            return
        }

        let requestedChildIDs: [String]
        let remainingChildIDs: [String]
        if case .children(let ids) = continuation {
            requestedChildIDs = Array(ids.prefix(100))
            remainingChildIDs = Array(ids.dropFirst(requestedChildIDs.count))
        } else {
            requestedChildIDs = []
            remainingChildIDs = []
        }
        let selectedAccountID = accountID
        let selectedGeneration = accountGeneration
        do {
            let nodes = try await reddit.moreComments(
                postFullname: post.fullname,
                parentFullname: parentFullname,
                continuation: requestedChildIDs.isEmpty ? continuation : .children(requestedChildIDs),
                sort: CommentSort(rawValue: sort),
                account: selectedAccountID
            )
            guard detailRequestID == requestID, !Task.isCancelled,
                  isCurrentAccount(selectedAccountID, generation: selectedGeneration) else { return }

            var replacements = withoutBlockedAuthors(nodes.map { node -> CommentCardModel in
                switch node {
                case .comment(let comment):
                    return CommentCardModel(comment: comment, depth: placeholder.depth)
                case .more(let more):
                    return CommentCardModel.more(more, depth: placeholder.depth)
                case .deleted(let deleted):
                    return CommentCardModel.deleted(deleted, depth: placeholder.depth)
                }
            })
            if !remainingChildIDs.isEmpty {
                let remainingCount = max(
                    remainingChildIDs.count,
                    (placeholder.moreCount ?? placeholder.moreChildIDs.count) - requestedChildIDs.count
                )
                replacements.append(
                    .more(
                        MoreCommentsNode(
                            id: "\(commentID)-\(remainingChildIDs[0])",
                            parentFullname: parentFullname,
                            childIDs: remainingChildIDs,
                            count: remainingCount
                        ),
                        depth: placeholder.depth
                    )
                )
            }
            replaceComment(withID: commentID, in: &comments, with: replacements)
            restoreCommentFolds()
            saveVisibleDetail()
        } catch is CancellationError {
            return
        } catch {
            guard detailRequestID == requestID, isCurrentAccount(selectedAccountID, generation: selectedGeneration) else { return }
            moreFailedIDs.insert(commentID)
            if OctonautLoadState.failure(error) == .loginRequired { detailState = .loginRequired }
        }
    }

    private func comment(
        withID id: String,
        in values: [CommentCardModel]
    ) -> CommentCardModel? {
        for value in values {
            if value.id == id { return value }
            if let nested = comment(withID: id, in: value.children) { return nested }
        }
        return nil
    }

    private func saveVisibleDetail() {
        guard let key = visibleDetailKey, let detailPost,
              let existing = detailCache[key],
              Date.now.timeIntervalSince(existing.storedAt) < detailCacheFreshness else { return }
        detailCache[key] = DetailCacheEntry(post: detailPost, comments: comments, storedAt: existing.storedAt)
    }

    private func trimDetailCache() {
        if detailCache.count > detailCacheCapacity {
            for key in detailCache.sorted(by: { $0.value.storedAt < $1.value.storedAt })
                .prefix(detailCache.count - detailCacheCapacity).map(\.key) {
                detailCache.removeValue(forKey: key)
            }
        }
    }

    private func replaceComment(
        withID id: String,
        in values: inout [CommentCardModel],
        with replacements: [CommentCardModel]
    ) {
        for index in values.indices {
            if values[index].id == id {
                values.replaceSubrange(index...index, with: replacements)
                return
            }
            replaceComment(withID: id, in: &values[index].children, with: replacements)
        }
    }

    func galleryPageCursor(for descriptor: FeedDescriptorModel) -> String? {
        guard loadedFeed == descriptor else { return nil }
        return nextPage
    }

    @ObservationIgnored private var pagingRequestID: UUID?

    func loadMorePosts(for descriptor: FeedDescriptorModel = .popular) async {
        if screenshotMode { return }
        let requestID = feedRequestID
        guard feedState == .loaded || feedState == .empty, pagingRequestID != requestID else { return }
        pagingRequestID = requestID
        defer {
            if pagingRequestID == requestID { pagingRequestID = nil }
        }
        guard let reddit else {
            try? await Task.sleep(for: .milliseconds(180))
            guard feedRequestID == requestID, !Task.isCancelled else { return }
            let nextIndex = posts.count
            let copies = posts.prefix(2).map { post in
                PostCardModel(
                    id: "\(post.id)-\(nextIndex)", community: post.community, author: post.author,
                    authorFlair: post.authorFlair, title: post.title, body: post.body,
                    flair: post.flair, score: post.score,
                    comments: post.comments,
                    age: post.age, vote: post.vote, isSaved: post.isSaved, isSeen: post.isSeen,
                    isNSFW: post.isNSFW, isSpoiler: post.isSpoiler, isSticky: post.isSticky,
                    isVideo: post.isVideo, hasMedia: post.hasMedia, mediaTitle: post.mediaTitle,
                    shareURL: post.shareURL, mediaURL: post.mediaURL, thumbnailURL: post.thumbnailURL,
                    mediaKind: post.mediaKind, galleryURLs: post.galleryURLs, audioURL: post.audioURL)
            }
            posts.append(contentsOf: copies)
            return
        }

        guard loadedFeed == descriptor, let nextPage else { return }
        nextPageError = nil
        let selectedAccountID = accountID
        let selectedGeneration = accountGeneration
        do {
            let listing = try await reddit.listing(
                ListingRequest(
                    feed: domainFeed(for: descriptor),
                    limit: 35,
                    after: nextPage,
                    accountScope: selectedAccountID.map(AccountScope.account) ?? .anonymous
                ),
                account: selectedAccountID
            )
            guard feedRequestID == requestID, !Task.isCancelled, loadedFeed == descriptor, isCurrentAccount(selectedAccountID, generation: selectedGeneration)
            else { return }
            let filtered = await applyFilters(to: listing.uniqueItems(excluding: Set(posts.map(\.id))))
            let seenIDs = await loadSeenPostIDs()
            guard feedRequestID == requestID, !Task.isCancelled, loadedFeed == descriptor, self.nextPage == nextPage, isCurrentAccount(selectedAccountID, generation: selectedGeneration)
            else { return }
            let newPosts = cardModels(for: filtered.posts, seenIDs: seenIDs)
            posts.append(contentsOf: newPosts)
            filteredPostCount += filtered.removedCount
            self.nextPage = listing.after == nextPage ? nil : listing.after
            feedCommunityFailures = listing.communityFailures
            feedState = posts.isEmpty && self.nextPage == nil ? .empty : .loaded
            feedCache[feedCacheKey(for: descriptor)] = FeedCacheEntry(
                posts: posts,
                filteredPostCount: filteredPostCount,
                nextPage: self.nextPage,
                communityFailures: feedCommunityFailures,
                filterRevision: Int(settings?.filterRevision ?? 0),
                storedAt: .now
            )
        } catch is CancellationError {
            return
        } catch {
            guard feedRequestID == requestID, isCurrentAccount(selectedAccountID, generation: selectedGeneration) else { return }
            if posts.isEmpty {
                feedState = .failure(error)
            } else {
                nextPageError = error.localizedDescription
            }
        }
    }

    private func loadSeenPostIDs() async -> Set<String> {
        guard let persistence else { return Set(posts.lazy.filter(\.isSeen).map(\.id)) }
        while !Task.isCancelled {
            let revision = seenWriteRevision
            await seenWrite?.value
            let ids = try? await persistence.loadSeenPostIDs()
            guard revision == seenWriteRevision else { continue }
            if let ids { storedSeenPostIDs = Set(ids) }
            var effectiveIDs = storedSeenPostIDs
            for (postID, change) in failedSeenChanges {
                applySeenChange(change, postID: postID, to: &effectiveIDs)
            }
            return effectiveIDs
        }
        return []
    }

    private func applyFilters(to values: [Post]) async -> (posts: [Post], removedCount: Int) {
        let keywordTerms =
            UserDefaults.standard.string(forKey: "filters.keywordTerms")?.split(separator: ",").map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
            }.filter { !$0.isEmpty } ?? []
        let blockedCommunities = Set(
            (UserDefaults.standard.string(forKey: "filters.blockedCommunities") ?? "")
                .split(separator: ",")
                .map { IDNormalization.community(String($0)) }
                .filter { !$0.isEmpty })
        let unblocked = values.filter { post in post.author.map { !isBlockedAuthor($0.username) } ?? true }
        let deterministic = DeterministicPostFilter.apply(
            unblocked,
            configuration: DeterministicFilterConfiguration(
                blockedCommunities: blockedCommunities,
                keywordRules: keywordTerms.isEmpty ? [] : [KeywordFilterRule(terms: keywordTerms)]
            )
        )

        guard UserDefaults.standard.bool(forKey: "filters.semantic.enabled"),
            let semanticFilter,
            case let instruction = UserDefaults.standard.string(forKey: "filters.semantic.instruction")
                ?? SemanticFilterEngine.defaultInstruction,
            !instruction.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return (deterministic.visible, deterministic.removedCount + values.count - unblocked.count)
        }

        let rule = SemanticRule(
            id: "default",
            instruction: instruction,
            revision: Int(settings?.filterRevision ?? 0)
        )
        let decisions = await semanticFilter.classify(posts: deterministic.visible, rule: rule)
        let hiddenIDs = Set(decisions.filter(\.shouldHide).map(\.itemID))
        let visible = deterministic.visible.filter { !hiddenIDs.contains($0.id) }
        return (visible, values.count - visible.count)
    }

    /// Feed rows for decoded posts, with this device's seen marks applied.
    private func cardModels(for values: [Post], seenIDs: Set<String>) -> [PostCardModel] {
        values.map { post in
            var model = PostCardModel(post: post)
            if seenIDs.contains(post.id) { model.isSeen = true }
            return model
        }
    }

    /// Updates the account used by subsequent reads. Callers should refresh
    /// the visible feed or detail after changing it.
    func setAccountID(_ accountID: AccountID?) {
        guard self.accountID != accountID else { return }
        self.accountID = accountID
        accountGeneration &+= 1
        blockedAuthors.removeAll()
        feedCache.removeAll()
        detailCache.removeAll()
        visibleDetailKey = nil
        nextPage = nil
        feedCommunityFailures = []
        loadedFeed = nil
        newlySeenPostIDs.removeAll()
        detailPost = nil
        detailState = .idle
        comments.removeAll()
        inbox.removeAll()
        unreadInboxIDs.removeAll()
        unreadRequestID = UUID()
        inboxState = accountID == nil ? .empty : .idle
        userProfile = nil
        userProfilePosts.removeAll()
        userProfileComments.removeAll()
        userProfileState = .idle
    }

    private func domainFeed(for descriptor: FeedDescriptorModel) -> FeedDescriptor {
        let destination: FeedDestination
        switch descriptor.kind {
        case .home: destination = .home
        case .popular: destination = .popular
        case .all: destination = .all
        case .custom: destination = .combined(descriptor.communities)
        case .community: destination = .community(descriptor.name)
        case .multireddit: destination = .url(URL(string: "https://www.reddit.com")!)
        }
        let sort = effectiveSort(for: descriptor)
        return FeedDescriptor(
            destination: destination,
            sort: sort,
            topTime: sort.acceptsTopTime ? selectedTopTime : nil
        )
    }

    /// The sort a feed actually reads with. A combined feed has no Best route
    /// on Reddit, so Best falls back to Hot there; the sort control reads this
    /// too, so the checkmark never claims a sort the request did not use.
    func effectiveSort(for descriptor: FeedDescriptorModel) -> PostSort {
        descriptor.kind == .custom && selectedSort == .best ? .hot : selectedSort
    }

    /// Reddit only honours a time range on Top and Controversial.
    var effectiveTopTime: TopTime? {
        selectedSort.acceptsTopTime ? selectedTopTime : nil
    }

    /// The account a preference belongs to. Deliberately not
    /// `accountContextKey`, which carries a session generation: that changes
    /// within a run and would orphan every record written before it.
    private var feedPreferenceAccountScope: String {
        accountID?.description ?? "anonymous"
    }

    /// The key a feed's sort is remembered under, or nil when it is not
    /// remembered at all.
    ///
    /// The two settings decide which feeds take part: communities under
    /// "Remember sort per community", multireddits and custom feeds under
    /// "Remember sort per multireddit". Home, Popular and All are shared
    /// listings rather than somewhere the reader keeps a standing
    /// preference, so they are not covered by either.
    private func feedPreferenceKey(for descriptor: FeedDescriptorModel) -> String? {
        guard let settings else { return nil }
        switch descriptor.kind {
        case .community:
            guard settings.rememberSortPerCommunity else { return nil }
            return "community:\(IDNormalization.community(descriptor.name))"
        case .multireddit:
            guard settings.rememberSortPerMultireddit else { return nil }
            return "multireddit:\(IDNormalization.community(descriptor.name))"
        case .custom:
            guard settings.rememberSortPerMultireddit else { return nil }
            return "custom:\(descriptor.customFeedID?.uuidString ?? descriptor.name)"
        case .home, .popular, .all:
            return nil
        }
    }

    /// Whether the reader has asked for sort to be remembered anywhere.
    ///
    /// With both settings off, sort stays what it has always been: one value
    /// that follows the reader between feeds for the session. Turning either
    /// on makes sort a property of the feed, which means a feed with no
    /// record of its own opens at the default rather than inheriting
    /// whatever the last feed was sorted by.
    private var remembersSortAnywhere: Bool {
        (settings?.rememberSortPerCommunity ?? false) || (settings?.rememberSortPerMultireddit ?? false)
    }

    /// `default` asks Reddit for its own order, which the sort control has no
    /// row for. Best is the row it lands on.
    private var defaultSort: PostSort {
        let configured = settings?.defaultPostSort ?? .best
        return configured == .default ? .best : configured
    }

    private func invalidateSortResolutionIfSettingsChanged() {
        let revision = settings?.feedSortPreferenceRevision
        guard sortResolvedSettingsRevision != revision else { return }
        sortResolvedSettingsRevision = revision
        sortResolvedForFeedKey = nil
    }

    /// Applies the sort this feed was last read with, on arrival.
    private func resolveStoredSort(for descriptor: FeedDescriptorModel, requestID: UUID) async {
        invalidateSortResolutionIfSettingsChanged()
        guard remembersSortAnywhere else { return }
        let scope = feedPreferenceAccountScope
        let generation = accountGeneration
        let settingsRevision = settings?.feedSortPreferenceRevision
        let storedKey = feedPreferenceKey(for: descriptor)
        // The latch carries the account, so switching account resolves again
        // instead of leaving the previous reader's sort in place.
        let latchKey = "\(scope)|\(storedKey ?? "shared:\(descriptor.kind.rawValue)")"
        guard sortResolvedForFeedKey != latchKey else { return }

        guard let storedKey else {
            // A feed with no record of its own opens at the default rather
            // than inheriting the last feed's sort.
            sortResolvedForFeedKey = latchKey
            applyDefaultSort()
            return
        }

        let stored: FeedSortPreference?
        do {
            stored = try await persistence?.loadFeedPreference(feedKey: storedKey, accountScope: scope)
        } catch {
            // A read that failed is not the same as a feed with no record, so
            // leave the sort alone and let the next arrival try again.
            return
        }

        // The latch is claimed after the read, not before it: this suspends,
        // and in the meantime the reader can pick a sort or change account.
        guard feedRequestID == requestID, !Task.isCancelled,
              feedPreferenceAccountScope == scope, accountGeneration == generation,
              settings?.feedSortPreferenceRevision == settingsRevision,
              sortResolvedForFeedKey != latchKey else { return }
        sortResolvedForFeedKey = latchKey
        guard let stored else {
            applyDefaultSort()
            return
        }
        selectedSort = stored.sort
        selectedTopTime = stored.topTime ?? selectedTopTime
    }

    private func applyDefaultSort() {
        selectedSort = defaultSort
        selectedTopTime = settings?.defaultTopTime ?? selectedTopTime
    }

    private func rememberSort(for descriptor: FeedDescriptorModel) {
        invalidateSortResolutionIfSettingsChanged()
        guard let key = feedPreferenceKey(for: descriptor), let persistence else { return }
        let scope = feedPreferenceAccountScope
        sortResolvedForFeedKey = "\(scope)|\(key)"
        let preference = FeedSortPreference(
            sort: selectedSort,
            topTime: selectedSort.acceptsTopTime ? selectedTopTime : nil
        )
        Task {
            try? await persistence.saveFeedPreference(preference, feedKey: key, accountScope: scope)
        }
    }

    private func feedCacheKey(for descriptor: FeedDescriptorModel) -> FeedCacheKey {
        let sort = effectiveSort(for: descriptor)
        return FeedCacheKey(
            descriptor: descriptor,
            sort: sort,
            topTime: sort.acceptsTopTime ? selectedTopTime : nil
        )
    }

    /// Applies a sort chosen from the feed control. The visible rows are
    /// dropped first so a list can never show two sorts at once, then the
    /// reload runs through the cache: flipping back to a sort read moments
    /// ago is instant.
    func applySort(_ sort: PostSort, topTime: TopTime? = nil, for descriptor: FeedDescriptorModel) async {
        let resolvedTopTime = topTime ?? selectedTopTime
        guard selectedSort != sort || (sort.acceptsTopTime && selectedTopTime != resolvedTopTime) else { return }
        selectedSort = sort
        selectedTopTime = resolvedTopTime
        rememberSort(for: descriptor)
        posts = []
        nextPage = nil
        filteredPostCount = 0
        loadedFeed = nil
        newlySeenPostIDs.removeAll()
        feedState = .loading
        await refreshPosts(for: descriptor)
    }

    func vote(postID: String, value: Int) {
        if let index = posts.firstIndex(where: { $0.id == postID }) {
            let oldVote = posts[index].vote
            posts[index].vote = value
            posts[index].score += value - oldVote
        }
        if detailPost?.id == postID {
            let oldDetailVote = detailPost?.vote ?? 0
            detailPost?.vote = value
            detailPost?.score += value - oldDetailVote
        }
        updateLoadedFeedCache()
    }

    /// Applies a vote immediately, then sends it for the selected account.
    /// The previous value is restored when Reddit rejects the mutation.
    func performVote(postID: String, value: Int, accountID: AccountID) async throws {
        guard self.accountID == accountID else { return }
        let oldVote: Int
        if let index = posts.firstIndex(where: { $0.id == postID }) {
            oldVote = posts[index].vote
        } else if let detailPost, detailPost.id == postID {
            oldVote = detailPost.vote
        } else {
            return
        }
        let generation = accountGeneration
        let token = beginMutation("vote:\(postID)")
        vote(postID: postID, value: value)
        do {
            let action = RedditAction.vote(
                fullname: IDNormalization.fullname(postID, kind: "t3"), direction: value)
            if let authenticated {
                _ = try await authenticated.perform(action, accountID: accountID)
            } else if let reddit {
                _ = try await reddit.perform(action, account: accountID)
            }
        } catch {
            if isCurrentAccount(accountID, generation: generation), isLatestMutation("vote:\(postID)", token) {
                vote(postID: postID, value: oldVote)
            }
            throw error
        }
    }

    /// Applies a save change immediately, then sends it for the selected
    /// account. The previous value is restored when Reddit rejects it.
    func performSave(postID: String, accountID: AccountID) async throws {
        guard self.accountID == accountID else { return }
        let oldSaved: Bool
        if let index = posts.firstIndex(where: { $0.id == postID }) {
            oldSaved = posts[index].isSaved
        } else if let detailPost, detailPost.id == postID {
            oldSaved = detailPost.isSaved
        } else {
            return
        }
        let generation = accountGeneration
        let token = beginMutation("save:\(postID)")
        // Set both copies explicitly; toggling each one let them drift apart.
        applySavedFlag(!oldSaved, postID: postID)
        do {
            let action = RedditAction.save(
                fullname: IDNormalization.fullname(postID, kind: "t3"), saved: !oldSaved)
            if let authenticated {
                _ = try await authenticated.perform(action, accountID: accountID)
            } else if let reddit {
                _ = try await reddit.perform(action, account: accountID)
            }
        } catch {
            if isCurrentAccount(accountID, generation: generation), isLatestMutation("save:\(postID)", token) {
                applySavedFlag(oldSaved, postID: postID)
            }
            throw error
        }
    }

    func performProfileAction(_ action: RedditAction, username: String, accountID: AccountID) async throws {
        guard self.accountID == accountID, OctonautUserDestination.route(for: username) != nil else {
            throw RedditClientError.authenticationRequired
        }
        switch action {
        case .follow(let target, _), .block(let target, _):
            guard target == username else { throw RedditClientError.invalidURL }
        default:
            throw RedditClientError.invalidURL
        }
        let generation = accountGeneration
        let result: ActionResult
        if let authenticated {
            result = try await authenticated.perform(action, accountID: accountID)
        } else if let reddit {
            result = try await reddit.perform(action, account: accountID)
        } else {
            throw RedditClientError.authenticationRequired
        }
        guard result.succeeded else {
            throw RedditClientError.reddit(errors: [result.message ?? "Reddit could not complete this action."])
        }
        await UserProfileCache.shared.remove(for: accountID)
        if case .block(_, let blocked) = action, isCurrentAccount(accountID, generation: generation) {
            applyBlock(blocked, username: username)
        }
        guard isCurrentAccount(accountID, generation: generation),
              userProfile?.reference.username.caseInsensitiveCompare(username) == .orderedSame else { return }
        switch action {
        case .follow(_, let following): userProfile?.isFollowing = following
        case .block(_, let blocked): userProfile?.isBlocked = blocked
        default: break
        }
    }

    /// Sets the saved flag for a post the visible feed may not hold, such as a
    /// row in the Saved list. `performSave` reads the current value out of the
    /// feed and does nothing when the post is absent, so an explicit target is
    /// needed there.
    func setSaved(_ saved: Bool, postID: String, accountID: AccountID) async throws {
        guard self.accountID == accountID else { return }
        let generation = accountGeneration
        let token = beginMutation("save:\(postID)")
        applySavedFlag(saved, postID: postID)
        do {
            let action = RedditAction.save(
                fullname: IDNormalization.fullname(postID, kind: "t3"), saved: saved)
            if let authenticated {
                _ = try await authenticated.perform(action, accountID: accountID)
            } else if let reddit {
                _ = try await reddit.perform(action, account: accountID)
            }
        } catch {
            if isCurrentAccount(accountID, generation: generation), isLatestMutation("save:\(postID)", token) {
                applySavedFlag(!saved, postID: postID)
            }
            throw error
        }
    }

    func beginDetachedPostAction(_ kind: DetachedPostActionKind, postID: String, accountID: AccountID) -> Bool {
        pendingDetachedPostActions.insert(
            DetachedPostActionKey(accountID: accountID, postID: postID, kind: kind)
        ).inserted
    }

    func endDetachedPostAction(_ kind: DetachedPostActionKind, postID: String, accountID: AccountID) {
        pendingDetachedPostActions.remove(
            DetachedPostActionKey(accountID: accountID, postID: postID, kind: kind)
        )
    }

    /// Sends a vote for a post the visible feed may not hold, such as a search
    /// result or profile row. `performVote` does nothing when the post is
    /// absent, so the caller passes the value to restore if Reddit rejects it.
    func setVote(_ value: Int, previous: Int, postID: String, accountID: AccountID) async throws {
        guard self.accountID == accountID else { return }
        let generation = accountGeneration
        let token = beginMutation("vote:\(postID)")
        vote(postID: postID, value: value)
        do {
            let action = RedditAction.vote(
                fullname: IDNormalization.fullname(postID, kind: "t3"), direction: value)
            if let authenticated {
                _ = try await authenticated.perform(action, accountID: accountID)
            } else if let reddit {
                _ = try await reddit.perform(action, account: accountID)
            }
        } catch {
            if isCurrentAccount(accountID, generation: generation), isLatestMutation("vote:\(postID)", token) {
                vote(postID: postID, value: previous)
            }
            throw error
        }
    }

    private func applySavedFlag(_ saved: Bool, postID: String) {
        if let index = posts.firstIndex(where: { $0.id == postID }) {
            posts[index].isSaved = saved
        }
        if detailPost?.id == postID { detailPost?.isSaved = saved }
        updateLoadedFeedCache()
    }

    /// Toggles the seen state, or sets it when `seen` is given. Also works for
    /// a detail post opened from outside the loaded feed.
    func markSeen(postID: String, seen: Bool? = nil) {
        let index = posts.firstIndex(where: { $0.id == postID })
        let detailSeen = detailPost?.id == postID ? detailPost?.isSeen : nil
        guard let current = index.map({ posts[$0].isSeen }) ?? detailSeen else { return }
        let isSeen = seen ?? !current
        guard isSeen != current else { return }
        if let index {
            if seenVisibilityRevision != settings?.hideSeenPostsRevision {
                newlySeenPostIDs.removeAll()
                seenVisibilityRevision = settings?.hideSeenPostsRevision
            }
            if isSeen, settings?.hidesReadPosts(in: loadedFeed) == true {
                newlySeenPostIDs.insert(postID)
            } else {
                newlySeenPostIDs.remove(postID)
            }
            posts[index].isSeen = isSeen
        }
        if detailPost?.id == postID { detailPost?.isSeen = isSeen }
        for key in Array(feedCache.keys) {
            if let index = feedCache[key]?.posts.firstIndex(where: { $0.id == postID }) {
                feedCache[key]?.posts[index].isSeen = isSeen
            }
        }
        enqueueSeenChanges([postID: SeenChange(isSeen: isSeen, date: .now)])
    }

    private func applySeenChange(_ change: SeenChange, postID: String, to ids: inout Set<String>) {
        if change.isSeen {
            ids.insert(postID)
        } else {
            ids.remove(postID)
        }
    }

    /// A refresh retries failed writes after any newer edits already in the queue.
    private func enqueueSeenChanges(_ changes: [String: SeenChange]? = nil) {
        guard let persistence else { return }
        let previousWrite = seenWrite
        seenWriteRevision &+= 1
        seenWrite = Task {
            await previousWrite?.value
            let changesToSave = changes ?? failedSeenChanges
            for (postID, change) in changesToSave.sorted(by: { $0.value.date < $1.value.date }) {
                do {
                    if change.isSeen {
                        try await persistence.markPostSeen(postID, seenAt: change.date)
                    } else {
                        try await persistence.removePostSeen(postID)
                    }
                    applySeenChange(change, postID: postID, to: &storedSeenPostIDs)
                    failedSeenChanges.removeValue(forKey: postID)
                } catch {
                    failedSeenChanges[postID] = change
                }
            }
        }
    }

    func toggleReadPostVisibility(for feed: FeedDescriptorModel? = nil) {
        guard let settings else { return }
        if let feed, feed.kind == .community {
            settings.setHideReadPosts(!settings.hidesReadPosts(in: feed), community: feed.name)
        } else {
            settings.hideSeenPosts.toggle()
        }
    }

    func markSeenAfterScrollDwell(postID: String, isVisible: () -> Bool) async {
        do {
            try await Task.sleep(for: .milliseconds(750))
        } catch {
            return
        }
        guard !Task.isCancelled, settings?.autoMarkSeenWhileScrolling == true, isVisible() else { return }
        markSeen(postID: postID, seen: true)
    }

    func recordPostViewed() async {
        guard settings?.collectLocalUsageStatistics != false, let persistence else { return }
        try? await persistence.incrementStatistic(.postsViewed, by: 1)
    }

    func recordCommunityVisit(_ community: String) async {
        guard settings?.collectLocalUsageStatistics != false, let persistence else { return }
        try? await persistence.recordCommunityVisit(community)
    }

    func recordFeedScroll(points: Int) async {
        guard points > 0, settings?.collectLocalUsageStatistics != false, let persistence else { return }
        try? await persistence.incrementStatistic(.feedScrollPoints, by: points)
    }

    func toggleFavorite(communityID: String) {
        guard let index = communities.firstIndex(where: { $0.id == communityID }) else { return }
        communities[index].isFavorite.toggle()
        guard let accountID else { return }
        let favorites = communities.filter(\.isFavorite).map(\.id).sorted()
        UserDefaults.standard.set(favorites, forKey: favoriteCommunitiesKey(accountID: accountID))
    }

    func isSubscriptionSaving(communityID: String) -> Bool {
        guard let accountID else { return false }
        return subscriptionsSaving.contains(SubscriptionKey(accountID: accountID, communityID: communityID))
    }

    /// Only one change per account and community can be saved at a time.
    func toggleSubscribe(communityID: String) {
        guard let index = communities.firstIndex(where: { $0.id == communityID }),
              let accountID else { return }
        let key = SubscriptionKey(accountID: accountID, communityID: communityID)
        guard subscriptionsSaving.insert(key).inserted else { return }
        let name = communities[index].name
        let subscribed = !communities[index].isSubscribed
        let generation = accountGeneration
        communities[index].isSubscribed = subscribed
        Task {
            defer { subscriptionsSaving.remove(key) }
            do {
                let action = RedditAction.subscribe(community: name, subscribed: subscribed)
                let result: ActionResult
                if let authenticated {
                    result = try await authenticated.perform(action, accountID: accountID)
                } else if let reddit {
                    result = try await reddit.perform(action, account: accountID)
                } else {
                    throw RedditClientError.authenticationRequired
                }
                guard result.succeeded else {
                    throw RedditClientError.reddit(errors: [result.message ?? "Reddit could not save this change."])
                }
                // Invalidate the account that sent the request, even if the
                // user switched accounts while it was saving.
                await SubscribedCommunitiesCache.shared.remove(for: accountID)
            } catch {
                guard isCurrentAccount(accountID, generation: generation),
                      let index = communities.firstIndex(where: { $0.id == communityID }) else { return }
                communities[index].isSubscribed = !subscribed
            }
        }
    }

    private func updateLoadedFeedCache() {
        guard let loadedFeed else { return }
        let key = feedCacheKey(for: loadedFeed)
        feedCache[key] = FeedCacheEntry(
            posts: posts,
            filteredPostCount: filteredPostCount,
            nextPage: nextPage,
            communityFailures: feedCommunityFailures,
            filterRevision: Int(settings?.filterRevision ?? 0),
            storedAt: feedCache[key]?.storedAt ?? .now
        )
    }

    func markRead(itemID: String) {
        guard let index = inbox.firstIndex(where: { $0.id == itemID }) else { return }
        inbox[index].isUnread = false
    }

    func markAllRead() {
        for index in inbox.indices { inbox[index].isUnread = false }
        unreadInboxIDs.removeAll()
        unreadRequestID = UUID()
    }

    var visibleComments: [CommentCardModel] {
        var result: [CommentCardModel] = []
        func append(_ nodes: [CommentCardModel]) {
            for node in nodes {
                result.append(node)
                if !node.isCollapsed && !node.repliesCollapsed { append(node.children) }
            }
        }
        append(comments)
        return result
    }

    func threadIndex(at id: String?) -> Int {
        guard let id else { return -1 }
        var index = -1
        for node in comments {
            if !node.isMoreNode { index += 1 }
            if node.id == id || comment(withID: id, in: node.children) != nil { return index }
        }
        return -1
    }

    private var foldKey: String? {
        detailPost.map { "\(feedPreferenceAccountScope):\($0.id)" }
    }

    private func restoreCommentFolds() {
        guard let settings, let foldKey else { return }
        let folds = settings.folds(for: foldKey)
        func apply(_ nodes: inout [CommentCardModel]) {
            for index in nodes.indices {
                let fold = folds[nodes[index].id]
                nodes[index].isCollapsed = fold == .thread
                nodes[index].repliesCollapsed = fold == .replies
                if !nodes[index].children.isEmpty { apply(&nodes[index].children) }
            }
        }
        apply(&comments)
    }

    func revealComment(path: [String]) {
        for id in path {
            guard let node = comment(withID: id, in: comments) else { return }
            if node.isCollapsed { toggleComment(id: id) }
            else if node.repliesCollapsed && id != path.last { toggleComment(id: id, repliesOnly: true) }
        }
    }

    func toggleComment(id: String, repliesOnly: Bool = false) {
        guard let node = comment(withID: id, in: comments), !node.isMoreNode else { return }
        let fold: SettingsStore.Fold? = repliesOnly
            ? (node.repliesCollapsed ? nil : .replies)
            : (node.isCollapsed ? nil : .thread)
        var updated = node
        updated.isCollapsed = fold == .thread
        updated.repliesCollapsed = fold == .replies
        replaceComment(withID: id, in: &comments, with: [updated])
        if let foldKey { settings?.setFold(fold, comment: id, key: foldKey) }
        saveVisibleDetail()
    }

    func voteComment(id: String, value: Int) {
        func update(_ values: inout [CommentCardModel]) {
            for index in values.indices {
                if values[index].id == id {
                    let oldVote = values[index].vote
                    values[index].vote = value
                    values[index].score += value - oldVote
                    return
                }
                update(&values[index].children)
            }
        }
        update(&comments)
    }

    func performCommentVote(id: String, value: Int, accountID: AccountID) async throws {
        guard self.accountID == accountID, let oldVote = commentVote(id: id, in: comments) else {
            return
        }
        let generation = accountGeneration
        let token = beginMutation("vote:\(id)")
        voteComment(id: id, value: value)
        do {
            let action = RedditAction.vote(
                fullname: IDNormalization.fullname(id, kind: "t1"), direction: value)
            if let authenticated {
                _ = try await authenticated.perform(action, accountID: accountID)
            } else if let reddit {
                _ = try await reddit.perform(action, account: accountID)
            }
        } catch {
            if isCurrentAccount(accountID, generation: generation), isLatestMutation("vote:\(id)", token) {
                voteComment(id: id, value: oldVote)
            }
            throw error
        }
    }

    private func beginMutation(_ key: String) -> UUID {
        let token = UUID()
        latestMutation[key] = token
        return token
    }

    private func isLatestMutation(_ key: String, _ token: UUID) -> Bool {
        latestMutation[key] == token
    }

    private func commentVote(id: String, in values: [CommentCardModel]) -> Int? {
        for value in values {
            if value.id == id { return value.vote }
            if let nested = commentVote(id: id, in: value.children) { return nested }
        }
        return nil
    }

    private func localFavoriteCommunityNames(accountID: AccountID) -> Set<String> {
        Set(
            (UserDefaults.standard.stringArray(forKey: favoriteCommunitiesKey(accountID: accountID)) ?? [])
                .map(IDNormalization.community))
    }

    private func favoriteCommunitiesKey(accountID: AccountID) -> String {
        "communities.favorites.\(accountID.description)"
    }

    static let preview = OctonautFeatureStore()
}


@MainActor
@Observable
final class BlockedUsersSettingsModel {
    private let reddit: any RedditClient
    private var accountID: AccountID?
    private var context = ""
    private var revision = UUID()
    private(set) var users: [UserReference] = []
    private(set) var isLoading = false
    private(set) var isUpdating = false
    private(set) var errorMessage: String?
    private(set) var needsLogin = false

    init(reddit: any RedditClient) { self.reddit = reddit }

    static func normalizedUsername(_ input: String) -> String? {
        var username = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if username.lowercased().hasPrefix("u/") { username.removeFirst(2) }
        return OctonautUserDestination.route(for: username) == nil ? nil : username
    }

    func load(accountID: AccountID?, context: String) async {
        let changed = self.accountID != accountID || self.context != context
        if !changed && isUpdating { return }
        if changed { users = []; isUpdating = false }
        self.accountID = accountID
        self.context = context
        revision = UUID()
        let request = revision
        errorMessage = nil
        needsLogin = accountID == nil
        guard let accountID else { isLoading = false; return }
        isLoading = true
        defer { if revision == request { isLoading = false } }
        do {
            var collected: [UserReference] = []
            var after: String?
            var cursors = Set<String>()
            repeat {
                let page = try await reddit.blockedUsers(after: after, account: accountID)
                guard revision == request, !Task.isCancelled else { return }
                collected.append(contentsOf: page.items)
                after = page.after
                if let after, !cursors.insert(after).inserted { throw RedditClientError.malformedResponse }
            } while after != nil
            var seen = Set<String>()
            users = collected.filter { seen.insert($0.id).inserted }.sorted { $0.id < $1.id }
        } catch {
            guard revision == request, !Task.isCancelled else { return }
            record(error)
        }
    }

    func setBlocked(_ blocked: Bool, username: String) async -> Bool {
        guard let accountID, !isLoading, !isUpdating,
              let username = Self.normalizedUsername(username) else { return false }
        let request = revision
        isUpdating = true
        errorMessage = nil
        defer { if revision == request { isUpdating = false } }
        do {
            let result = try await reddit.perform(.block(username: username, blocked: blocked), account: accountID)
            guard result.succeeded else {
                throw RedditClientError.reddit(errors: [result.message ?? "Reddit could not update the block list."])
            }
            await UserProfileCache.shared.remove(for: accountID)
            guard revision == request, !Task.isCancelled else { return false }
            users.removeAll { $0.id == username.lowercased() }
            if blocked { users.append(UserReference(username: username)) }
            users.sort { $0.id < $1.id }
            return true
        } catch {
            guard revision == request, !Task.isCancelled else { return false }
            record(error)
            return false
        }
    }

    private func record(_ error: Error) {
        needsLogin = error as? RedditClientError == .authenticationRequired
        errorMessage = error.localizedDescription
    }
}
