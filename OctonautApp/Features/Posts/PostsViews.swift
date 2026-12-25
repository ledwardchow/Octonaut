import SwiftUI

@MainActor
struct PostsRootView: View {
    let store: OctonautFeatureStore
    let router: OctonautFeatureRouter
    var onSelectFeed: ((FeedDescriptorModel) -> Void)? = nil
    var selectedFeed: FeedDescriptorModel? = nil
    var usesDuoSidebar = false
    @Environment(AppDependencies.self) private var dependencies
    @State private var communityQuery = ""
    @State private var editingFeed: CustomFeed?
    @State private var feedToDelete: CustomFeed?
    @AppStorage("posts.sections.feeds.expanded") private var feedsExpanded = true
    @AppStorage("posts.sections.favorites.expanded") private var favoritesExpanded = true
    @AppStorage("posts.sections.communities.expanded") private var communitiesExpanded = true

    private var filteredCommunities: [CommunityCardModel] {
        guard !communityQuery.isEmpty else { return store.communities }
        return store.communities.filter { $0.name.localizedStandardContains(communityQuery) }
    }

    var body: some View {
        Group {
            if usesDuoSidebar {
                VStack(spacing: 0) {
                    CommunitySearchField(text: $communityQuery, isPresented: DuoLayout.mode(for: router.path) == .browsing)
                        .frame(height: 44)
                        .padding(16)
                    communityList
                        .scrollDismissesKeyboard(.interactively)
                }
                .overlay(alignment: .bottomTrailing) {
                    addMenu
                        .frame(width: 44, height: 44)
                        .glassEffect(.regular, in: Circle())
                        .padding(16)
                        .accessibilityIdentifier("duo-community-add")
                }
                .toolbar(.hidden, for: .navigationBar)
                .ignoresSafeArea(.container, edges: [.horizontal, .bottom])
            } else {
                communityList
                    .navigationTitle(UIDevice.current.userInterfaceIdiom == .pad ? "Posts" : "")
                    .searchable(text: $communityQuery, placement: .navigationBarDrawer(displayMode: .always), prompt: "Find a community")
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) { addMenu }
                    }
            }
        }
        .onChange(of: dependencies.accounts.selectionGeneration) { _, _ in editingFeed = nil }
        .confirmationDialog(
            "Delete \"\(feedToDelete?.name ?? "")\"?",
            isPresented: Binding(get: { feedToDelete != nil }, set: { if !$0 { feedToDelete = nil } }),
            titleVisibility: .visible,
            presenting: feedToDelete
        ) { feed in
            Button("Delete Feed", role: .destructive) { deleteFeed(feed) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This also removes it from your other devices through iCloud.")
        }
        .sheet(item: $editingFeed) { feed in
            CustomFeedEditorView(feed: feed, communities: store.communities) { saved in
                if let index = dependencies.settings.customFeeds.firstIndex(where: { $0.id == saved.id }) {
                    dependencies.settings.customFeeds[index] = saved
                } else {
                    dependencies.settings.customFeeds.append(saved)
                }
                feedsExpanded = true
                if let onSelectFeed { onSelectFeed(saved.descriptor) }
                else {
                    store.clearVisibleFeed()
                    router.push(.feed(saved.descriptor))
                }
            }
        }
        .sheet(item: Binding(get: { router.presentedSheet }, set: { router.presentedSheet = $0 })) { sheet in
            switch sheet {
            case .composer(let kind, let community): ComposerView(kind: kind, store: store, community: community ?? "")
            case .quickCommunitySearch: QuickCommunitySearchView(store: store, router: router, onSelectFeed: onSelectFeed)
            case .quickAccountSwitcher: QuickAccountSwitcherView(store: store)
            }
        }
    }

    private var communityList: some View {
        List {
            Section {
                if feedsExpanded {
                    feedLink(.home, title: "Home", systemImage: "house.fill")
                    feedLink(.popular, title: "Popular", systemImage: "flame.fill")
                    feedLink(.all, title: "All", systemImage: "globe")
                    ForEach(dependencies.settings.customFeeds) { feed in
                        feedLink(feed.descriptor, title: feed.name, systemImage: "rectangle.stack")
                            .contextMenu {
                                Button("Edit Feed", systemImage: "pencil") { editingFeed = feed }
                                Button("Delete Feed", systemImage: "trash", role: .destructive) { feedToDelete = feed }
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button("Delete", role: .destructive) { feedToDelete = feed }
                                Button("Edit") { editingFeed = feed }.tint(.orange)
                            }
                    }
                    Button {
                        editingFeed = CustomFeed(name: "", communities: [])
                    } label: {
                        Label("New Custom Feed", systemImage: "plus")
                    }
                }
            } header: {
                collapsibleHeader("Feeds", count: 3 + dependencies.settings.customFeeds.count, systemImage: "rectangle.stack", isExpanded: $feedsExpanded)
            }

            Section {
                if favoritesExpanded {
                    let favorites = filteredCommunities.filter(\.isFavorite)
                    if favorites.isEmpty {
                        Text(dependencies.accounts.selectedAccount == nil ? "Sign in to load account favorites." : "Tap a star beside a community to add it here.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .wideInterfaceEdgeToEdgeListSeparator(insets: EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
                    } else {
                        ForEach(favorites) { community in
                            communityLink(community)
                        }
                    }
                }
            } header: {
                collapsibleHeader("Favorites", count: filteredCommunities.filter(\.isFavorite).count, systemImage: "star.fill", isExpanded: $favoritesExpanded)
            }

            Section {
                if communitiesExpanded {
                    communitiesContent
                }
            } header: {
                collapsibleHeader("Communities", count: filteredCommunities.filter { !$0.isFavorite }.count, systemImage: "person.3.fill", isExpanded: $communitiesExpanded)
            }
        }
        .listStyle(.plain)
        .contentMargins(.top, 0, for: .scrollContent)
        .refreshable { await store.refreshCommunities(forceRefresh: true) }
        .task(id: store.accountContextKey) { await store.refreshCommunities() }
    }

    private var addMenu: some View {
        Menu {
            Button("New Custom Feed", systemImage: "rectangle.stack.badge.plus") { editingFeed = CustomFeed(name: "", communities: []) }
            Button { router.presentedSheet = .composer(.post, community: nil) } label: { Label("New Post", systemImage: "square.and.pencil") }
        } label: {
            Image(systemName: "plus")
                .frame(width: usesDuoSidebar ? 44 : nil, height: usesDuoSidebar ? 44 : nil)
        }
        .accessibilityLabel("Add")
    }

    @ViewBuilder
    private var communitiesContent: some View {
        switch store.communitiesState {
        case .loading where store.communities.isEmpty:
            HStack(spacing: 10) {
                ProgressView()
                Text("Loading subscriptions…").foregroundStyle(.secondary)
            }
            .wideInterfaceEdgeToEdgeListSeparator(insets: EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
        case .loginRequired:
            RedditLoginRequiredView()
        case .failed(let message) where store.communities.isEmpty:
            VStack(alignment: .leading, spacing: 6) {
                Label("Communities could not be loaded", systemImage: "exclamationmark.triangle")
                Text(message).font(.caption).foregroundStyle(.secondary)
                Button("Try Again") { Task { await store.refreshCommunities() } }
            }
            .wideInterfaceEdgeToEdgeListSeparator(insets: EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
        default:
            let values = filteredCommunities.filter { !$0.isFavorite }
            if values.isEmpty {
                Text(dependencies.accounts.selectedAccount == nil ? "Sign in to load your Reddit subscriptions." : "No subscribed communities found.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .wideInterfaceEdgeToEdgeListSeparator(insets: EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            } else {
                ForEach(values) { community in
                    communityLink(community)
                }
            }
            if case .failed(let message) = store.communitiesState {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .wideInterfaceEdgeToEdgeListSeparator(insets: EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            }
        }
    }

    private func collapsibleHeader(_ title: String, count: Int, systemImage: String, isExpanded: Binding<Bool>) -> some View {
        Button {
            withAnimation(.snappy(duration: 0.2)) {
                isExpanded.wrappedValue.toggle()
            }
        } label: {
            HStack(spacing: 8) {
                Label(title, systemImage: systemImage)
                Spacer()
                Text(count.formatted())
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Image(systemName: isExpanded.wrappedValue ? "chevron.down" : "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 14, height: 20, alignment: .center)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title), \(count)")
        .accessibilityValue(isExpanded.wrappedValue ? "Expanded" : "Collapsed")
    }

    @ViewBuilder
    private func communityLink(_ community: CommunityCardModel) -> some View {
        let row = OctonautCommunityRow(
            community: community,
            onFavorite: { store.toggleFavorite(communityID: community.id) },
            onSubscribe: { if dependencies.accounts.requireLogin() { store.toggleSubscribe(communityID: community.id) } },
            isSubscriptionSaving: store.isSubscriptionSaving(communityID: community.id)
        )
        Group {
            if let onSelectFeed {
                Button {
                    onSelectFeed(FeedDescriptorModel(kind: .community, name: community.name))
                } label: {
                    row
                }
                .buttonStyle(.plain)
            } else {
                NavigationLink(value: FeatureRoute.community(community.name)) {
                    row
                }
            }
        }
        .listRowBackground(isSelected(FeedDescriptorModel(kind: .community, name: community.name)) ? Color.accentColor.opacity(0.12) : Color.clear)
        // Keep the system disclosure indicator on the same trailing line as
        // the section controls while the row content still spans the width.
        .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 14))
        .wideInterfaceEdgeToEdgeListSeparator(insets: EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 14))
    }

    @ViewBuilder
    private func feedLink(_ descriptor: FeedDescriptorModel, title: String, systemImage: String) -> some View {
        Group {
            if let onSelectFeed {
                Button {
                    onSelectFeed(descriptor)
                } label: {
                    Label(title, systemImage: systemImage)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                NavigationLink(value: FeatureRoute.feed(descriptor)) {
                    Label(title, systemImage: systemImage)
                }
            }
        }
        .listRowBackground(isSelected(descriptor) ? Color.accentColor.opacity(0.12) : Color.clear)
        .wideInterfaceEdgeToEdgeListSeparator(insets: EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
    }

    private func deleteFeed(_ feed: CustomFeed) {
        dependencies.settings.customFeeds.removeAll { $0.id == feed.id }
        if selectedFeed?.customFeedID == feed.id { onSelectFeed?(.home) }
    }

    private func isSelected(_ descriptor: FeedDescriptorModel) -> Bool {
        guard onSelectFeed != nil, let selectedFeed else { return false }
        if descriptor.kind == .custom { return selectedFeed.customFeedID == descriptor.customFeedID }
        return selectedFeed.kind == descriptor.kind
            && selectedFeed.name.caseInsensitiveCompare(descriptor.name) == .orderedSame
    }
}

private extension View {
    @ViewBuilder
    func wideInterfaceEdgeToEdgeListSeparator(insets: EdgeInsets) -> some View {
        modifier(WideInterfaceListSeparatorModifier(insets: insets))
    }
}

private struct WideInterfaceListSeparatorModifier: ViewModifier {
    let insets: EdgeInsets
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    @ViewBuilder
    func body(content: Content) -> some View {
        if OctonautAdaptiveLayout.usesWideInterface(horizontalSizeClass: horizontalSizeClass) {
            content
                .alignmentGuide(.listRowSeparatorLeading) { dimensions in
                    dimensions[.leading] - insets.leading
                }
                .alignmentGuide(.listRowSeparatorTrailing) { dimensions in
                    dimensions[.trailing] + insets.trailing
                }
        } else {
            content
        }
    }
}

@MainActor
struct FeedView: View {
    let descriptor: FeedDescriptorModel
    let store: OctonautFeatureStore
    let router: OctonautFeatureRouter
    var onSelectPost: ((PostCardModel) -> Void)? = nil
    var onShowCommunities: (() -> Void)? = nil
    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.octonautRootHeight) private var rootHeight
    @State private var showingLogin = false
    @State private var selectedMediaPost: PostCardModel?
    @State private var selectedMediaPage = 0
    @State private var crosspostPost: PostCardModel?
    @State private var pendingScrollPoints: CGFloat = 0
    @State private var mediaPreloader = OctonautFeedMediaPreloader()

    private let mediaPreloadDistance = 20

    private var layoutCommunity: String? { descriptor.kind == .community ? descriptor.name : nil }
    private var compactRows: Bool { dependencies.settings.feedLayout(for: layoutCommunity) == .compact }
    private var thumbnailOnRight: Bool { dependencies.settings.compactThumbnailSide == .right }

    private var visiblePosts: [PostCardModel] {
        switch descriptor.kind {
        case .community:
            return store.visibleFeedPosts.filter { $0.community.caseInsensitiveCompare(descriptor.name) == .orderedSame }
        default:
            return store.visibleFeedPosts
        }
    }

    var body: some View {
        GeometryReader { viewport in
            OctonautStateView(state: store.feedState, retry: { Task { await store.refreshPosts(for: descriptor) } }) {
                if visiblePosts.isEmpty {
                    VStack(spacing: 12) {
                        ContentUnavailableView("No posts", systemImage: "text.page.slash", description: Text("This feed is empty or your filters removed every post."))
                        if let nextPageError = store.nextPageError {
                            Text(nextPageError)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        if store.galleryPageCursor(for: descriptor) != nil {
                            Button(store.nextPageError == nil ? "Load more posts" : "Retry") {
                                Task { await store.loadMorePosts(for: descriptor) }
                            }
                        }
                    }
                } else {
                    List {
                        if descriptor.kind == .community {
                            communityHeader
                                .listRowInsets(EdgeInsets())
                                .listRowSeparator(.hidden)
                        }
                        if store.visibleFeedFilteredPostCount > 0, dependencies.settings.showFilterCount {
                            Label("\(store.visibleFeedFilteredPostCount) posts hidden by your filters", systemImage: "line.3.horizontal.decrease.circle")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .listRowSeparator(.hidden)
                        }
                        ForEach(Array(visiblePosts.enumerated()), id: \.element.id) { index, post in
                            Group {
                                if compactRows {
                                    OctonautCompactPostRow(post: post, onUserOpen: { router.push($0) }, thumbnailOnRight: thumbnailOnRight, showsFlair: dependencies.settings.showPostFlair, blursNSFW: dependencies.settings.blurNSFWMedia, blursSpoilers: dependencies.settings.blurSpoilers, onVote: { value in performVote(postID: post.id, value: value) }, onSave: { performSave(postID: post.id) }, onOpen: { open(post) }, onCommunityOpen: { open(post) })
                                } else {
                                    OctonautPostRow(
                                        post: post,
                                        onUserOpen: { router.push($0) },
                                        showsFlair: dependencies.settings.showPostFlair,
                                        mediaPreloader: mediaPreloader,
                                        mediaMaximumHeight: max(rootHeight > 0 ? rootHeight : viewport.size.height, 1),
                                        onVote: { value in
                                            performVote(postID: post.id, value: value)
                                        },
                                        onSave: { performSave(postID: post.id) },
                                        onSeen: { store.markSeen(postID: post.id) },
                                        onMedia: { page in
                                            selectedMediaPage = page
                                            selectedMediaPost = post
                                        },
                                        onOpen: { open(post) },
                                        onComments: { open(post) },
                                        onCommunityOpen: { open(post) },
                                        onCrosspost: {
                                            beginCrosspost(post)
                                        }
                                    )
                                }
                            }
                            .fixedSize(horizontal: false, vertical: true)
                            .modifier(MarkPostSeenWhileVisible(post: post, enabled: dependencies.settings.autoMarkSeenWhileScrolling, store: store))
                            .listRowInsets(EdgeInsets())
                            .listRowSeparator(.hidden)
                            .id(post.id)
                            .onAppear {
                                preloadMedia(after: index)
                                if index >= visiblePosts.count - 2 { Task { await store.loadMorePosts(for: descriptor) } }
                            }
                        }
                        if store.feedState == .loading, !visiblePosts.isEmpty {
                            HStack { Spacer(); ProgressView("Loading more…"); Spacer() }.padding()
                                .listRowSeparator(.hidden)
                        }
                        if store.nextPageError == nil, store.galleryPageCursor(for: descriptor) != nil {
                            Button("Load more posts") {
                                Task { await store.loadMorePosts(for: descriptor) }
                            }
                            .frame(maxWidth: .infinity)
                            .listRowSeparator(.hidden)
                        }
                        if let nextPageError = store.nextPageError {
                            VStack(spacing: 8) {
                                Text("Couldn't load more posts").font(.subheadline.weight(.semibold))
                                Text(nextPageError).font(.caption).foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                                Button("Retry") { Task { await store.loadMorePosts(for: descriptor) } }
                                    .buttonStyle(.bordered)
                            }
                            .frame(maxWidth: .infinity)
                            .padding()
                            .listRowSeparator(.hidden)
                        }
                    }
                    .listStyle(.plain)
                    .safeAreaPadding(.bottom, 24)
                    .frame(maxWidth: usesWideInterface ? 680 : .infinity)
                    .frame(maxWidth: .infinity)
                    .refreshable { await store.refreshPosts(for: descriptor, forceRefresh: true) }
                    .onScrollGeometryChange(for: CGFloat.self) { geometry in
                        geometry.contentOffset.y + geometry.contentInsets.top
                    } action: { oldOffset, newOffset in
                        pendingScrollPoints += abs(newOffset - oldOffset)
                        guard pendingScrollPoints >= 100 else { return }
                        let points = Int(pendingScrollPoints.rounded())
                        pendingScrollPoints = 0
                        Task { await store.recordFeedScroll(points: points) }
                    }
                }
            }
        }
        // The system title lays out and truncates long community names itself,
        // and the title menu keeps sorting one tap away from the name.
        .safeAreaInset(edge: .top, spacing: 0) {
            FeedCommunityFailureNotice(failures: store.feedCommunityFailures) {
                Task { await store.refreshPosts(for: descriptor, forceRefresh: true) }
            }
        }
        .navigationTitle(descriptor.name)
        .navigationSubtitle(sortSummary)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarTitleMenu { sortMenuItems }
        .toolbar {
            if onShowCommunities == nil {
                ToolbarItem(placement: .topBarTrailing) { feedMenu }
                ToolbarItem(placement: .topBarTrailing) { hideReadButton }
                ToolbarItem(placement: .topBarTrailing) { galleryButton }
            }
        }
        .toolbar(onShowCommunities == nil ? .visible : .hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            if let onShowCommunities {
                HStack(spacing: 8) {
                    Button("Communities", systemImage: "chevron.left", action: onShowCommunities)
                        .labelStyle(.iconOnly)
                        .frame(width: 44, height: 44)
                        .glassEffect(.regular, in: Circle())
                    Menu { sortMenuItems } label: {
                        VStack(spacing: 2) {
                            HStack(spacing: 4) {
                                Text(descriptor.name).font(.headline).lineLimit(1)
                                Image(systemName: "chevron.down").font(.caption2)
                            }
                            Text(sortSummary).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .foregroundStyle(.primary)
                    .accessibilityLabel("Sort \(descriptor.name)")
                    galleryButton
                        .glassEffect(.regular, in: Circle())
                    hideReadButton
                        .glassEffect(.regular, in: Circle())
                    feedMenu
                        .glassEffect(.regular, in: Circle())
                }
                .padding(.horizontal, 16)
                .frame(height: DuoLayout.columnHeaderHeight)
                .background(.bar)
                .accessibilityIdentifier("duo-feed-header")
            }
        }
        .task(id: FeedLoadIdentity(descriptor: descriptor, account: store.accountContextKey)) {
            await store.refreshPosts(for: descriptor)
        }
        .task(id: visiblePosts.map(\.id)) {
            mediaPreloader.preload(
                posts: visiblePosts.prefix(mediaPreloadDistance),
                compact: compactRows,
                autoplay: dependencies.settings.autoplayVideo
            )
        }
        .loginRequiredModal(isPresented: $showingLogin)
        .sheet(item: $crosspostPost) { post in
            CrosspostComposerView(post: post)
        }
        .fullScreenCover(item: $selectedMediaPost) { post in
            OctonautMediaViewer(
                post: post,
                initialPage: selectedMediaPage,
                onSave: { performSave(postID: post.id) },
                onOpenPost: { open(post) }
            )
        }
    }

    private var usesWideInterface: Bool {
        OctonautAdaptiveLayout.usesWideInterface(horizontalSizeClass: horizontalSizeClass)
    }

    /// The sorts this route offers. Reddit has no Best listing for a combined
    /// feed, so it is left out rather than silently redirected to Hot.
    private var availableSorts: [PostSort] {
        descriptor.kind == .custom
            ? PostSort.selectable.filter { $0 != .best }
            : PostSort.selectable
    }

    private var activeSort: PostSort { store.effectiveSort(for: descriptor) }

    private var sortSummary: String {
        guard activeSort.acceptsTopTime else { return activeSort.title }
        return "\(activeSort.title) · \(store.selectedTopTime.title)"
    }

    @ViewBuilder
    private var sortMenuItems: some View {
        ForEach(availableSorts, id: \.rawValue) { sort in
            if sort.acceptsTopTime {
                Menu {
                    ForEach(TopTime.allCases, id: \.self) { time in
                        Button {
                            apply(sort: sort, topTime: time)
                        } label: {
                            sortLabel(
                                time.title,
                                isSelected: activeSort == sort && store.selectedTopTime == time
                            )
                        }
                    }
                } label: {
                    sortLabel(sort.title, isSelected: activeSort == sort)
                }
            } else {
                Button {
                    apply(sort: sort)
                } label: {
                    sortLabel(sort.title, isSelected: activeSort == sort)
                }
            }
        }
    }

    @ViewBuilder
    private func sortLabel(_ title: String, isSelected: Bool) -> some View {
        if isSelected {
            Label(title, systemImage: "checkmark")
        } else {
            Text(title)
        }
    }

    private func apply(sort: PostSort, topTime: TopTime? = nil) {
        Task { await store.applySort(sort, topTime: topTime, for: descriptor) }
    }

    /// Display and feed actions share one menu so the title keeps the room.
    private var feedMenu: some View {
        Menu {
            Section("Display") {
                if let layoutCommunity, dependencies.settings.communityReadOverrides[layoutCommunity.lowercased()] != nil {
                    Button("Use default for read posts", systemImage: "arrow.uturn.backward") {
                        dependencies.settings.setHideReadPosts(nil, community: layoutCommunity)
                    }
                }
                Picker("Display", selection: Binding(
                    get: { dependencies.settings.feedLayout(for: layoutCommunity) },
                    set: { dependencies.settings.setFeedLayout($0, for: layoutCommunity) }
                )) {
                    Label("Compact", systemImage: "list.bullet").tag(FeedLayout.compact)
                    Label("Cards", systemImage: "rectangle").tag(FeedLayout.full)
                }
                Button { router.push(.gallery(descriptor)) } label: {
                    Label("Gallery", systemImage: "square.grid.2x2")
                }
            }
            if descriptor.kind == .community {
                Button {
                    router.presentedSheet = .composer(.post, community: descriptor.name)
                } label: {
                    Label("New Post", systemImage: "square.and.pencil")
                }
            }
            if let community {
                Button { toggleJoin(community) } label: {
                    Label(community.isSubscribed ? "Leave" : "Join", systemImage: community.isSubscribed ? "person.badge.minus" : "person.badge.plus")
                }
                .disabled(store.isSubscriptionSaving(communityID: community.id))
            }
            Button {
                visiblePosts.map(\.id).forEach { store.markSeen(postID: $0, seen: true) }
            } label: {
                Label("Mark Visible Seen", systemImage: "eye")
            }
            if let shareURL = descriptor.shareURL {
                ShareLink(item: shareURL) {
                    Label("Share Feed", systemImage: "square.and.arrow.up")
                }
            }
        } label: {
            Image(systemName: "ellipsis.circle")
                .frame(width: onShowCommunities == nil ? nil : 44, height: onShowCommunities == nil ? nil : 44)
        }
        .accessibilityLabel("Feed options")
    }

    private var galleryButton: some View {
        Button {
            router.push(.gallery(descriptor))
        } label: {
            Image(systemName: "square.grid.2x2")
                .frame(width: onShowCommunities == nil ? nil : 44, height: onShowCommunities == nil ? nil : 44)
        }
        .accessibilityLabel("Gallery")
        .help("Gallery")
    }

    private var hideReadButton: some View {
        let label = dependencies.settings.hidesReadPosts(in: descriptor) ? "Show read posts" : "Hide read posts"
        return Button {
            store.toggleReadPostVisibility(for: descriptor)
        } label: {
            Image(systemName: dependencies.settings.hidesReadPosts(in: descriptor) ? "eye.slash" : "eye")
                .frame(width: onShowCommunities == nil ? nil : 44, height: onShowCommunities == nil ? nil : 44)
        }
        .accessibilityLabel(label)
        .help(label)
    }

    private var community: CommunityCardModel? {
        guard descriptor.kind == .community else { return nil }
        return store.communities.first { $0.name.caseInsensitiveCompare(descriptor.name) == .orderedSame }
    }

    private func toggleJoin(_ community: CommunityCardModel) {
        if dependencies.accounts.requireLogin() { store.toggleSubscribe(communityID: community.id) }
    }

    /// Shows the full community name, which the title bar may have to shorten.
    private var communityHeader: some View {
        HStack(spacing: 12) {
            OctonautCommunityIcon(url: community?.iconURL, tint: .accentColor)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text("r/\(descriptor.name)")
                    .font(.title3.weight(.bold))
                    .lineLimit(2)
                if let memberCount = community?.memberCount {
                    Text("\(memberCount.formatted(.number.notation(.compactName))) members")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let community {
                Button { toggleJoin(community) } label: {
                    Text(community.isSubscribed ? "Joined" : "Join")
                }
                .buttonStyle(.bordered)
                .tint(community.isSubscribed ? .secondary : .accentColor)
                .disabled(store.isSubscriptionSaving(communityID: community.id))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private func performVote(postID: String, value: Int) {
        guard dependencies.accounts.selectedAccount?.health == .healthy,
              let accountID = dependencies.accounts.selectedAccountID else {
            showingLogin = true
            return
        }
        let token = dependencies.accounts.token(for: accountID)
        Task {
            do {
                try await store.performVote(postID: postID, value: value, accountID: accountID)
            } catch let error as RedditClientError where error == .authenticationRequired {
                guard dependencies.accounts.isCurrent(token) else { return }
                await dependencies.accounts.markNeedsLogin(accountID)
            } catch {
                // The store has already restored the previous local value.
            }
        }
    }

    private func open(_ post: PostCardModel) {
        if let onSelectPost {
            onSelectPost(post)
        } else {
            router.push(.post(post))
        }
    }

    private func preloadMedia(after index: Int) {
        let posts = visiblePosts
        guard posts.indices.contains(index) else { return }
        let end = min(posts.count, index + mediaPreloadDistance + 1)
        mediaPreloader.preload(
            posts: posts[index..<end],
            compact: compactRows,
            autoplay: dependencies.settings.autoplayVideo
        )
    }

    private func beginCrosspost(_ post: PostCardModel) {
        guard dependencies.accounts.selectedAccount?.health == .healthy else {
            showingLogin = true
            return
        }
        crosspostPost = post
    }

    private func performSave(postID: String) {
        guard dependencies.accounts.selectedAccount?.health == .healthy,
              let accountID = dependencies.accounts.selectedAccountID else {
            showingLogin = true
            return
        }
        let token = dependencies.accounts.token(for: accountID)
        Task {
            do {
                try await store.performSave(postID: postID, accountID: accountID)
            } catch let error as RedditClientError where error == .authenticationRequired {
                guard dependencies.accounts.isCurrent(token) else { return }
                await dependencies.accounts.markNeedsLogin(accountID)
            } catch {
                // The store has already restored the previous local value.
            }
        }
    }
}

@MainActor
struct CommunityView: View {
    @Environment(AppDependencies.self) private var dependencies
    let name: String
    let store: OctonautFeatureStore
    let router: OctonautFeatureRouter
    var onSelectPost: ((PostCardModel) -> Void)? = nil
    var onShowCommunities: (() -> Void)? = nil

    var body: some View {
        FeedView(
            descriptor: FeedDescriptorModel(kind: .community, name: name),
            store: store,
            router: router,
            onSelectPost: onSelectPost,
            onShowCommunities: onShowCommunities
        )
            .task(id: IDNormalization.community(name)) {
                await store.recordCommunityVisit(name)
            }
    }
}

@MainActor
struct QuickCommunitySearchView: View {
    let store: OctonautFeatureStore
    let router: OctonautFeatureRouter
    var onSelectFeed: ((FeedDescriptorModel) -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        NavigationStack {
            List(store.communities.filter { query.isEmpty || $0.name.localizedStandardContains(query) }) { community in
                Button {
                    dismiss()
                    let descriptor = FeedDescriptorModel(kind: .community, name: community.name)
                    if let onSelectFeed {
                        onSelectFeed(descriptor)
                    } else {
                        router.push(.community(community.name))
                    }
                } label: {
                    OctonautCommunityRow(community: community)
                }
                .buttonStyle(.plain)
            }
            .navigationTitle("Quick Community Search")
            .searchable(text: $query, prompt: "Community name")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }
}

@MainActor
struct QuickAccountSwitcherView: View {
    let store: OctonautFeatureStore
    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List(dependencies.accounts.accounts) { account in
                Button {
                    Task { try? await dependencies.accounts.select(account.id) }
                    dismiss()
                } label: {
                    HStack {
                        Image(systemName: "person.crop.circle.fill").font(.title2)
                        Text(account.username)
                        Spacer()
                        if dependencies.accounts.selectedAccountID == account.id { Image(systemName: "checkmark").foregroundStyle(.tint) }
                    }
                }
                .foregroundStyle(.primary)
            }
            .navigationTitle("Switch Account")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
        }
    }
}

private struct FeedLoadIdentity: Hashable {
    let descriptor: FeedDescriptorModel
    let account: String
}

@MainActor
private struct CustomFeedEditorView: View {
    @Environment(AppDependencies.self) private var dependencies
    @Environment(\.dismiss) private var dismiss
    @State var feed: CustomFeed
    let communities: [CommunityCardModel]
    let onSave: (CustomFeed) -> Void
    @State private var communityInput = ""
    @State private var query = ""
    @State private var addedCommunities: Set<String> = []
    @State private var inputError: String?

    private var choices: [String] {
        Set(communities.map { $0.name.lowercased() })
            .union(feed.communities).union(addedCommunities)
            .filter { query.isEmpty || $0.localizedStandardContains(query) }.sorted()
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Feed name") {
                    TextField("Name", text: $feed.name)
                        .accessibilityLabel("Feed name")
                }
                Section {
                    HStack {
                        TextField("Community name, e.g. r/swift", text: $communityInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit(addCommunity)
                        Button("Add", action: addCommunity)
                            .disabled(communityInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if let inputError { Text(inputError).foregroundStyle(.red) }
                } header: {
                    Text("Add a community")
                } footer: {
                    Text("You don’t need to subscribe to add a community to this feed.")
                }
                Section {
                    ForEach(choices, id: \.self) { name in
                        Toggle("r/\(name)", isOn: Binding(
                            get: { feed.communities.contains(name) },
                            set: { selected in
                                feed.communities.removeAll { $0 == name }
                                if selected { feed.communities.append(name) }
                            }
                        ))
                    }
                } header: {
                    Text("Communities · \(feed.communities.count) selected")
                } footer: {
                    Text(dependencies.settings.customFeedSyncStatus)
                }
            }
            .navigationTitle("Custom Feed")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Find a community")
            .onAppear { addedCommunities.formUnion(feed.communities) }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        feed.name = feed.name.trimmingCharacters(in: .whitespacesAndNewlines)
                        feed.communities.sort()
                        onSave(feed)
                        dismiss()
                    }
                    .disabled(feed.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || feed.communities.isEmpty || !communityInput.isEmpty)
                }
            }
        }
    }

    private func addCommunity() {
        guard let name = CustomFeed.communityName(communityInput) else {
            inputError = "Use a community name with letters, numbers or underscores, up to 21 characters."
            return
        }
        addedCommunities.insert(name)
        if !feed.communities.contains(name) { feed.communities.append(name) }
        communityInput = ""
        inputError = nil
    }
}

private struct CommunitySearchField: UIViewRepresentable {
    @Binding var text: String
    var isPresented: Bool

    func makeUIView(context: Context) -> UISearchTextField {
        let field = UISearchTextField()
        field.placeholder = "Find a community"
        field.autocapitalizationType = .none
        field.autocorrectionType = .no
        field.returnKeyType = .search
        field.delegate = context.coordinator
        let keyboardAccessory = UIView(frame: CGRect(x: 0, y: 0, width: 0, height: 60))
        keyboardAccessory.autoresizingMask = .flexibleWidth
        let done = UIButton(configuration: .glass())
        done.setTitle("Done", for: .normal)
        done.accessibilityIdentifier = "duo-search-keyboard-done"
        done.translatesAutoresizingMaskIntoConstraints = false
        done.addTarget(field, action: #selector(UIResponder.resignFirstResponder), for: .touchUpInside)
        keyboardAccessory.addSubview(done)
        NSLayoutConstraint.activate([
            done.trailingAnchor.constraint(equalTo: keyboardAccessory.trailingAnchor, constant: -16),
            done.topAnchor.constraint(equalTo: keyboardAccessory.topAnchor, constant: 8),
            done.bottomAnchor.constraint(equalTo: keyboardAccessory.bottomAnchor, constant: -8),
            done.heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
        field.inputAccessoryView = keyboardAccessory
        field.accessibilityIdentifier = "duo-community-search"
        field.addTarget(context.coordinator, action: #selector(Coordinator.textChanged(_:)), for: .editingChanged)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateUIView(_ field: UISearchTextField, context: Context) {
        context.coordinator.text = $text
        if field.text != text { field.text = text }
        if !isPresented, field.isFirstResponder { field.resignFirstResponder() }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    final class Coordinator: NSObject, UITextFieldDelegate {
        var text: Binding<String>

        init(text: Binding<String>) { self.text = text }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            textField.resignFirstResponder()
        }

        @objc func textChanged(_ field: UISearchTextField) {
            text.wrappedValue = field.text ?? ""
        }
    }
}
