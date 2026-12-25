import Foundation

enum AccountHealth: String, Codable, Hashable, Sendable {
    case unknown
    case healthy
    case needsLogin
    case validating
    case unavailable
}

enum AccountTransportKind: String, Codable, Hashable, Sendable {
    case webSession
    case oauth
}

enum InboxSection: String, Codable, Hashable, Sendable, CaseIterable {
    case all = "inbox"
    case unread
    case replies = "comments"
    case postReplies = "selfreply"
    case mentions
    case messages
}

struct Account: Codable, Hashable, Sendable, Identifiable {
    let id: AccountID
    var username: String
    var avatarURL: URL?
    var createdAt: Date
    var lastUsedAt: Date?
    var lastValidatedAt: Date?
    var health: AccountHealth
    var transport: AccountTransportKind

    init(
        id: AccountID = AccountID(),
        username: String,
        avatarURL: URL? = nil,
        createdAt: Date = .now,
        lastUsedAt: Date? = nil,
        lastValidatedAt: Date? = nil,
        health: AccountHealth = .unknown,
        transport: AccountTransportKind = .webSession
    ) {
        self.id = id
        self.username = username
        self.avatarURL = avatarURL
        self.createdAt = createdAt
        self.lastUsedAt = lastUsedAt
        self.lastValidatedAt = lastValidatedAt
        self.health = health
        self.transport = transport
    }
}

enum DraftKind: String, Codable, Hashable, Sendable {
    case post
    case comment
    case message
}

struct Draft: Codable, Hashable, Sendable, Identifiable {
    let id: UUID
    var kind: DraftKind
    var accountID: AccountID?
    var target: String?
    var title: String
    var body: String
    // A non-nil string keeps Link mode even while the address is unfinished.
    var link: String?
    var requiresPhotos: Bool?
    var sendReplies: Bool?
    var selectedFlair: Flair?
    var createdAt: Date
    var modifiedAt: Date
    var uploadRecovery: UploadRecovery?

    struct UploadRecovery: Codable, Hashable, Sendable {
        var localFileName: String
        var contentType: String?
        var createdAt: Date
    }

    init(
        id: UUID = UUID(),
        kind: DraftKind,
        accountID: AccountID?,
        target: String? = nil,
        title: String = "",
        body: String = "",
        link: String? = nil,
        requiresPhotos: Bool? = nil,
        sendReplies: Bool? = nil,
        selectedFlair: Flair? = nil,
        createdAt: Date = .now,
        modifiedAt: Date = .now,
        uploadRecovery: UploadRecovery? = nil
    ) {
        self.id = id
        self.kind = kind
        self.accountID = accountID
        self.target = target
        self.title = title
        self.body = body
        self.link = link?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.requiresPhotos = requiresPhotos
        self.sendReplies = sendReplies
        self.selectedFlair = selectedFlair
        self.createdAt = createdAt
        self.modifiedAt = modifiedAt
        self.uploadRecovery = uploadRecovery
    }
}

extension Draft {
    static func newestMatching(
        in drafts: [Draft],
        kind: DraftKind,
        target: String,
        anyTargetWhenEmpty: Bool
    ) -> Draft? {
        drafts
            .filter {
                $0.kind == kind
                    && (anyTargetWhenEmpty && target.isEmpty || ($0.target ?? "") == target)
            }
            .max { $0.modifiedAt < $1.modifiedAt }
    }
}

@MainActor
final class ComposerDraftSession {
    enum Finish {
        case save(Draft)
        case discard
    }

    private let save: (Draft) async throws -> Void
    private let delete: (UUID) async throws -> Void
    private var pendingWrite: Task<Void, Never>?
    private(set) var isClosed = false
    var hasPendingWrite: Bool { pendingWrite != nil }

    init(persistence: any PersistenceStore) {
        self.save = { try await persistence.saveDraft($0) }
        self.delete = { try await persistence.deleteDraft($0) }
    }

    init(
        save: @escaping (Draft) async throws -> Void,
        delete: @escaping (UUID) async throws -> Void
    ) {
        self.save = save
        self.delete = delete
    }

    func schedule(_ draft: Draft?, id: UUID) {
        guard !isClosed else { return }
        let previous = pendingWrite
        previous?.cancel()
        pendingWrite = Task {
            await previous?.value
            do { try await Task.sleep(for: .milliseconds(500)) } catch { return }
            guard !isClosed else { return }
            if let draft {
                try? await save(draft)
            } else {
                try? await delete(id)
            }
        }
    }

    func drain() async {
        let pending = pendingWrite
        pending?.cancel()
        await pending?.value
    }

    func finish(_ operation: Finish, id: UUID) async throws {
        guard !isClosed else { return }
        isClosed = true
        await drain()
        do {
            switch operation {
            case .save(let draft): try await save(draft)
            case .discard: try await delete(id)
            }
        } catch {
            isClosed = false
            throw error
        }
    }
}

struct ExportJob: Hashable, Codable, Sendable, Identifiable {
    let id: UUID
    var progress: Double
    var outputURL: URL?
    var isComplete: Bool
    var cleanupDate: Date?
}
