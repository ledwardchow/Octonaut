import AppKit
import AVKit
import Photos
import SwiftUI

@MainActor
struct MacFeedListView: View {
    let descriptor: FeedDescriptorModel
    let store: OctonautFeatureStore
    @Binding var selectedPost: PostCardModel?
    let onComposePost: () -> Void
    @Environment(AppDependencies.self) private var dependencies
    @State private var reportTarget: RedditReportTarget?
    @State private var blockTarget: String?
    @State private var actionError: String?

    private var selectedPostID: Binding<String?> {
        Binding(
            get: { selectedPost?.id },
            set: { id in selectedPost = store.visibleFeedPosts.first { $0.id == id } }
        )
    }

    var body: some View {
        Group {
            switch store.feedState {
            case .idle, .loading:
                ProgressView("Loading \(descriptor.macTitle)…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .loginRequired:
                RedditLoginRequiredView()
            case .failed(let message) where store.posts.isEmpty:
                ContentUnavailableView(
                    "Feed unavailable",
                    systemImage: "exclamationmark.triangle",
                    description: Text(message)
                )
            case .empty:
                ContentUnavailableView(
                    "No posts",
                    systemImage: "text.page.slash",
                    description: Text("This feed is empty or its posts were filtered.")
                )
            default:
                List(selection: dependencies.settings.feedLayout == .full ? nil : selectedPostID) {
                    if store.visibleFeedFilteredPostCount > 0 {
                        Label(
                            "\(store.visibleFeedFilteredPostCount) posts hidden by filters",
                            systemImage: "line.3.horizontal.decrease.circle"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }

                    ForEach(store.visibleFeedPosts) { post in
                        Group {
                            if dependencies.settings.feedLayout == .full {
                                MacPostMediaCard(
                                    post: post,
                                    canVote: true,
                                    onVote: { performVote(post, value: $0) }
                                )
                            } else {
                                MacPostRow(
                                    post: post,
                                    canVote: true,
                                    onVote: { performVote(post, value: $0) }
                                )
                            }
                        }
                            .contentShape(Rectangle())
                            .tag(post.id)
                            .overlay(alignment: .leading) {
                                if dependencies.settings.feedLayout == .full,
                                   selectedPost?.id == post.id {
                                    Capsule()
                                        .fill(Color.accentColor)
                                        .frame(width: 3)
                                        .padding(.vertical, 8)
                                        .allowsHitTesting(false)
                                }
                            }
                            .simultaneousGesture(
                                TapGesture().onEnded {
                                    selectedPost = post
                                }
                            )
                            .modifier(MarkPostSeenWhileVisible(post: post, enabled: dependencies.settings.autoMarkSeenWhileScrolling, store: store))
                            .listRowInsets(
                                dependencies.settings.feedLayout == .full
                                    ? EdgeInsets(top: 3, leading: 4, bottom: 3, trailing: 4)
                                    : EdgeInsets(top: 0, leading: 10, bottom: 0, trailing: 10)
                            )
                            .listRowSeparator(.visible)
                            .listRowSeparatorTint(.secondary.opacity(0.22))
                            .contextMenu {
                                CommunityMuteMenu(community: post.community)
                                Button("Report", systemImage: "flag") { if dependencies.accounts.requireLogin() { reportTarget = RedditReportTarget(post: post) } }
                                if OctonautUserDestination.route(for: post.author) != nil {
                                    Button("Block u/\(post.author)", systemImage: "person.crop.circle.badge.xmark") {
                                        if dependencies.accounts.requireLogin() { blockTarget = post.author }
                                    }
                                }
                                Button(post.vote == 1 ? "Remove Upvote" : "Upvote") {
                                    performVote(post, value: post.vote == 1 ? 0 : 1)
                                }

                                Button(post.vote == -1 ? "Remove Downvote" : "Downvote") {
                                    performVote(post, value: post.vote == -1 ? 0 : -1)
                                }
                                Button(post.isSeen ? "Mark Unseen" : "Mark Seen", systemImage: "eye") {
                                    store.markSeen(postID: post.id)
                                }

                                Divider()
                                Button("Open in Browser") { NSWorkspace.shared.open(post.shareURL) }
                                Button("Copy Link") {
                                    NSPasteboard.general.clearContents()
                                    NSPasteboard.general.setString(
                                        post.shareURL.absoluteString,
                                        forType: .string
                                    )
                                }
                            }
                    }

                    if store.feedState == .loaded, store.nextPageError != nil,
                       store.galleryPageCursor(for: descriptor) != nil {
                        VStack(spacing: 6) {
                            Text("Couldn't load more posts").font(.subheadline.weight(.semibold))
                            Text(store.nextPageError ?? "").font(.caption).foregroundStyle(.secondary)
                            Button("Retry") { Task { await store.loadMorePosts(for: descriptor) } }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .listRowSeparator(.hidden)
                    } else if store.feedState == .loaded,
                       let nextPage = store.galleryPageCursor(for: descriptor) {
                        ProgressView("Loading more posts…")
                            .frame(maxWidth: .infinity)
                            .listRowSeparator(.hidden)
                            .task(id: nextPage) {
                                await store.loadMorePosts(for: descriptor)
                            }
                    }
                }
                .listStyle(.plain)
                .contentMargins(.horizontal, 0, for: .scrollContent)
                .safeAreaInset(edge: .top, spacing: 0) {
                    HStack(spacing: 12) {
                        Text(descriptor.macTitle)
                            .font(.headline)
                            .lineLimit(1)
                        Spacer(minLength: 12)
                        Button(action: onComposePost) {
                            Label("New Post", systemImage: "square.and.pencil")
                                .labelStyle(.iconOnly)
                        }
                        .buttonStyle(.borderless)
                        .help("New Post (Command-N)")
                        Button {
                            store.toggleReadPostVisibility(for: descriptor)
                        } label: {
                            Label(
                                dependencies.settings.hidesReadPosts(in: descriptor) ? "Show read posts" : "Hide read posts",
                                systemImage: dependencies.settings.hidesReadPosts(in: descriptor) ? "eye.slash" : "eye"
                            )
                            .labelStyle(.iconOnly)
                        }
                        .buttonStyle(.borderless)
                        .help(dependencies.settings.hidesReadPosts(in: descriptor) ? "Show read posts" : "Hide read posts")
                        feedLayoutPicker
                        Button {
                            Task {
                                await store.refreshPosts(for: descriptor, forceRefresh: true)
                            }
                        } label: {
                            Label("Refresh", systemImage: "arrow.clockwise")
                                .labelStyle(.iconOnly)
                        }
                        .buttonStyle(.borderless)
                        .help("Refresh")
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(.bar)
                    .overlay(alignment: .bottom) { Divider() }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            FeedCommunityFailureNotice(failures: store.feedCommunityFailures) {
                Task { await store.refreshPosts(for: descriptor, forceRefresh: true) }
            }
        }
        .sheet(item: $reportTarget) { ReportContentView(target: $0) }
        .modifier(MacBlockUserConfirmation(username: $blockTarget, store: store))
        .alert(
            "Reddit action failed",
            isPresented: Binding(
                get: { actionError != nil },
                set: { if !$0 { actionError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(actionError ?? "Unknown error")
        }
    }

    private var currentAccountID: AccountID? {
        dependencies.accounts.selectedAccountID
    }

    private func performVote(_ post: PostCardModel, value: Int) {
        guard dependencies.accounts.requireLogin(), let currentAccountID else { return }
        Task {
            do {
                try await store.performVote(
                    postID: post.id,
                    value: value,
                    accountID: currentAccountID
                )
            } catch {
                actionError = error.localizedDescription
            }
        }
    }

    private var feedLayoutPicker: some View {
        Picker("Feed layout", selection: Binding(
            get: { dependencies.settings.feedLayout },
            set: { dependencies.settings.feedLayout = $0 }
        )) {
            Label("Media Cards", systemImage: "rectangle.on.rectangle")
                .labelStyle(.titleAndIcon)
                .tag(FeedLayout.full)
            Label("Compact Rows", systemImage: "list.bullet")
                .labelStyle(.titleAndIcon)
                .tag(FeedLayout.compact)
        }
        .pickerStyle(.menu)
        .fixedSize()
    }
}

private struct MacPostMediaCard: View {
    let post: PostCardModel
    let canVote: Bool
    let onVote: (Int) -> Void
    @Environment(AppDependencies.self) private var dependencies
    @State private var revealsSensitiveMedia = false

    private var shouldBlurMedia: Bool {
        guard !revealsSensitiveMedia else { return false }
        return post.isSensitive(
            blurringNSFW: dependencies.settings.blurNSFWMedia,
            blurringSpoilers: dependencies.settings.blurSpoilers
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: "person.crop.circle.fill")
                    .foregroundStyle(.tertiary)
                Text("r/\(post.community)")
                    .fontWeight(.semibold)
                    .foregroundStyle(.primary)
                Text("•")
                Text(post.age)
                if !post.author.isEmpty {
                    Text("•")
                    Text("u/\(post.author)")
                }
                if post.isSeen {
                    Text("•").accessibilityHidden(true)
                    Image(systemName: "eye").accessibilityLabel("Seen post")
                }
                Spacer(minLength: 8)
                if post.isSticky {
                    Label("Pinned", systemImage: "pin.fill")
                        .foregroundStyle(.green)
                }
                if post.isNSFW {
                    Text("18+")
                        .foregroundStyle(.red)
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .lineLimit(1)

            Text(post.title)
                .font(.headline)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)

            if dependencies.settings.showPostFlair, let flair = post.flair {
                Text(flair.text)
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
            }

            let preview = post.bodyPreview
            if !preview.isEmpty {
                Text(preview)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(post.hasMedia ? 3 : 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }

            if let image = post.firstBodyImage {
                RedditMarkdownView(
                    image: image,
                    hidesMedia: post.isSensitive(
                        blurringNSFW: dependencies.settings.blurNSFWMedia,
                        blurringSpoilers: dependencies.settings.blurSpoilers
                    )
                )
            }

            if post.hasMedia {
                media
            }

            HStack(spacing: 14) {
                MacVoteControls(
                    score: post.score,
                    vote: post.vote,
                    isEnabled: canVote,
                    onVote: onVote
                )
                Label(post.comments.formatted(), systemImage: "bubble.left")
                if post.isSaved {
                    Label("Saved", systemImage: "bookmark.fill")
                        .foregroundStyle(.orange)
                }
                Spacer()
            }
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 9)
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(
            "r/\(post.community), \(post.title), \(post.score) points, \(post.comments) comments"
        )
    }

    @ViewBuilder
    private var media: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(.black.opacity(0.9))

            if let previewURL {
                AsyncImage(url: previewURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFit()
                    case .failure:
                        mediaPlaceholder
                    case .empty:
                        ProgressView()
                            .controlSize(.small)
                    @unknown default:
                        mediaPlaceholder
                    }
                }
                .blur(radius: shouldBlurMedia ? 24 : 0)
            } else {
                mediaPlaceholder
            }

            if post.isVideo && !shouldBlurMedia {
                Image(systemName: "play.fill")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(14)
                    .background(.black.opacity(0.62), in: Circle())
            }

            if post.galleryURLs.count > 1 && !shouldBlurMedia {
                Text("1 / \(post.galleryURLs.count)")
                    .font(.caption.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(.black.opacity(0.62), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .padding(10)
            }

            if shouldBlurMedia {
                Button {
                    revealsSensitiveMedia = true
                } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "eye.slash")
                            .font(.title2)
                        Text(post.isNSFW ? "Sensitive media" : "Spoiler")
                            .font(.caption.weight(.semibold))
                        Text("Click to reveal")
                            .font(.caption2)
                    }
                    .foregroundStyle(.white)
                    .padding(14)
                    .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 180, idealHeight: 280, maxHeight: 420)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .accessibilityLabel("\(post.mediaTitle) for \(post.title)")
    }

    private var mediaPlaceholder: some View {
        VStack(spacing: 8) {
            Image(systemName: post.isVideo ? "play.rectangle" : "photo")
                .font(.largeTitle)
            Text(post.mediaTitle)
                .font(.caption.weight(.medium))
        }
        .foregroundStyle(.white.opacity(0.72))
    }

    private var previewURL: URL? {
        switch post.mediaKind {
        case "image":
            return post.mediaURL ?? post.thumbnailURL
        case "gallery":
            return post.galleryURLs.first ?? post.thumbnailURL
        case "video", "embeddedVideo":
            return post.thumbnailURL
        case "gif":
            return post.thumbnailURL ?? post.mediaURL
        case "link":
            return post.thumbnailURL
        default:
            return nil
        }
    }
}

/// Confirms, then blocks a user on the selected Reddit account (App Store guideline 1.2).
private struct MacBlockUserConfirmation: ViewModifier {
    @Binding var username: String?
    let store: OctonautFeatureStore
    @Environment(AppDependencies.self) private var dependencies
    @State private var blockError: String?

    func body(content: Content) -> some View {
        content
            .confirmationDialog(
                "Block u/\(username ?? "")?",
                isPresented: Binding(get: { username != nil }, set: { if !$0 { username = nil } }),
                titleVisibility: .visible,
                presenting: username
            ) { name in
                Button("Block user", role: .destructive) { block(name) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This blocks the user on your selected Reddit account.")
            }
            .alert(
                "Couldn't block user",
                isPresented: Binding(get: { blockError != nil }, set: { if !$0 { blockError = nil } })
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(blockError ?? "")
            }
    }

    private func block(_ name: String) {
        guard let accountID = dependencies.accounts.selectedAccountID else { return }
        Task {
            do {
                try await store.performProfileAction(.block(username: name, blocked: true), username: name, accountID: accountID)
            } catch {
                blockError = error.localizedDescription
            }
        }
    }
}

/// The detail header image, blurred behind a reveal button when it is NSFW or a spoiler.
private struct MacSensitiveHeaderImage: View {
    let post: PostCardModel
    let url: URL
    @Environment(AppDependencies.self) private var dependencies
    @State private var isRevealed = false

    private var shouldBlur: Bool {
        !isRevealed && post.isSensitive(
            blurringNSFW: dependencies.settings.blurNSFWMedia,
            blurringSpoilers: dependencies.settings.blurSpoilers
        )
    }

    var body: some View {
        AsyncImage(url: url) { image in
            image.resizable().scaledToFit()
        } placeholder: {
            ProgressView()
                .frame(maxWidth: .infinity, minHeight: 180)
        }
        .blur(radius: shouldBlur ? 30 : 0, opaque: true)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay {
            if shouldBlur {
                Button { isRevealed = true } label: {
                    VStack(spacing: 6) {
                        Image(systemName: "eye.slash").font(.title2)
                        Text(post.isNSFW ? "Sensitive media" : "Spoiler")
                            .font(.caption.weight(.semibold))
                        Text("Click to reveal").font(.caption2)
                    }
                    .foregroundStyle(.white)
                    .padding(14)
                    .background(.black.opacity(0.62), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
            }
        }
    }
}

private struct MacPostRow: View {
    let post: PostCardModel
    let canVote: Bool
    let onVote: (Int) -> Void
    @Environment(AppDependencies.self) private var dependencies

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            MacVoteControls(
                score: post.score,
                vote: post.vote,
                axis: .vertical,
                isEnabled: canVote,
                onVote: onVote
            )

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text("r/\(post.community)")
                        .font(.caption.weight(.semibold))
                    Text("•")
                    Text(post.age)
                    if !post.author.isEmpty {
                        Text("• u/\(post.author)")
                    }
                    if post.isSeen {
                        Text("•").accessibilityHidden(true)
                        Image(systemName: "eye").accessibilityLabel("Seen post")
                    }
                }
                .foregroundStyle(.secondary)
                .lineLimit(1)

                Text(post.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(3)

                HStack(spacing: 12) {
                    Label(post.comments.formatted(), systemImage: "bubble.left")
                    if post.isSaved {
                        Label("Saved", systemImage: "bookmark.fill")
                    }
                    if post.isNSFW {
                        Text("NSFW").foregroundStyle(.red)
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer(minLength: 0)

            if let thumbnailURL = post.thumbnailURL {
                AsyncImage(url: thumbnailURL) { image in
                    image.resizable().scaledToFill()
                } placeholder: {
                    Color.secondary.opacity(0.12)
                }
                .frame(width: 72, height: 54)
                .blur(radius: post.isSensitive(
                    blurringNSFW: dependencies.settings.blurNSFWMedia,
                    blurringSpoilers: dependencies.settings.blurSpoilers
                ) ? 14 : 0, opaque: true)
                .clipShape(RoundedRectangle(cornerRadius: 6))
            }
        }
        .padding(.vertical, 7)
        .contentShape(Rectangle())
    }
}

@MainActor
struct MacPostDetailView: View {
    @State private var reading = ReadingTools()
    let post: PostCardModel?
    let store: OctonautFeatureStore
    let accounts: AccountCoordinator
    let onCompose: (MacComposerContext) -> Void
    @Environment(AppDependencies.self) private var dependencies
    @State private var reportTarget: RedditReportTarget?
    @State private var blockTarget: String?
    @State private var actionError: String?
    @State private var isMediaFillingPane = false
    @State private var selectedMediaPage = 0
    @State private var embeddedMediaHeight: CGFloat = 620
    @GestureState private var embeddedMediaHeightDrag: CGFloat = 0

    private var displayedPost: PostCardModel? {
        guard let post else { return nil }
        return store.detailPost?.id == post.id ? store.detailPost : post
    }

    var body: some View {
        if post == nil && store.feedState == .loading {
            ProgressView("Loading feed…")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let displayedPost {
            Group {
                if displayedPost.prefersMediaFirstPresentation && isMediaFillingPane {
                    MacMediaLightboxView(
                        post: displayedPost,
                        page: $selectedMediaPage,
                        fillsPane: true,
                        onTogglePaneFill: toggleMediaPaneFill
                    )
                    .id(displayedPost.id)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    postContent(displayedPost)
                }
            }
            .navigationTitle("r/\(displayedPost.community)")
            .sheet(item: $reportTarget) { ReportContentView(target: $0) }
            .modifier(MacBlockUserConfirmation(username: $blockTarget, store: store))
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack {
                    Spacer()
                    Menu {
                        Button("Search comments", systemImage: "magnifyingglass") { reading.searching = true }
                            .disabled(store.comments.isEmpty)
                        Button("Translate post", systemImage: "translate") { reading.translate(ReadingText.post(displayedPost)) }
                    } label: {
                        Label("Reading tools", systemImage: "text.magnifyingglass").labelStyle(.iconOnly)
                    }
                    .fixedSize().help("Search comments or translate post")
                    ControlGroup {
                        Button {
                            onCompose(
                                .comment(postID: displayedPost.id, postTitle: displayedPost.title)
                            )
                        } label: {
                            Label("Add Comment", systemImage: "bubble.left.and.pencil")
                                .labelStyle(.iconOnly)
                        }
                        .help("Add Comment")

                        Button {
                            vote(displayedPost, value: displayedPost.vote == 1 ? 0 : 1)
                        } label: {
                            Label("Upvote", systemImage: "arrow.up")
                                .labelStyle(.iconOnly)
                        }
                        .foregroundStyle(displayedPost.vote == 1 ? .orange : .secondary)
                        .help(displayedPost.vote == 1 ? "Remove upvote" : "Upvote")

                        Button {
                            vote(displayedPost, value: displayedPost.vote == -1 ? 0 : -1)
                        } label: {
                            Label("Downvote", systemImage: "arrow.down")
                                .labelStyle(.iconOnly)
                        }
                        .foregroundStyle(displayedPost.vote == -1 ? .blue : .secondary)
                        .help(displayedPost.vote == -1 ? "Remove downvote" : "Downvote")

                        Button {
                            save(displayedPost)
                        } label: {
                            Label(
                                displayedPost.isSaved ? "Unsave" : "Save",
                                systemImage: displayedPost.isSaved ? "bookmark.fill" : "bookmark"
                            )
                            .labelStyle(.iconOnly)
                        }
                        .help(displayedPost.isSaved ? "Unsave" : "Save")

                        Button {
                            if dependencies.accounts.requireLogin() { reportTarget = RedditReportTarget(post: displayedPost) }
                        } label: {
                            Label("Report", systemImage: "flag").labelStyle(.iconOnly)
                        }
                        .help("Report content")

                        if OctonautUserDestination.route(for: displayedPost.author) != nil {
                            Button {
                                if dependencies.accounts.requireLogin() { blockTarget = displayedPost.author }
                            } label: {
                                Label("Block u/\(displayedPost.author)", systemImage: "person.crop.circle.badge.xmark")
                                    .labelStyle(.iconOnly)
                            }
                            .help("Block u/\(displayedPost.author)")
                        }

                        ShareLink(item: displayedPost.shareURL) {
                            Label("Share", systemImage: "square.and.arrow.up")
                                .labelStyle(.iconOnly)
                        }
                        .help("Share")

                        Button {
                            NSWorkspace.shared.open(displayedPost.shareURL)
                        } label: {
                            Label("Open in Browser", systemImage: "safari")
                                .labelStyle(.iconOnly)
                        }
                        .help("Open in Browser")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(.bar)
                .overlay(alignment: .bottom) { Divider() }
            }
            .alert(
                "Reddit action failed",
                isPresented: Binding(
                    get: { actionError != nil },
                    set: { if !$0 { actionError = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(actionError ?? "Unknown error")
            }
            .onChange(of: displayedPost.id) { _, _ in
                isMediaFillingPane = false
                selectedMediaPage = 0
                embeddedMediaHeight = 620
            }
        } else {
            ContentUnavailableView(
                "Select a post",
                systemImage: "text.bubble",
                description: Text("Choose a post from the middle column to read it here.")
            )
        }
    }

    private func postContent(_ post: PostCardModel) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                if post.prefersMediaFirstPresentation {
                    VStack(spacing: 0) {
                        MacMediaLightboxView(
                            post: post,
                            page: $selectedMediaPage,
                            fillsPane: false,
                            onTogglePaneFill: toggleMediaPaneFill
                        )
                        .id(post.id)
                        .frame(height: effectiveEmbeddedMediaHeight)

                        mediaResizeHandle
                    }
                    .background(.black)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .id(post.id)
                    if post.firstBodyImage != nil {
                        postBody(post)
                    }
                } else {
                    postHeader(post).id(post.id)
                }

                if case .loading = store.detailState {
                    ProgressView("Loading comments…")
                }

                if case .loginRequired = store.detailState {
                    RedditLoginRequiredView()
                } else if case .failed(let message) = store.detailState {
                    Label(message, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(.red)
                }

                if !store.comments.isEmpty {
                    Divider()
                    HStack {
                        Text("Comments")
                            .font(.title2.weight(.semibold))
                        Spacer()
                        Button("Add Comment", systemImage: "bubble.left.and.pencil") {
                            onCompose(.comment(postID: post.id, postTitle: post.title))
                        }

                    }

                    ForEach(store.visibleComments) { comment in
                        MacCommentRow(
                            comment: comment,
                            postAuthor: post.author,
                            canVote: true,
                            onCollapse: { store.toggleComment(id: comment.id) },
                            onToggleReplies: { store.toggleComment(id: comment.id, repliesOnly: true) },
                            isLoadingMore: store.moreLoadingIDs.contains(comment.id),
                            failedToLoadMore: store.moreFailedIDs.contains(comment.id),
                            onLoadMore: {
                                Task { await store.loadMoreComments(comment.id, for: post) }
                            },
                            onVote: { vote(comment, value: $0) },
                            onReply: {
                                onCompose(.reply(commentID: comment.id, author: comment.author))
                            }
                        )
                        .contextMenu {
                            if !comment.isMoreNode {
                                if !comment.isDeleted, !ReadingText.plain(comment.body).isEmpty {
                                    Button("Translate comment", systemImage: "translate") { reading.translate(ReadingText.plain(comment.body)) }
                                }
                                Button("Report", systemImage: "flag") {
                                    if dependencies.accounts.requireLogin() { reportTarget = RedditReportTarget(commentID: comment.id, post: post) }
                                }
                                if OctonautUserDestination.route(for: comment.author) != nil {
                                    Button("Block u/\(comment.author)", systemImage: "person.crop.circle.badge.xmark") {
                                        if dependencies.accounts.requireLogin() { blockTarget = comment.author }
                                    }
                                }
                            }
                        }
                    }
                } else if store.detailState == .loaded {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("No comments yet")
                            .font(.title3.weight(.semibold))
                        Button("Add the first comment", systemImage: "bubble.left.and.pencil") {
                            onCompose(.comment(postID: post.id, postTitle: post.title))
                        }

                    }
                }
            }
            .scrollTargetLayout()
            .padding(.bottom, store.comments.count > 1 ? 68 : 0)
            .padding(.horizontal, 8)
            .padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .modifier(CommentNavigation(store: store, tools: reading))
        .id(post.id)
    }

    private var effectiveEmbeddedMediaHeight: CGFloat {
        max(320, embeddedMediaHeight + embeddedMediaHeightDrag)
    }

    private var mediaResizeHandle: some View {
        Capsule()
            .fill(.white.opacity(0.48))
            .frame(width: 44, height: 4)
            .frame(maxWidth: .infinity)
            .frame(height: 18)
            .background(.black)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .global)
                    .updating($embeddedMediaHeightDrag) { value, state, _ in
                        state = value.translation.height
                    }
                    .onEnded { value in
                        embeddedMediaHeight = max(
                            320,
                            embeddedMediaHeight + value.translation.height
                        )
                    }
            )
            .accessibilityElement()
            .accessibilityLabel("Resize media lightbox")
            .accessibilityValue("\(Int(effectiveEmbeddedMediaHeight)) points high")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment:
                    embeddedMediaHeight += 80
                case .decrement:
                    embeddedMediaHeight = max(320, embeddedMediaHeight - 80)
                @unknown default:
                    break
                }
            }
    }

    private func toggleMediaPaneFill() {
        withAnimation(.easeInOut(duration: 0.18)) {
            isMediaFillingPane.toggle()
        }
    }

    @ViewBuilder
    private func postHeader(_ post: PostCardModel) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("r/\(post.community) • u/\(post.author) • \(post.age)")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            Text(post.title)
                .font(.largeTitle.weight(.bold))
                .textSelection(.enabled)

            if !post.body.isEmpty {
                postBody(post)
            }

            if post.mediaKind == "image", let mediaURL = post.mediaURL {
                MacSensitiveHeaderImage(post: post, url: mediaURL)
                    .modifier(MacMediaDownloadContextMenu(post: post))
                    .id(post.id)
            } else if let mediaURL = post.mediaURL {
                Link(destination: mediaURL) {
                    Label("Open \(post.mediaTitle.lowercased())", systemImage: "play.rectangle")
                }
                .modifier(MacMediaDownloadContextMenu(post: post))
                .id(post.id)
            }

            HStack(spacing: 16) {
                MacVoteControls(
                    score: post.score,
                    vote: post.vote,
                    isEnabled: true,
                    onVote: { vote(post, value: $0) }
                )
                Label(post.comments.formatted(), systemImage: "bubble.left")
            }
            .font(.subheadline)
            .foregroundStyle(.secondary)
        }
    }

    private var currentAccountID: AccountID? {
        accounts.selectedAccountID
    }

    private func postBody(_ post: PostCardModel) -> some View {
        RedditMarkdownView(
            source: post.body,
            hidesMedia: post.isSensitive(
                blurringNSFW: dependencies.settings.blurNSFWMedia,
                blurringSpoilers: dependencies.settings.blurSpoilers
            ),
            groupsImages: true
        )
        .font(.body)
        .tint(.accentColor)
        .textSelection(.enabled)
        .id(post.id)
    }

    private func vote(_ post: PostCardModel, value: Int) {
        guard dependencies.accounts.requireLogin(), let currentAccountID else { return }
        Task {
            do {
                try await store.performVote(
                    postID: post.id,
                    value: value,
                    accountID: currentAccountID
                )
            } catch {
                actionError = error.localizedDescription
            }
        }
    }

    private func save(_ post: PostCardModel) {
        guard dependencies.accounts.requireLogin(), let currentAccountID else { return }
        Task {
            do {
                try await store.performSave(postID: post.id, accountID: currentAccountID)
            } catch {
                actionError = error.localizedDescription
            }
        }
    }

    private func vote(_ comment: CommentCardModel, value: Int) {
        guard dependencies.accounts.requireLogin(), let currentAccountID else { return }
        Task {
            do {
                try await store.performCommentVote(
                    id: comment.id,
                    value: value,
                    accountID: currentAccountID
                )
            } catch {
                actionError = error.localizedDescription
            }
        }
    }


}

@MainActor
private struct MacMediaLightboxView: View {
    let post: PostCardModel
    @Binding var page: Int
    let fillsPane: Bool
    let onTogglePaneFill: () -> Void
    @Environment(AppDependencies.self) private var dependencies
    @State private var isRevealed = false
    @State private var isSaving = false
    @State private var saveMessage: String?
    @State private var saveError: String?
    @State private var player: AVPlayer?
    @State private var playbackWarning: String?

    private let saver = MacMediaSaver()

    private var shouldBlurMedia: Bool {
        guard !isRevealed else { return false }
        return post.isSensitive(
            blurringNSFW: dependencies.settings.blurNSFWMedia,
            blurringSpoilers: dependencies.settings.blurSpoilers
        )
    }

    private var mediaURLs: [URL] {
        post.galleryURLs.isEmpty ? post.mediaURL.map { [$0] } ?? [] : post.galleryURLs
    }

    private var currentURL: URL? {
        mediaURLs.indices.contains(page) ? mediaURLs[page] : mediaURLs.first
    }

    private var isVideo: Bool {
        post.mediaKind == "video" || post.mediaKind == "gif"
    }

    var body: some View {
        ZStack {
            Color.black

            if let currentURL {
                mediaView(for: currentURL)
                    .id(currentURL)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .blur(radius: shouldBlurMedia ? 24 : 0)
                    .contentShape(Rectangle())
                    .accessibilityAction(named: fillsPane ? "Fit media in post" : "Fill detail pane") {
                        onTogglePaneFill()
                    }
                    .padding(.vertical, fillsPane ? 0 : 52)
                    .padding(.horizontal, fillsPane ? 0 : 12)
                    .zIndex(0)
            } else {
                ContentUnavailableView("Media unavailable", systemImage: "photo.slash")
                    .foregroundStyle(.white)
            }

            if shouldBlurMedia {
                Rectangle()
                    .fill(.ultraThinMaterial)
                    .environment(\.colorScheme, .dark)
                Button {
                    isRevealed = true
                } label: {
                    Label("Show sensitive media", systemImage: "eye.slash")
                        .padding(12)
                        .background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.white)
            }

            VStack(spacing: 0) {
                lightboxHeader
                Spacer()
                lightboxFooter
            }
            .zIndex(2)
        }
        .foregroundStyle(.white)
        .focusable()
        .onMoveCommand { direction in
            switch direction {
            case .left:
                navigate(by: -1)
            case .right:
                navigate(by: 1)
            default:
                break
            }
        }
        .onAppear(perform: keepPageInBounds)
        .onChange(of: mediaURLs) { _, _ in keepPageInBounds() }
        .onChange(of: currentURL, initial: true) { _, newURL in
            player?.pause()
            playbackWarning = nil
            guard isVideo, let newURL else {
                player = nil
                return
            }
            player = AVPlayer(url: RedditVideoPlayback.url(
                for: newURL,
                isGIF: post.mediaKind == "gif"
            ))
        }
        .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.failedToPlayToEndTimeNotification)) { notification in
            guard let item = notification.object as? AVPlayerItem,
                  item === player?.currentItem else { return }
            playbackWarning = RedditVideoPlayback.failureMessage(
                for: notification.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
            )
        }
        .onDisappear {
            player?.pause()
            player = nil
        }
        .alert("Could not save media", isPresented: messageBinding($saveError)) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(saveError ?? "The media could not be saved.")
        }
    }

    @ViewBuilder
    private func mediaView(for url: URL) -> some View {
        if isVideo, let player {
            MacAVPlayerView(
                player: player,
                fillsPane: fillsPane,
                onDoubleClick: onTogglePaneFill
            )
            .overlay(alignment: .topLeading) {
                if let playbackWarning {
                    Text(playbackWarning)
                        .font(.caption)
                        .padding(8)
                        .background(.black.opacity(0.8), in: RoundedRectangle(cornerRadius: 8))
                        .padding(.top, 48)
                        .padding(.horizontal, 12)
                }
            }
        } else if post.mediaKind == "embeddedVideo" {
            VStack(spacing: 14) {
                if let thumbnailURL = post.thumbnailURL {
                    AsyncImage(url: thumbnailURL) { image in
                        if fillsPane {
                            image.resizable().scaledToFill()
                        } else {
                            image.resizable().scaledToFit()
                        }
                    } placeholder: {
                        ProgressView().tint(.white)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .clipped()
                }
                Button("Open video", systemImage: "play.fill") {
                    NSWorkspace.shared.open(url)
                }
                .buttonStyle(.borderedProminent)
            }
            .contentShape(Rectangle())
            .onTapGesture(count: 2, perform: onTogglePaneFill)
        } else {
            MacZoomableImage(
                url: url,
                accessibilityLabel: "Image \(page + 1) of \(mediaURLs.count)",
                onNavigate: navigate(by:)
            )
        }
    }

    private var lightboxHeader: some View {
        HStack(spacing: 12) {
            Text("r/\(post.community)")
                .font(.subheadline.weight(.semibold))
            Spacer()
            if mediaURLs.count > 1 {
                Text("\(page + 1) / \(mediaURLs.count)")
                    .font(.caption.monospacedDigit())
            }
            Button(fillsPane ? "Fit media in post" : "Fill detail pane", systemImage: fillsPane ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") {
                onTogglePaneFill()
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .help(fillsPane ? "Fit media in post" : "Fill detail pane")
            Menu {
                Button("Save all to Photos", systemImage: "photo.stack") {
                    saveAll(to: .photos)
                }
                Button("Save all to Downloads", systemImage: "arrow.down.circle") {
                    saveAll(to: .downloads)
                }
                Button("Save all to...", systemImage: "folder") {
                    chooseFolderAndSave()
                }
            } label: {
                Label {
                    Text(isSaving ? "Saving" : saveMessage != nil ? "Saved" : "Save media")
                } icon: {
                    ZStack {
                        Image(systemName: saveMessage != nil ? "checkmark.circle" : "arrow.down.circle")
                            .opacity(isSaving ? 0 : 1)
                        if isSaving {
                            ProgressView()
                                .controlSize(.small)
                        }
                    }
                }
            }
            .disabled(isSaving || mediaURLs.isEmpty || post.mediaKind == "embeddedVideo")
            .menuIndicator(.hidden)
            .accessibilityValue(isSaving ? "Saving media" : saveMessage ?? "")
        }
        .padding(14)
        .background(LinearGradient(colors: [.black.opacity(0.78), .clear], startPoint: .top, endPoint: .bottom))
    }

    private var lightboxFooter: some View {
        VStack(alignment: .leading, spacing: 10) {
            if mediaURLs.count > 1 {
                HStack(spacing: 8) {
                    Button("Previous", systemImage: "chevron.left") {
                        navigate(by: -1)
                    }
                    .labelStyle(.iconOnly)
                    .disabled(page == 0)

                    ScrollViewReader { proxy in
                        ScrollView(.horizontal) {
                            HStack(spacing: 7) {
                                ForEach(Array(mediaURLs.enumerated()), id: \.offset) { index, url in
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.15)) {
                                            page = index
                                        }
                                    } label: {
                                        AsyncImage(url: url) { image in
                                            image.resizable().scaledToFill()
                                        } placeholder: {
                                            Color.white.opacity(0.12)
                                        }
                                        .frame(width: 58, height: 42)
                                        .clipShape(RoundedRectangle(cornerRadius: 5))
                                        .overlay {
                                            RoundedRectangle(cornerRadius: 5)
                                                .stroke(index == page ? Color.white : .clear, lineWidth: 2)
                                        }
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel("Show image \(index + 1) of \(mediaURLs.count)")
                                    .id(index)
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                        .onChange(of: page) { _, newPage in
                            withAnimation(.easeInOut(duration: 0.15)) {
                                proxy.scrollTo(newPage, anchor: .center)
                            }
                        }
                    }

                    Button("Next", systemImage: "chevron.right") {
                        navigate(by: 1)
                    }
                    .labelStyle(.iconOnly)
                    .disabled(page == mediaURLs.count - 1)
                }
            }

            Text(post.title)
                .font(.headline)
                .lineLimit(2)
            if post.firstBodyImage == nil, !post.body.isEmpty {
                // A line limit stops SwiftUI from handling link clicks, so long captions scroll instead.
                ViewThatFits(in: .vertical) {
                    lightboxCaption
                    ScrollView { lightboxCaption }
                }
                .frame(maxHeight: 64)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.84)], startPoint: .top, endPoint: .bottom))
    }

    private var lightboxCaption: some View {
        RedditMarkdownView(source: post.body)
            .font(.caption)
            .foregroundStyle(.white.opacity(0.78))
            .tint(.accentColor)
    }

    private func navigate(by offset: Int) {
        guard !mediaURLs.isEmpty else { return }
        let newPage = min(max(page + offset, 0), mediaURLs.count - 1)
        guard newPage != page else { return }
        withAnimation(.easeInOut(duration: 0.15)) {
            page = newPage
        }
    }

    private func keepPageInBounds() {
        page = min(max(page, 0), max(mediaURLs.count - 1, 0))
    }

    private func chooseFolderAndSave() {
        Task {
            guard let folder = await MacFolderPicker.chooseFolder() else { return }
            saveAll(to: .folder(folder))
        }
    }

    private func saveAll(to destination: MacMediaSaveDestination) {
        guard !isSaving, !mediaURLs.isEmpty else { return }
        isSaving = true
        saveMessage = nil
        saveError = nil
        Task {
            defer { isSaving = false }
            do {
                saveMessage = try await MacMediaSaveOperation.run(
                    post: post,
                    destination: destination,
                    mediaService: dependencies.media,
                    saver: saver
                )
            } catch is CancellationError {
                return
            } catch {
                saveError = error.localizedDescription
            }
        }
    }

    private func messageBinding(_ value: Binding<String?>) -> Binding<Bool> {
        Binding(
            get: { value.wrappedValue != nil },
            set: { if !$0 { value.wrappedValue = nil } }
        )
    }
}

@MainActor
private struct MacZoomableImage: View {
    let url: URL
    let accessibilityLabel: String
    let onNavigate: (Int) -> Void

    @State private var scale: CGFloat = 1
    @State private var committedScale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @State private var committedOffset: CGSize = .zero

    var body: some View {
        GeometryReader { geometry in
            AsyncImage(url: url) { phase in
                switch phase {
                case .empty:
                    ProgressView().tint(.white)
                case .success(let image):
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .scaleEffect(scale)
                        .offset(offset)
                case .failure:
                    ContentUnavailableView("Image unavailable", systemImage: "photo.slash")
                        .foregroundStyle(.white)
                @unknown default:
                    EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .clipped()
            .gesture(magnification(in: geometry.size))
            .highPriorityGesture(drag(in: geometry.size))
            .onTapGesture(count: 2) {
                withAnimation(.easeInOut(duration: 0.18)) {
                    if scale > 1 {
                        resetZoom()
                    } else {
                        scale = 2
                        committedScale = 2
                    }
                }
            }
            .overlay(alignment: .trailing) {
                VStack(spacing: 6) {
                    Button("Zoom in", systemImage: "plus.magnifyingglass") {
                        changeZoom(by: 0.5, viewportSize: geometry.size)
                    }
                    Button("Zoom out", systemImage: "minus.magnifyingglass") {
                        changeZoom(by: -0.5, viewportSize: geometry.size)
                    }
                    Button("Actual size", systemImage: "1.magnifyingglass") {
                        withAnimation(.easeInOut(duration: 0.18)) { resetZoom() }
                    }
                    .disabled(scale == 1)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.bordered)
                .controlSize(.small)
                .padding(.trailing, 12)
            }
        }
        .accessibilityLabel(accessibilityLabel)
        .accessibilityHint("Pinch or use the zoom controls to zoom. Click and drag to pan. Swipe left or right to change images.")
        .onChange(of: url, initial: true) { _, _ in resetZoom() }
    }

    private func magnification(in viewportSize: CGSize) -> some Gesture {
        MagnificationGesture()
            .onChanged { value in
                scale = min(max(committedScale * value, 1), 8)
                offset = clamped(offset: committedOffset, viewportSize: viewportSize)
            }
            .onEnded { _ in
                committedScale = scale
                if scale == 1 {
                    resetZoom()
                } else {
                    committedOffset = offset
                }
            }
    }

    private func drag(in viewportSize: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { value in
                guard scale > 1 else { return }
                offset = clamped(
                    offset: CGSize(
                        width: committedOffset.width + value.translation.width,
                        height: committedOffset.height + value.translation.height
                    ),
                    viewportSize: viewportSize
                )
            }
            .onEnded { value in
                if scale > 1 {
                    committedOffset = offset
                } else if abs(value.translation.width) > 60,
                          abs(value.translation.width) > abs(value.translation.height) {
                    onNavigate(value.translation.width < 0 ? 1 : -1)
                }
            }
    }

    private func changeZoom(by amount: CGFloat, viewportSize: CGSize) {
        withAnimation(.easeInOut(duration: 0.15)) {
            scale = min(max(scale + amount, 1), 8)
            committedScale = scale
            if scale == 1 {
                resetZoom()
            } else {
                offset = clamped(offset: offset, viewportSize: viewportSize)
                committedOffset = offset
            }
        }
    }

    private func clamped(offset: CGSize, viewportSize: CGSize) -> CGSize {
        let horizontalLimit = viewportSize.width * (scale - 1) / 2
        let verticalLimit = viewportSize.height * (scale - 1) / 2
        return CGSize(
            width: min(max(offset.width, -horizontalLimit), horizontalLimit),
            height: min(max(offset.height, -verticalLimit), verticalLimit)
        )
    }

    private func resetZoom() {
        scale = 1
        committedScale = 1
        offset = .zero
        committedOffset = .zero
    }
}

private enum MacMediaSaveDestination {
    case photos
    case downloads
    case folder(URL)
}

@MainActor
private enum MacMediaSaveOperation {
    static func run(
        post: PostCardModel,
        destination: MacMediaSaveDestination,
        mediaService: any MediaService,
        saver: MacMediaSaver
    ) async throws -> String {
        let mediaURLs = post.galleryURLs.isEmpty
            ? post.mediaURL.map { [$0] } ?? []
            : post.galleryURLs
        guard !mediaURLs.isEmpty else {
            throw MacMediaSaver.SaveError.downloadFailed
        }

        let isVideo = post.mediaKind == "video" || post.mediaKind == "gif"
        var localURLs: [URL] = []
        defer { localURLs.forEach { try? FileManager.default.removeItem(at: $0) } }

        for sourceURL in mediaURLs {
            if isVideo {
                let job = try await mediaService.exportVideo(
                    source: sourceURL,
                    audio: post.audioURL,
                    cleanupDate: .now.addingTimeInterval(24 * 60 * 60)
                )
                guard let outputURL = job.outputURL else {
                    throw MacMediaSaver.SaveError.downloadFailed
                }
                localURLs.append(outputURL)
            } else {
                localURLs.append(try await saver.download(sourceURL))
            }
        }

        let destinationName: String
        switch destination {
        case .photos:
            try await saver.addToPhotos(localURLs, isVideo: isVideo)
            destinationName = "Photos"
        case .downloads:
            let folder = try await saver.downloadsDirectory()
            try await saver.copy(localURLs, to: folder, postID: post.id)
            destinationName = "Downloads"
        case .folder(let folder):
            let hasAccess = folder.startAccessingSecurityScopedResource()
            defer { if hasAccess { folder.stopAccessingSecurityScopedResource() } }
            try await saver.copy(localURLs, to: folder, postID: post.id)
            destinationName = folder.lastPathComponent
        }

        let count = localURLs.count
        return "Saved \(count) \(count == 1 ? "item" : "items") to \(destinationName)."
    }
}

@MainActor
private struct MacMediaDownloadContextMenu: ViewModifier {
    let post: PostCardModel
    @Environment(AppDependencies.self) private var dependencies
    @State private var isSaving = false
    @State private var saveMessage: String?
    @State private var saveError: String?

    private let saver = MacMediaSaver()

    private var canDownload: Bool {
        ["image", "gallery", "video", "gif"].contains(post.mediaKind)
            && (post.mediaURL != nil || !post.galleryURLs.isEmpty)
    }

    @ViewBuilder
    func body(content: Content) -> some View {
        if canDownload {
            content
                .contextMenu {
                    Button("Save all to Photos", systemImage: "photo.stack") {
                        saveAll(to: .photos)
                    }
                    Button("Save all to Downloads", systemImage: "arrow.down.circle") {
                        saveAll(to: .downloads)
                    }
                    Button("Save all to...", systemImage: "folder") {
                        chooseFolderAndSave()
                    }
                }
                .overlay(alignment: .topTrailing) {
                    if isSaving || saveMessage != nil {
                        ZStack {
                            Image(systemName: "checkmark.circle")
                                .opacity(isSaving ? 0 : 1)
                            if isSaving {
                                ProgressView()
                                    .controlSize(.small)
                            }
                        }
                        .padding(8)
                        .background(.regularMaterial, in: Circle())
                        .padding(8)
                        .allowsHitTesting(false)
                        .accessibilityLabel(isSaving ? "Saving media" : saveMessage ?? "Saved")
                    }
                }
                .alert("Could not save media", isPresented: messageBinding($saveError)) {
                    Button("OK", role: .cancel) {}
                } message: {
                    Text(saveError ?? "The media could not be saved.")
                }
        } else {
            content
        }
    }

    private func chooseFolderAndSave() {
        Task {
            guard let folder = await MacFolderPicker.chooseFolder() else { return }
            saveAll(to: .folder(folder))
        }
    }

    private func saveAll(to destination: MacMediaSaveDestination) {
        guard !isSaving, canDownload else { return }
        isSaving = true
        saveMessage = nil
        saveError = nil
        Task {
            defer { isSaving = false }
            do {
                saveMessage = try await MacMediaSaveOperation.run(
                    post: post,
                    destination: destination,
                    mediaService: dependencies.media,
                    saver: saver
                )
            } catch is CancellationError {
                return
            } catch {
                saveError = error.localizedDescription
            }
        }
    }

    private func messageBinding(_ value: Binding<String?>) -> Binding<Bool> {
        Binding(
            get: { value.wrappedValue != nil },
            set: { if !$0 { value.wrappedValue = nil } }
        )
    }
}

@MainActor
private struct MacAVPlayerView: NSViewRepresentable {
    let player: AVPlayer
    let fillsPane: Bool
    let onDoubleClick: () -> Void

    func makeNSView(context: Context) -> DoubleClickAVPlayerView {
        let playerView = DoubleClickAVPlayerView()
        playerView.controlsStyle = .floating
        playerView.showsFullScreenToggleButton = true
        playerView.player = player
        playerView.onDoubleClick = onDoubleClick
        playerView.videoGravity = fillsPane ? .resizeAspectFill : .resizeAspect
        return playerView
    }

    func updateNSView(_ playerView: DoubleClickAVPlayerView, context: Context) {
        if playerView.player !== player {
            playerView.player = player
        }
        playerView.onDoubleClick = onDoubleClick
        playerView.videoGravity = fillsPane ? .resizeAspectFill : .resizeAspect
    }
}

@MainActor
private final class DoubleClickAVPlayerView: AVPlayerView {
    var onDoubleClick: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        guard event.clickCount == 2 else {
            super.mouseDown(with: event)
            return
        }
        onDoubleClick?()
    }
}

@MainActor
private enum MacFolderPicker {
    static func chooseFolder() async -> URL? {
        await withCheckedContinuation { continuation in
            let panel = NSOpenPanel()
            panel.title = "Choose a folder for the media"
            panel.prompt = "Save Here"
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = false
            panel.canCreateDirectories = true

            let completion: (NSApplication.ModalResponse) -> Void = { response in
                continuation.resume(returning: response == .OK ? panel.url : nil)
            }
            if let window = NSApp.keyWindow {
                panel.beginSheetModal(for: window, completionHandler: completion)
            } else {
                panel.begin(completionHandler: completion)
            }
        }
    }
}

private actor MacMediaSaver {
    enum SaveError: LocalizedError {
        case downloadFailed
        case photoAccessDenied
        case downloadsUnavailable

        var errorDescription: String? {
            switch self {
            case .downloadFailed:
                return "The media could not be downloaded."
            case .photoAccessDenied:
                return "Allow Octonaut to add media to Photos in System Settings, then try again."
            case .downloadsUnavailable:
                return "The Downloads folder is unavailable."
            }
        }
    }

    func download(_ sourceURL: URL) async throws -> URL {
        let request = try MediaDownloadTransport.request(for: sourceURL)
        let (temporaryURL, response) = try await URLSession.shared.download(for: request)
        try MediaDownloadTransport.validate(response)
        let fileExtension = MediaDownloadTransport.fileExtension(for: sourceURL, response: response)
        let outputURL = FileManager.default.temporaryDirectory
            .appending(path: "Octonaut-\(UUID().uuidString)")
            .appendingPathExtension(fileExtension.isEmpty ? "jpg" : fileExtension)
        try FileManager.default.moveItem(at: temporaryURL, to: outputURL)
        return outputURL
    }

    func addToPhotos(_ localURLs: [URL], isVideo: Bool) async throws {
        let authorization = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard authorization == .authorized || authorization == .limited else {
            throw SaveError.photoAccessDenied
        }
        try await PHPhotoLibrary.shared().performChanges {
            for localURL in localURLs {
                let request = PHAssetCreationRequest.forAsset()
                request.addResource(with: isVideo ? .video : .photo, fileURL: localURL, options: nil)
            }
        }
    }

    func downloadsDirectory() throws -> URL {
        guard let directory = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first else {
            throw SaveError.downloadsUnavailable
        }
        return directory
    }

    func copy(_ localURLs: [URL], to folder: URL, postID: String) throws {
        let fileManager = FileManager.default
        for (index, localURL) in localURLs.enumerated() {
            let suffix = localURLs.count > 1 ? "-\(index + 1)" : ""
            let fileExtension = localURL.pathExtension.isEmpty ? "jpg" : localURL.pathExtension
            let baseName = "Octonaut-\(postID)\(suffix)"
            var destination = folder.appending(path: baseName).appendingPathExtension(fileExtension)
            var copyNumber = 2
            while fileManager.fileExists(atPath: destination.path) {
                destination = folder.appending(path: "\(baseName)-\(copyNumber)").appendingPathExtension(fileExtension)
                copyNumber += 1
            }
            try fileManager.copyItem(at: localURL, to: destination)
        }
    }
}

private struct MacCommentRow: View {
    let comment: CommentCardModel
    let postAuthor: String
    let canVote: Bool
    let onCollapse: () -> Void
    let onToggleReplies: () -> Void
    let isLoadingMore: Bool
    let failedToLoadMore: Bool
    let onLoadMore: () -> Void
    let onVote: (Int) -> Void
    let onReply: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            if comment.depth > 0 {
                Rectangle()
                    .fill(Color.secondary.opacity(0.25))
                    .frame(width: 2)
                    .padding(.leading, CGFloat(min(comment.depth, 6)) * 10)
            }

            VStack(alignment: .leading, spacing: 5) {
                if comment.isMoreNode {
                    if isLoadingMore {
                        ProgressView().controlSize(.small)
                    } else {
                        Button(failedToLoadMore ? "Retry loading replies" : "Load more replies", action: onLoadMore)
                            .font(.caption.weight(.semibold))
                            .disabled(comment.moreChildIDs.isEmpty && !comment.hasCommentPage)
                    }
                } else {
                    HStack(spacing: 6) {
                        Button(comment.isCollapsed ? "Expand comment" : "Collapse comment",
                               systemImage: comment.isCollapsed ? "chevron.right" : "chevron.down", action: onCollapse)
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                        Text("u/\(comment.author)")
                        if comment.isOriginalPoster(postAuthor: postAuthor) {
                            Text("OP")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(Color.accentColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                        }
                        Text("• \(comment.age)")
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(comment.isModerator ? .green : .secondary)
                }
                if !comment.isMoreNode && !comment.isCollapsed {
                    if !comment.children.isEmpty {
                        Button(comment.repliesCollapsed ? "Show replies" : "Collapse replies", action: onToggleReplies)
                            .font(.caption).buttonStyle(.link)
                    }
                    RedditMarkdownView(source: comment.body)
                        .tint(.accentColor)
                        .textSelection(.enabled)
                    MacVoteControls(
                        score: comment.score,
                        vote: comment.vote,
                        isEnabled: canVote,
                        onVote: onVote
                    )
                    Button("Reply", systemImage: "arrowshape.turn.up.left", action: onReply)
                        .buttonStyle(.borderless)
                        .font(.caption)
                        .disabled(!canVote)
                }
            }
        }
        .padding(.vertical, 6)
    }
}

private struct MacVoteControls: View {
    enum Axis {
        case horizontal
        case vertical
    }

    let score: Int
    let vote: Int
    var axis: Axis = .horizontal
    let isEnabled: Bool
    let onVote: (Int) -> Void

    var body: some View {
        Group {
            if axis == .vertical {
                VStack(spacing: 1) { controls }
                    .frame(width: 42)
            } else {
                HStack(spacing: 4) { controls }
            }
        }
        .font(.caption)
        .buttonStyle(.borderless)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var controls: some View {
        Button {
            onVote(vote == 1 ? 0 : 1)
        } label: {
            Image(systemName: "arrow.up")
                .frame(width: 18, height: 18)
        }
        .foregroundStyle(vote == 1 ? .orange : .secondary)
        .disabled(!isEnabled)
        .help(vote == 1 ? "Remove upvote" : "Upvote")
        .accessibilityLabel(vote == 1 ? "Remove upvote" : "Upvote")

        Text(score.formatted())
            .font(.caption.monospacedDigit().weight(.semibold))
            .foregroundStyle(vote == 1 ? .orange : vote == -1 ? .blue : .secondary)
            .fixedSize()

        Button {
            onVote(vote == -1 ? 0 : -1)
        } label: {
            Image(systemName: "arrow.down")
                .frame(width: 18, height: 18)
        }
        .foregroundStyle(vote == -1 ? .blue : .secondary)
        .disabled(!isEnabled)
        .help(vote == -1 ? "Remove downvote" : "Downvote")
        .accessibilityLabel(vote == -1 ? "Remove downvote" : "Downvote")
    }
}
