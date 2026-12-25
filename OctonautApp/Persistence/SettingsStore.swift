import Foundation
import Observation
import Combine

enum FeedLayout: String, Codable, Hashable, Sendable, CaseIterable {
    case full
    case compact
}

enum CompactThumbnailSide: String, Codable, Hashable, Sendable, CaseIterable {
    case left
    case right
}

enum AutoplayVideo: String, Codable, Hashable, Sendable, CaseIterable {
    case never
    case wifi
    case always

    func shouldAutoplay(isConnectedViaWiFi: Bool) -> Bool {
        switch self {
        case .never:
            false
        case .wifi:
            isConnectedViaWiFi
        case .always:
            true
        }
    }
}

enum DataMode: String, Codable, Hashable, Sendable, CaseIterable {
    case normal
    case lowData
}

enum OpenExternalLinks: String, Codable, Hashable, Sendable, CaseIterable {
    case inAppSafari
    case defaultBrowser
}

enum RefreshVisibleFeedPolicy: String, Codable, Hashable, Sendable, CaseIterable {
    case always
    case ifStale
    case manual
}

enum SummaryProvider: String, Codable, Hashable, Sendable, CaseIterable {
    case openAICompatible
    case onDevice

    var title: String {
        switch self {
        case .openAICompatible: return "OpenAI-compatible"
        case .onDevice: return "On device"
        }
    }
}

enum MediaExportCleanup: String, Codable, Hashable, Sendable, CaseIterable {
    case afterSharing
    case oneHour
    case oneDay
    case sevenDays

    var interval: TimeInterval? {
        switch self {
        case .afterSharing: return nil
        case .oneHour: return 60 * 60
        case .oneDay: return 60 * 60 * 24
        case .sevenDays: return 60 * 60 * 24 * 7
        }
    }
}

enum ThemeChoice: Hashable, Codable, Sendable {
    case system
    case light
    case dark
    case midnight
    case discord
    case spotify
    case strawberry
    case spiderman
    case gilded
    case mulberry
    case deepOcean
    case aurora
    case royal
    case custom(UUID)

    var rawValue: String {
        switch self {
        case .system: return "system"
        case .light: return "light"
        case .dark: return "dark"
        case .midnight: return "midnight"
        case .discord: return "discord"
        case .spotify: return "spotify"
        case .strawberry: return "strawberry"
        case .spiderman: return "spiderman"
        case .gilded: return "gilded"
        case .mulberry: return "mulberry"
        case .deepOcean: return "deep-ocean"
        case .aurora: return "aurora"
        case .royal: return "royal"
        case .custom(let id): return "custom:\(id.uuidString)"
        }
    }

    init(rawValue: String) {
        switch rawValue {
        case "system": self = .system
        case "light": self = .light
        case "dark": self = .dark
        case "midnight": self = .midnight
        case "discord": self = .discord
        case "spotify": self = .spotify
        case "strawberry": self = .strawberry
        case "spiderman": self = .spiderman
        case "gilded": self = .gilded
        case "mulberry": self = .mulberry
        case "deep-ocean": self = .deepOcean
        case "aurora": self = .aurora
        case "royal": self = .royal
        default:
            if let value = rawValue.split(separator: ":").dropFirst().first.flatMap({ UUID(uuidString: String($0)) }) {
                self = .custom(value)
            } else {
                self = .system
            }
        }
    }
}

@MainActor
@Observable
final class SettingsStore {
    private let defaults: UserDefaults

    private(set) var communityReadOverrides: [String: Bool] = [:] {
        didSet {
            persist(communityReadOverrides, key: "filters.communityReadOverrides")
            if oldValue != communityReadOverrides { hideSeenPostsRevision &+= 1 }
        }
    }

    func hidesReadPosts(in feed: FeedDescriptorModel?) -> Bool {
        guard let feed, feed.kind == .community else { return hideSeenPosts }
        return communityReadOverrides[feed.name.lowercased()] ?? hideSeenPosts
    }

    func setHideReadPosts(_ hidden: Bool?, community: String) {
        communityReadOverrides[community.lowercased()] = hidden
    }

    private(set) var mutedUntil: [String: Date] = [:]
    @ObservationIgnored private var expiryTask: Task<Void, Never>?

    func muteCommunity(_ name: String, until date: Date?) {
        mutedUntil[name.lowercased()] = date
        scheduleExpiry()
    }

    private func scheduleExpiry() {
        expiryTask?.cancel()
        let now = Date.now
        mutedUntil = mutedUntil.filter { $0.value > now }
        persist(mutedUntil, key: "filters.mutedUntil")
        guard let next = mutedUntil.values.min() else { return }
        expiryTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(next.timeIntervalSince(now))) }
            catch { return }
            self?.scheduleExpiry()
        }
    }

    enum Fold: String, Codable { case thread, replies }
    private struct FoldRecord: Codable {
        var key: String
        var folds: [String: Fold]
    }
    private var recentFolds: [FoldRecord] = [] {
        didSet { persistCodable(recentFolds, key: "reading.commentFolds") }
    }

    func folds(for key: String) -> [String: Fold] {
        recentFolds.first { $0.key == key }?.folds ?? [:]
    }

    func setFold(_ fold: Fold?, comment: String, key: String) {
        var values = folds(for: key)
        values[comment] = fold
        recentFolds = Array(([FoldRecord(key: key, folds: values)] + recentFolds.filter { $0.key != key }).prefix(100))
    }

    private var communityFeedLayouts: [String: String] {
        didSet { persist(communityFeedLayouts, key: "appearance.communityFeedLayouts") }
    }

    func feedLayout(for community: String?) -> FeedLayout {
        guard let community,
              let rawValue = communityFeedLayouts[community.lowercased()],
              let layout = FeedLayout(rawValue: rawValue) else { return feedLayout }
        return layout
    }

    func setFeedLayout(_ layout: FeedLayout, for community: String?) {
        if let community {
            communityFeedLayouts[community.lowercased()] = layout.rawValue
        } else {
            feedLayout = layout
        }
    }

    var feedLayout: FeedLayout { didSet { persist(feedLayout.rawValue, key: Keys.feedLayout) } }
    var compactThumbnailSide: CompactThumbnailSide { didSet { persist(compactThumbnailSide.rawValue, key: Keys.compactThumbnailSide) } }
    var useSplitViewOnIPad: Bool { didSet { persist(useSplitViewOnIPad, key: Keys.useSplitViewOnIPad) } }
    var showBottomNavigationOnLargeScreens: Bool { didSet { persist(showBottomNavigationOnLargeScreens, key: Keys.showBottomNavigationOnLargeScreens) } }
    var feedOnLeftWhenViewingPosts: Bool { didSet { persist(feedOnLeftWhenViewingPosts, key: Keys.feedOnLeftWhenViewingPosts) } }
    var duoFeedFraction: Double {
        didSet {
            let safe = Self.safeDuoFeedFraction(duoFeedFraction)
            if duoFeedFraction != safe { duoFeedFraction = safe }
            persist(safe, key: Keys.duoFeedFraction)
        }
    }

    var duoCommunityWidth: Double {
        didSet {
            let safe = Self.safeDuoCommunityWidth(duoCommunityWidth)
            if duoCommunityWidth != safe { duoCommunityWidth = safe }
            persist(safe, key: Keys.duoCommunityWidth)
        }
    }

    static let defaultDuoCommunityWidth = 240.0

    static func safeDuoCommunityWidth(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 220), 360) : defaultDuoCommunityWidth
    }

    static let defaultDuoFeedFraction = 0.4

    static func safeDuoFeedFraction(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0.32), 0.6) : defaultDuoFeedFraction
    }
    var showCommunityHeader: Bool { didSet { persist(showCommunityHeader, key: Keys.showCommunityHeader) } }
    var showCommunityIcons: Bool { didSet { persist(showCommunityIcons, key: Keys.showCommunityIcons) } }
    var selfTextPreviewLines: Int {
        didSet {
            let clampedValue = min(max(selfTextPreviewLines, 0), 20)
            guard selfTextPreviewLines == clampedValue else {
                selfTextPreviewLines = clampedValue
                return
            }
            persist(selfTextPreviewLines, key: Keys.selfTextPreviewLines)
        }
    }
    var linkDescriptionLines: Int {
        didSet {
            let clampedValue = min(max(linkDescriptionLines, 0), 20)
            guard linkDescriptionLines == clampedValue else {
                linkDescriptionLines = clampedValue
                return
            }
            persist(linkDescriptionLines, key: Keys.linkDescriptionLines)
        }
    }
    var showPostFlair: Bool { didSet { persist(showPostFlair, key: Keys.showPostFlair) } }
    var blurSpoilers: Bool { didSet { persist(blurSpoilers, key: Keys.blurSpoilers) } }
    var blurNSFWMedia: Bool { didSet { persist(blurNSFWMedia, key: Keys.blurNSFWMedia) } }
    var showPostSummaries: Bool { didSet { persist(showPostSummaries, key: Keys.showPostSummaries) } }
    var showCommentSummaries: Bool { didSet { persist(showCommentSummaries, key: Keys.showCommentSummaries) } }
    var automaticVisibleSummaries: Bool { didSet { persist(automaticVisibleSummaries, key: Keys.automaticVisibleSummaries) } }
    var automaticCommentSummaries: Bool { didSet { persist(automaticCommentSummaries, key: Keys.automaticCommentSummaries) } }
    var keyExcerptsFallback: Bool { didSet { persist(keyExcerptsFallback, key: Keys.keyExcerptsFallback) } }
    var cacheSummaries: Bool { didSet { persist(cacheSummaries, key: Keys.cacheSummaries) } }
    var summaryProvider: SummaryProvider { didSet { persist(summaryProvider.rawValue, key: Keys.summaryProvider); configurationRevision &+= 1 } }
    var summaryEndpoint: String { didSet { persist(summaryEndpoint, key: Keys.summaryEndpoint); configurationRevision &+= 1 } }
    var summaryModel: String { didSet { persist(summaryModel, key: Keys.summaryModel); configurationRevision &+= 1 } }
    var autoplayVideo: AutoplayVideo { didSet { persist(autoplayVideo.rawValue, key: Keys.autoplayVideo) } }
    var playFeedVideoAudio: Bool { didSet { persist(playFeedVideoAudio, key: Keys.playFeedVideoAudio) } }
    var enableLiveText: Bool { didSet { persist(enableLiveText, key: Keys.enableLiveText) } }

    private(set) var hideSeenPostsRevision: UInt = 0
    var hideSeenPosts: Bool {
        didSet {
            persist(hideSeenPosts, key: Keys.hideSeenPosts)
            if hideSeenPosts != oldValue { hideSeenPostsRevision &+= 1 }
        }
    }
    var autoMarkSeenWhileScrolling: Bool { didSet { persist(autoMarkSeenWhileScrolling, key: Keys.autoMarkSeenWhileScrolling) } }
    var showFilterCount: Bool { didSet { persist(showFilterCount, key: Keys.showFilterCount) } }

    var wifiDataMode: DataMode { didSet { persist(wifiDataMode.rawValue, key: Keys.wifiDataMode); configurationRevision &+= 1 } }
    var cellularDataMode: DataMode { didSet { persist(cellularDataMode.rawValue, key: Keys.cellularDataMode); configurationRevision &+= 1 } }
    var respectSystemLowDataMode: Bool { didSet { persist(respectSystemLowDataMode, key: Keys.respectSystemLowDataMode); configurationRevision &+= 1 } }
    var respectLowPowerMode: Bool { didSet { persist(respectLowPowerMode, key: Keys.respectLowPowerMode); configurationRevision &+= 1 } }
    var imageCacheLimitMB: Int { didSet { persist(imageCacheLimitMB, key: Keys.imageCacheLimitMB); configurationRevision &+= 1 } }
    var mediaExportCleanup: MediaExportCleanup { didSet { persist(mediaExportCleanup.rawValue, key: Keys.mediaExportCleanup) } }

    var defaultPostSort: PostSort { didSet { persist(defaultPostSort.rawValue, key: Keys.defaultPostSort) } }
    var defaultTopTime: TopTime { didSet { persist(defaultTopTime.rawValue, key: Keys.defaultTopTime) } }
    var defaultCommentSort: CommentSort { didSet { persist(defaultCommentSort.rawValue, key: Keys.defaultCommentSort) } }
    private(set) var feedSortPreferenceRevision: UInt = 0
    var rememberSortPerCommunity: Bool {
        didSet {
            persist(rememberSortPerCommunity, key: Keys.rememberSortPerCommunity)
            if oldValue != rememberSortPerCommunity { feedSortPreferenceRevision &+= 1 }
        }
    }
    var rememberSortPerMultireddit: Bool {
        didSet {
            persist(rememberSortPerMultireddit, key: Keys.rememberSortPerMultireddit)
            if oldValue != rememberSortPerMultireddit { feedSortPreferenceRevision &+= 1 }
        }
    }
    var rememberCommentSortPerCommunity: Bool { didSet { persist(rememberCommentSortPerCommunity, key: Keys.rememberCommentSortPerCommunity) } }

    var openExternalLinks: OpenExternalLinks { didSet { persist(openExternalLinks.rawValue, key: Keys.openExternalLinks) } }
    var preferReaderMode: Bool { didSet { persist(preferReaderMode, key: Keys.preferReaderMode) } }
    var openRedditLinksInOctonaut: Bool { didSet { persist(openRedditLinksInOctonaut, key: Keys.openRedditLinksInOctonaut) } }
    var detectCopiedRedditLinks: Bool { didSet { persist(detectCopiedRedditLinks, key: Keys.detectCopiedRedditLinks) } }

    var startupTab: AppTab { didSet { persist(startupTab.rawValue, key: Keys.startupTab) } }
    var startupPostsDestination: FeedDestination { didSet { persistCodable(startupPostsDestination, key: Keys.startupPostsDestination) } }
    var restoreLastScreen: Bool { didSet { persist(restoreLastScreen, key: Keys.restoreLastScreen) } }
    var refreshVisibleFeedOnLaunch: RefreshVisibleFeedPolicy { didSet { persist(refreshVisibleFeedOnLaunch.rawValue, key: Keys.refreshVisibleFeedOnLaunch) } }

    var showUsernameInAccountTab: Bool { didSet { persist(showUsernameInAccountTab, key: Keys.showUsernameInAccountTab) } }
    var confirmAccountSwitchWhileComposing: Bool { didSet { persist(confirmAccountSwitchWhileComposing, key: Keys.confirmAccountSwitchWhileComposing) } }
    var refreshAccountIdentityOnForegroundHours: Int { didSet { persist(refreshAccountIdentityOnForegroundHours, key: Keys.refreshAccountIdentityOnForegroundHours) } }
    var collectLocalUsageStatistics: Bool { didSet { persist(collectLocalUsageStatistics, key: Keys.collectLocalUsageStatistics) } }
    var theme: ThemeChoice { didSet { persist(theme.rawValue, key: Keys.theme) } }
    var pureBlackBackground: Bool { didSet { persist(pureBlackBackground, key: Keys.pureBlackBackground) } }
    var tintFollowsCommunity: Bool { didSet { persist(tintFollowsCommunity, key: Keys.tintFollowsCommunity) } }
    var gestureHaptics: Bool { didSet { persist(gestureHaptics, key: Keys.gestureHaptics) } }

    private(set) var configurationRevision: UInt = 0
    private(set) var filterRevision: UInt = 0

    @ObservationIgnored private var feedCloud: (any CustomFeedCloudStore)?
    @ObservationIgnored private var feedCloudObserver: AnyCancellable?
    @ObservationIgnored private var feedVersions: [String: CustomFeedSyncRecord] = [:]
    @ObservationIgnored private var applyingCloudFeeds = false
    private(set) var customFeedSyncStatus = "Saved on this device."

    private var customFeedUsername: String?

    /// Screens edit only the feeds belonging to the current Reddit user.
    var customFeeds: [CustomFeed] {
        get { allCustomFeeds.filter { $0.ownerUsername == (customFeedUsername ?? "") } }
        set {
            let owner = customFeedUsername ?? ""
            let hidden = allCustomFeeds.filter { $0.ownerUsername != owner }
            let visible = newValue.filter { feed in !hidden.contains { $0.id == feed.id } }.map { feed in
                var owned = feed
                owned.ownerUsername = owner
                return owned
            }
            allCustomFeeds = hidden + visible
        }
    }

    func setCustomFeedUser(_ username: String?) {
        customFeedUsername = username?.lowercased()
        assignLegacyCustomFeeds()
    }

    private func assignLegacyCustomFeeds() {
        guard let customFeedUsername, allCustomFeeds.contains(where: { $0.ownerUsername == nil }) else { return }
        allCustomFeeds = allCustomFeeds.map { feed in
            var owned = feed
            if owned.ownerUsername == nil { owned.ownerUsername = customFeedUsername }
            return owned
        }
    }

    private var allCustomFeeds: [CustomFeed] {
        didSet {
            persistCodable(allCustomFeeds, key: "feeds.custom")
            guard !applyingCloudFeeds else { return }
            let previous = Dictionary(oldValue.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            let current = Dictionary(allCustomFeeds.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            for id in Set(previous.keys).union(current.keys) where previous[id] != current[id] {
                let timestamp = max(Date.now.timeIntervalSince1970, (feedVersions[id.uuidString]?.modifiedAt ?? 0) + 0.001)
                feedVersions[id.uuidString] = CustomFeedSyncRecord(id: id, feed: current[id], modifiedAt: timestamp)
            }
            saveFeedVersions()
            publishCustomFeeds()
        }
    }

    /// Only the live dependency container enables iCloud. Tests and previews stay local.
    func startCustomFeedSync() {
        guard feedCloud == nil else { return }
        let cloud = ICloudCustomFeedStore()
        feedCloudObserver = NotificationCenter.default.publisher(
            for: NSUbiquitousKeyValueStore.didChangeExternallyNotification,
            object: NSUbiquitousKeyValueStore.default
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] notification in
            let reason = notification.userInfo?[NSUbiquitousKeyValueStoreChangeReasonKey] as? Int
            Task { @MainActor [weak self] in
                guard let self else { return }
                if reason == NSUbiquitousKeyValueStoreQuotaViolationChange {
                    self.customFeedSyncStatus = "Saved on this device. iCloud feed storage is full."
                } else {
                    self.mergeCustomFeedsFromCloud(replacingAccount: reason == NSUbiquitousKeyValueStoreAccountChange)
                }
            }
        }
        startCustomFeedSync(using: cloud)
    }

    func startCustomFeedSync(using cloud: any CustomFeedCloudStore) {
        guard feedCloud == nil else { return }
        feedCloud = cloud
        for feed in allCustomFeeds where feedVersions[feed.id.uuidString] == nil {
            // An existing cloud revision takes precedence over an unmigrated local copy.
            feedVersions[feed.id.uuidString] = CustomFeedSyncRecord(id: feed.id, feed: feed, modifiedAt: 0)
        }
        saveFeedVersions()
        _ = cloud.synchronize()
        mergeCustomFeedsFromCloud()
    }

    func mergeCustomFeedsFromCloud(replacingAccount: Bool = false) {
        guard let feedCloud else { return }
        if replacingAccount {
            // Never upload the previous Apple account's feeds into a new account.
            persistCodable(feedVersions, key: "feeds.previousAppleAccount.backup")
            feedVersions = [:]
        }
        for (key, data) in feedCloud.values {
            guard let remote = try? JSONDecoder().decode(CustomFeedSyncRecord.self, from: data),
                  key == CustomFeedSyncRecord.key(for: remote.id), remote.isValid else { continue }
            let id = remote.id.uuidString
            if let local = feedVersions[id], !remote.isNewer(than: local) { continue }
            feedVersions[id] = remote
        }
        saveFeedVersions()
        let merged = feedVersions.values.compactMap(\.feed).sorted {
            let comparison = $0.name.localizedCaseInsensitiveCompare($1.name)
            return comparison == .orderedSame ? $0.id.uuidString < $1.id.uuidString : comparison == .orderedAscending
        }
        applyingCloudFeeds = true
        allCustomFeeds = merged
        applyingCloudFeeds = false
        assignLegacyCustomFeeds()
        publishCustomFeeds()
    }

    private func saveFeedVersions() {
        persistCodable(feedVersions, key: "feeds.syncVersions")
    }

    private func publishCustomFeeds() {
        guard let feedCloud else { return }
        var values = feedCloud.values
        var updates: [String: Data] = [:]
        for record in feedVersions.values {
            let key = CustomFeedSyncRecord.key(for: record.id)
            if let existing = values[key],
               let remote = try? JSONDecoder().decode(CustomFeedSyncRecord.self, from: existing),
               !record.isNewer(than: remote) { continue }
            guard let data = try? JSONEncoder().encode(record) else { continue }
            values[key] = data
            updates[key] = data
        }
        guard values.count <= 1024,
              values.reduce(0, { $0 + $1.key.utf8.count + $1.value.count }) < 950_000 else {
            customFeedSyncStatus = "Saved on this device. iCloud feed storage is full."
            return
        }
        for (key, data) in updates { feedCloud.set(data, forKey: key) }
        customFeedSyncStatus = "Syncs with iCloud when available."
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        communityReadOverrides = defaults.dictionary(forKey: "filters.communityReadOverrides") as? [String: Bool] ?? [:]
        mutedUntil = defaults.dictionary(forKey: "filters.mutedUntil") as? [String: Date] ?? [:]
        recentFolds = defaults.data(forKey: "reading.commentFolds").flatMap { try? JSONDecoder().decode([FoldRecord].self, from: $0) } ?? []
        allCustomFeeds = defaults.data(forKey: "feeds.custom").flatMap { try? JSONDecoder().decode([CustomFeed].self, from: $0) } ?? []
        feedVersions = defaults.data(forKey: "feeds.syncVersions").flatMap { try? JSONDecoder().decode([String: CustomFeedSyncRecord].self, from: $0) } ?? [:]
        communityFeedLayouts = defaults.dictionary(forKey: "appearance.communityFeedLayouts") as? [String: String] ?? [:]

        feedLayout = FeedLayout(rawValue: defaults.string(forKey: Keys.feedLayout) ?? "full") ?? .full
        compactThumbnailSide = CompactThumbnailSide(rawValue: defaults.string(forKey: Keys.compactThumbnailSide) ?? "left") ?? .left
        useSplitViewOnIPad = defaults.object(forKey: Keys.useSplitViewOnIPad) as? Bool ?? true
        showBottomNavigationOnLargeScreens = defaults.object(forKey: Keys.showBottomNavigationOnLargeScreens) as? Bool ?? false
        feedOnLeftWhenViewingPosts = defaults.object(forKey: Keys.feedOnLeftWhenViewingPosts) as? Bool ?? true
        duoCommunityWidth = Self.safeDuoCommunityWidth(defaults.object(forKey: Keys.duoCommunityWidth) as? Double ?? Self.defaultDuoCommunityWidth)
        duoFeedFraction = Self.safeDuoFeedFraction(defaults.object(forKey: Keys.duoFeedFraction) as? Double ?? Self.defaultDuoFeedFraction)
        showCommunityHeader = defaults.object(forKey: Keys.showCommunityHeader) as? Bool ?? true
        showCommunityIcons = defaults.object(forKey: Keys.showCommunityIcons) as? Bool ?? true
        selfTextPreviewLines = defaults.object(forKey: Keys.selfTextPreviewLines) as? Int ?? 3
        linkDescriptionLines = defaults.object(forKey: Keys.linkDescriptionLines) as? Int ?? 10
        showPostFlair = defaults.object(forKey: Keys.showPostFlair) as? Bool ?? true
        blurSpoilers = defaults.object(forKey: Keys.blurSpoilers) as? Bool ?? true
        blurNSFWMedia = defaults.object(forKey: Keys.blurNSFWMedia) as? Bool ?? true
        showPostSummaries = defaults.object(forKey: Keys.showPostSummaries) as? Bool ?? false
        showCommentSummaries = defaults.object(forKey: Keys.showCommentSummaries) as? Bool ?? false
        automaticVisibleSummaries = defaults.object(forKey: Keys.automaticVisibleSummaries) as? Bool ?? true
        automaticCommentSummaries = defaults.object(forKey: Keys.automaticCommentSummaries) as? Bool ?? false
        keyExcerptsFallback = defaults.object(forKey: Keys.keyExcerptsFallback) as? Bool ?? false
        cacheSummaries = defaults.object(forKey: Keys.cacheSummaries) as? Bool ?? true
        summaryProvider = SummaryProvider(rawValue: defaults.string(forKey: Keys.summaryProvider) ?? "onDevice") ?? .onDevice
        summaryEndpoint = defaults.string(forKey: Keys.summaryEndpoint) ?? "https://openrouter.ai/api/v1"
        summaryModel = defaults.string(forKey: Keys.summaryModel) ?? "openai/gpt-5.6-luna"
        autoplayVideo = AutoplayVideo(rawValue: defaults.string(forKey: Keys.autoplayVideo) ?? "wifi") ?? .wifi
        playFeedVideoAudio = defaults.object(forKey: Keys.playFeedVideoAudio) as? Bool ?? false
        enableLiveText = defaults.object(forKey: Keys.enableLiveText) as? Bool ?? true
        hideSeenPosts = defaults.object(forKey: Keys.hideSeenPosts) as? Bool ?? false
        autoMarkSeenWhileScrolling = defaults.object(forKey: Keys.autoMarkSeenWhileScrolling) as? Bool ?? false
        showFilterCount = defaults.object(forKey: Keys.showFilterCount) as? Bool ?? true
        wifiDataMode = DataMode(rawValue: defaults.string(forKey: Keys.wifiDataMode) ?? "normal") ?? .normal
        cellularDataMode = DataMode(rawValue: defaults.string(forKey: Keys.cellularDataMode) ?? "normal") ?? .normal
        respectSystemLowDataMode = defaults.object(forKey: Keys.respectSystemLowDataMode) as? Bool ?? true
        respectLowPowerMode = defaults.object(forKey: Keys.respectLowPowerMode) as? Bool ?? true
        imageCacheLimitMB = defaults.object(forKey: Keys.imageCacheLimitMB) as? Int ?? 500
        mediaExportCleanup = MediaExportCleanup(rawValue: defaults.string(forKey: Keys.mediaExportCleanup) ?? "oneDay") ?? .oneDay
        defaultPostSort = PostSort(rawValue: defaults.string(forKey: Keys.defaultPostSort) ?? "default")
        defaultTopTime = TopTime(rawValue: defaults.string(forKey: Keys.defaultTopTime) ?? "day") ?? .day
        defaultCommentSort = CommentSort(rawValue: defaults.string(forKey: Keys.defaultCommentSort) ?? "best")
        rememberSortPerCommunity = defaults.object(forKey: Keys.rememberSortPerCommunity) as? Bool ?? false
        rememberSortPerMultireddit = defaults.object(forKey: Keys.rememberSortPerMultireddit) as? Bool ?? false
        rememberCommentSortPerCommunity = defaults.object(forKey: Keys.rememberCommentSortPerCommunity) as? Bool ?? false
        openExternalLinks = OpenExternalLinks(rawValue: defaults.string(forKey: Keys.openExternalLinks) ?? "inAppSafari") ?? .inAppSafari
        preferReaderMode = defaults.object(forKey: Keys.preferReaderMode) as? Bool ?? false
        openRedditLinksInOctonaut = defaults.object(forKey: Keys.openRedditLinksInOctonaut) as? Bool ?? true
        detectCopiedRedditLinks = defaults.object(forKey: Keys.detectCopiedRedditLinks) as? Bool ?? false
        startupTab = AppTab(rawValue: defaults.string(forKey: Keys.startupTab) ?? "posts") ?? .posts
        startupPostsDestination = defaults.data(forKey: Keys.startupPostsDestination).flatMap { try? JSONDecoder().decode(FeedDestination.self, from: $0) } ?? .home
        restoreLastScreen = defaults.object(forKey: Keys.restoreLastScreen) as? Bool ?? false
        refreshVisibleFeedOnLaunch = RefreshVisibleFeedPolicy(rawValue: defaults.string(forKey: Keys.refreshVisibleFeedOnLaunch) ?? "ifStale") ?? .ifStale
        showUsernameInAccountTab = defaults.object(forKey: Keys.showUsernameInAccountTab) as? Bool ?? true
        confirmAccountSwitchWhileComposing = defaults.object(forKey: Keys.confirmAccountSwitchWhileComposing) as? Bool ?? true
        refreshAccountIdentityOnForegroundHours = defaults.object(forKey: Keys.refreshAccountIdentityOnForegroundHours) as? Int ?? 24
        collectLocalUsageStatistics = defaults.object(forKey: Keys.collectLocalUsageStatistics) as? Bool ?? true
        theme = ThemeChoice(rawValue: defaults.string(forKey: Keys.theme) ?? "system")
        pureBlackBackground = defaults.object(forKey: Keys.pureBlackBackground) as? Bool ?? false
        tintFollowsCommunity = defaults.object(forKey: Keys.tintFollowsCommunity) as? Bool ?? false
        gestureHaptics = defaults.object(forKey: Keys.gestureHaptics) as? Bool ?? true
        if !mutedUntil.isEmpty { scheduleExpiry() }
    }

    func resetToDefaults() {
        let cleanDefaults = UserDefaults(suiteName: "com.ledwardchow.Octonaut.defaults-reset") ?? UserDefaults.standard
        cleanDefaults.removePersistentDomain(forName: "com.ledwardchow.Octonaut.defaults-reset")
        let fresh = SettingsStore(defaults: cleanDefaults)
        communityReadOverrides = [:]
        mutedUntil = [:]
        scheduleExpiry()
        recentFolds = []
        communityFeedLayouts = [:]
        feedLayout = fresh.feedLayout
        compactThumbnailSide = fresh.compactThumbnailSide
        useSplitViewOnIPad = fresh.useSplitViewOnIPad
        showBottomNavigationOnLargeScreens = fresh.showBottomNavigationOnLargeScreens
        feedOnLeftWhenViewingPosts = fresh.feedOnLeftWhenViewingPosts
        duoFeedFraction = fresh.duoFeedFraction
        duoCommunityWidth = fresh.duoCommunityWidth
        showCommunityHeader = fresh.showCommunityHeader
        showCommunityIcons = fresh.showCommunityIcons
        selfTextPreviewLines = fresh.selfTextPreviewLines
        linkDescriptionLines = fresh.linkDescriptionLines
        showPostFlair = fresh.showPostFlair
        blurSpoilers = fresh.blurSpoilers
        blurNSFWMedia = fresh.blurNSFWMedia
        showPostSummaries = fresh.showPostSummaries
        showCommentSummaries = fresh.showCommentSummaries
        automaticVisibleSummaries = fresh.automaticVisibleSummaries
        automaticCommentSummaries = fresh.automaticCommentSummaries
        keyExcerptsFallback = fresh.keyExcerptsFallback
        cacheSummaries = fresh.cacheSummaries
        summaryProvider = fresh.summaryProvider
        summaryEndpoint = fresh.summaryEndpoint
        summaryModel = fresh.summaryModel
        autoplayVideo = fresh.autoplayVideo
        playFeedVideoAudio = fresh.playFeedVideoAudio
        enableLiveText = fresh.enableLiveText
        hideSeenPosts = fresh.hideSeenPosts
        autoMarkSeenWhileScrolling = fresh.autoMarkSeenWhileScrolling
        showFilterCount = fresh.showFilterCount
        wifiDataMode = fresh.wifiDataMode
        cellularDataMode = fresh.cellularDataMode
        respectSystemLowDataMode = fresh.respectSystemLowDataMode
        respectLowPowerMode = fresh.respectLowPowerMode
        imageCacheLimitMB = fresh.imageCacheLimitMB
        mediaExportCleanup = fresh.mediaExportCleanup
        defaultPostSort = fresh.defaultPostSort
        defaultTopTime = fresh.defaultTopTime
        defaultCommentSort = fresh.defaultCommentSort
        rememberSortPerCommunity = fresh.rememberSortPerCommunity
        rememberSortPerMultireddit = fresh.rememberSortPerMultireddit
        rememberCommentSortPerCommunity = fresh.rememberCommentSortPerCommunity
        openExternalLinks = fresh.openExternalLinks
        preferReaderMode = fresh.preferReaderMode
        openRedditLinksInOctonaut = fresh.openRedditLinksInOctonaut
        detectCopiedRedditLinks = fresh.detectCopiedRedditLinks
        startupTab = fresh.startupTab
        startupPostsDestination = fresh.startupPostsDestination
        restoreLastScreen = fresh.restoreLastScreen
        refreshVisibleFeedOnLaunch = fresh.refreshVisibleFeedOnLaunch
        showUsernameInAccountTab = fresh.showUsernameInAccountTab
        confirmAccountSwitchWhileComposing = fresh.confirmAccountSwitchWhileComposing
        refreshAccountIdentityOnForegroundHours = fresh.refreshAccountIdentityOnForegroundHours
        collectLocalUsageStatistics = fresh.collectLocalUsageStatistics
        theme = fresh.theme
        pureBlackBackground = fresh.pureBlackBackground
        tintFollowsCommunity = fresh.tintFollowsCommunity
        gestureHaptics = fresh.gestureHaptics
        configurationRevision = 0
        filterRevision = 0
    }

    func removeAllData() {
        if let feedCloud {
            for key in feedCloud.values.keys {
                feedCloud.removeObject(forKey: key)
            }
            _ = feedCloud.synchronize()
        }

        applyingCloudFeeds = true
        allCustomFeeds = []
        applyingCloudFeeds = false
        feedVersions = [:]
        customFeedSyncStatus = "Syncs with iCloud when available."

        for key in defaults.dictionaryRepresentation().keys {
            defaults.removeObject(forKey: key)
        }
        resetToDefaults()
    }

    /// Applies availability-based defaults only when the user has not already
    /// chosen whether summary cards should be shown.
    func applySummaryVisibilityDefaults(modelAvailable: Bool) {
        if defaults.object(forKey: Keys.showPostSummaries) == nil {
            showPostSummaries = modelAvailable
        }
        if defaults.object(forKey: Keys.showCommentSummaries) == nil {
            showCommentSummaries = modelAvailable
        }
    }

    private func persist(_ value: Any, key: String) { defaults.set(value, forKey: key) }
    private func persistCodable<T: Encodable>(_ value: T, key: String) { defaults.set(try? JSONEncoder().encode(value), forKey: key) }

    private enum Keys {
        static let feedLayout = "appearance.feedLayout"
        static let compactThumbnailSide = "appearance.compactThumbnailSide"
        static let useSplitViewOnIPad = "appearance.useSplitViewOnIPad"
        static let showBottomNavigationOnLargeScreens = "appearance.showBottomNavigationOnLargeScreens"
        static let feedOnLeftWhenViewingPosts = "appearance.feedOnLeftWhenViewingPosts"
        static let duoFeedFraction = "appearance.duoFeedFraction"
        static let duoCommunityWidth = "appearance.duoCommunityWidth"
        static let showCommunityHeader = "appearance.showCommunityHeader"
        static let showCommunityIcons = "appearance.showCommunityIcons"
        static let selfTextPreviewLines = "appearance.selfTextPreviewLines"
        static let linkDescriptionLines = "appearance.linkDescriptionLines"
        static let showPostFlair = "appearance.showPostFlair"
        static let blurSpoilers = "appearance.blurSpoilers"
        static let blurNSFWMedia = "appearance.blurNSFWMedia"
        static let showPostSummaries = "appearance.showPostSummaries"
        static let showCommentSummaries = "appearance.showCommentSummaries"
        static let automaticVisibleSummaries = "intelligence.automaticVisibleSummaries"
        static let automaticCommentSummaries = "intelligence.automaticCommentSummaries"
        static let keyExcerptsFallback = "intelligence.keyExcerptsFallback"
        static let cacheSummaries = "intelligence.cacheSummaries"
        static let summaryProvider = "intelligence.summaryProvider"
        static let summaryEndpoint = "intelligence.summaryEndpoint"
        static let summaryModel = "intelligence.summaryModel"
        static let autoplayVideo = "appearance.autoplayVideo"
        static let playFeedVideoAudio = "appearance.playFeedVideoAudio"
        static let enableLiveText = "appearance.enableLiveText"
        static let hideSeenPosts = "filters.hideSeenPosts"
        static let autoMarkSeenWhileScrolling = "filters.autoMarkSeenWhileScrolling"
        static let showFilterCount = "filters.showFilterCount"
        static let wifiDataMode = "data.wifiMode"
        static let cellularDataMode = "data.cellularMode"
        static let respectSystemLowDataMode = "data.respectSystemLowDataMode"
        static let respectLowPowerMode = "data.respectLowPowerMode"
        static let imageCacheLimitMB = "data.imageCacheLimitMB"
        static let mediaExportCleanup = "data.mediaExportCleanup"
        static let defaultPostSort = "sorting.defaultPostSort"
        static let defaultTopTime = "sorting.defaultTopTime"
        static let defaultCommentSort = "sorting.defaultCommentSort"
        static let rememberSortPerCommunity = "sorting.rememberSortPerCommunity"
        static let rememberSortPerMultireddit = "sorting.rememberSortPerMultireddit"
        static let rememberCommentSortPerCommunity = "sorting.rememberCommentSortPerCommunity"
        static let openExternalLinks = "links.openExternalLinks"
        static let preferReaderMode = "links.preferReaderMode"
        static let openRedditLinksInOctonaut = "links.openRedditLinksInOctonaut"
        static let detectCopiedRedditLinks = "links.detectCopiedRedditLinks"
        static let startupTab = "startup.tab"
        static let startupPostsDestination = "startup.postsDestination"
        static let restoreLastScreen = "startup.restoreLastScreen"
        static let refreshVisibleFeedOnLaunch = "startup.refreshVisibleFeedOnLaunch"
        /// Named for the `@AppStorage` key this setting used before it moved
        /// here, so an existing choice carries over.
        static let showUsernameInAccountTab = "appearance.showUsername"
        static let confirmAccountSwitchWhileComposing = "accounts.confirmSwitchWhileComposing"
        static let refreshAccountIdentityOnForegroundHours = "accounts.refreshIdentityHours"
        static let collectLocalUsageStatistics = "privacy.collectLocalUsageStatistics"
        static let theme = "theme.choice"
        static let pureBlackBackground = "theme.pureBlackBackground"
        static let tintFollowsCommunity = "theme.tintFollowsCommunity"
        static let gestureHaptics = "gestures.haptics"
    }
}

/// Locally saved feeds do not change Reddit subscriptions.
struct CustomFeed: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var communities: [String]
    // Empty means created while signed out; nil means an older feed with no owner recorded.
    var ownerUsername: String? = ""

    var descriptor: FeedDescriptorModel {
        FeedDescriptorModel(kind: .custom, name: name, customFeedID: id, communities: communities)
    }

    static func communityName(_ input: String) -> String? {
        var name = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if name.hasPrefix("/r/") { name.removeFirst(3) }
        else if name.hasPrefix("r/") { name.removeFirst(2) }
        guard !name.isEmpty, name.count <= 21,
              name.range(of: "^[a-z0-9_]+$", options: .regularExpression) != nil,
              !["all", "popular"].contains(name) else { return nil }
        return name
    }
}

/// One iCloud key per feed avoids conflicts between edits to unrelated feeds.
struct CustomFeedSyncRecord: Codable, Equatable {
    let id: UUID
    var feed: CustomFeed?
    let modifiedAt: TimeInterval
    var revision = UUID().uuidString

    static func key(for id: UUID) -> String { "customFeed.v1.\(id.uuidString)" }

    var isValid: Bool {
        guard modifiedAt.isFinite else { return false }
        guard let feed else { return true } // A nil feed is a persistent deletion record.
        return feed.id == id && !feed.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !feed.communities.isEmpty
            && feed.communities.allSatisfy { CustomFeed.communityName($0) != nil }
    }

    func isNewer(than other: Self) -> Bool {
        modifiedAt == other.modifiedAt ? revision > other.revision : modifiedAt > other.modifiedAt
    }
}

@MainActor
protocol CustomFeedCloudStore {
    var values: [String: Data] { get }
    func set(_ data: Data, forKey key: String)
    func removeObject(forKey key: String)
    func synchronize() -> Bool
}

@MainActor
private final class ICloudCustomFeedStore: CustomFeedCloudStore {
    private let store = NSUbiquitousKeyValueStore.default
    var values: [String: Data] {
        store.dictionaryRepresentation.reduce(into: [:]) { result, entry in
            if entry.key.hasPrefix("customFeed.v1."), let data = entry.value as? Data {
                result[entry.key] = data
            }
        }
    }
    func set(_ data: Data, forKey key: String) { store.set(data, forKey: key) }
    func removeObject(forKey key: String) { store.removeObject(forKey: key) }
    func synchronize() -> Bool { store.synchronize() }
}
