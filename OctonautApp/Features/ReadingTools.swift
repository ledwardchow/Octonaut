import SwiftUI
import Translation

enum ReadingText {
    static func plain(_ markdown: String) -> String {
        RedditPostMarkdown.blocks(from: markdown).compactMap { block -> String? in
            switch block {
            case .text(let value): return String(RedditPostMarkdown.attributedString(from: value).characters)
            case .table(let table): return ([table.headers] + table.rows).map { $0.joined(separator: " ") }.joined(separator: "\n")
            case .image, .gallery: return nil
            }
        }.joined(separator: "\n\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func post(_ post: PostCardModel) -> String {
        [post.title, plain(post.body)].filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

struct CommentMatch: Identifiable {
    let id: String
    let author: String
    let text: String
    let path: [String]

    static func index(_ nodes: [CommentCardModel], path: [String] = []) -> [Self] {
        var result = [Self]()
        for node in nodes where !node.isMoreNode {
            let branch = path + [node.id]
            if !node.isDeleted {
                result.append(Self(id: node.id, author: node.author, text: ReadingText.plain(node.body), path: branch))
            }
            result += index(node.children, path: branch)
        }
        return result
    }

    func matches(_ query: String) -> Bool {
        author.localizedStandardContains(query) || text.localizedStandardContains(query)
    }
}

private struct CommentFinder: View {
    let store: OctonautFeatureStore
    let select: (CommentMatch) -> Void
    @State private var query = ""
    @State private var entries: [CommentMatch] = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let results = term.isEmpty ? entries : entries.filter { $0.matches(term) }
        NavigationStack {
            List(results) { match in
                Button {
                    select(match)
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("u/\(match.author)").font(.caption.bold()).foregroundStyle(.secondary)
                        Text(match.text).lineLimit(5)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            .overlay {
                if results.isEmpty { ContentUnavailableView.search(text: term) }
            }
            .searchable(text: $query, prompt: "Text or author in loaded comments")
            .navigationTitle("Search comments")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
        }
        .onAppear { entries = CommentMatch.index(store.comments) }
#if os(macOS)
        .frame(minWidth: 450, minHeight: 440)
#endif
    }
}

@Observable @MainActor
final class ReadingTools {
    var searching = false
    var translating = false
    var text = ""
    var selection: CommentMatch?

    func translate(_ value: String) {
        text = value
        translating = !value.isEmpty
    }
}

struct CommentNavigation: ViewModifier {
    let store: OctonautFeatureStore
    @Bindable var tools: ReadingTools
    @State private var topID: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scrollPosition(id: $topID, anchor: .top)
            .translationPresentation(isPresented: $tools.translating, text: tools.text)
            .sheet(isPresented: $tools.searching, onDismiss: {
                guard let match = tools.selection else { return }
                tools.selection = nil
                store.revealComment(path: match.path)
                topID = match.id
            }) {
                CommentFinder(store: store) { tools.selection = $0 }
            }
            .overlay(alignment: .bottomTrailing) {
                let ids = store.comments.filter { !$0.isMoreNode }.map(\.id)
                if ids.count > 1 {
                    let current = store.threadIndex(at: topID)
                    HStack(spacing: 0) {
                        jump("Previous thread", icon: "chevron.up", ids: ids, index: current - 1)
                        jump("Next thread", icon: "chevron.down", ids: ids, index: current + 1)
                    }
                    .background(.regularMaterial, in: Capsule())
                    .shadow(color: .black.opacity(0.12), radius: 3)
                    .padding(12)
                }
            }
    }

    private func jump(_ title: LocalizedStringKey, icon: String, ids: [String], index: Int) -> some View {
        Button {
            guard ids.indices.contains(index) else { return }
            withAnimation(reduceMotion ? nil : .snappy) { topID = ids[index] }
        } label: {
            Image(systemName: icon)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .help(Text(title))
        .disabled(!ids.indices.contains(index))
    }
}
