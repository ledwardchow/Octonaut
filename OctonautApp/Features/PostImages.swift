import ImageIO
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct PostPhoto: Identifiable, Sendable {
    let id = UUID()
    let jpeg: Data
    let thumbnail: CGImage

    // Decode one still frame with orientation applied. A fresh JPEG contains no source GPS metadata.
    static func prepare(_ data: Data) throws -> Self {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { throw ImagePostError.invalid }
        func thumbnail(_ size: Int) -> CGImage? {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: size
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        }
        let bytes = NSMutableData()
        guard let image = thumbnail(4096), let preview = thumbnail(400),
              let target = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw ImagePostError.invalid }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(target), bytes.length <= 20_000_000 else { throw ImagePostError.invalid }
        return Self(jpeg: bytes as Data, thumbnail: preview)
    }
}

@MainActor @Observable
final class PostPhotos {
    var photos: [PostPhoto] = []
    var loading = false
    var error: String?
    var ready: Bool { !loading && !photos.isEmpty && error == nil }

    func add(_ items: [PhotosPickerItem]) {
        guard !loading, !items.isEmpty else { return }
        loading = true
        error = nil
        Task {
            defer { loading = false }
            var added: [PostPhoto] = []
            var size = photos.reduce(0) { $0 + $1.jpeg.count }
            do {
                for item in items {
                    guard let data = try await item.loadTransferable(type: Data.self) else { throw ImagePostError.invalid }
                    let photo = try await Task.detached(priority: .userInitiated) { try PostPhoto.prepare(data) }.value
                    size += photo.jpeg.count
                    guard size <= 80_000_000 else {
                        self.error = "Select fewer photos. The gallery exceeds 80 MB."
                        return
                    }
                    added.append(photo)
                }
                photos += added
            } catch {
                self.error = "Couldn’t read the selection. Try smaller still images."
            }
        }
    }

    func submission(community: String, title: String, text: String, sendReplies: Bool) -> ImageSubmission {
        ImageSubmission(community: IDNormalization.community(community),
                        title: title.trimmingCharacters(in: .whitespacesAndNewlines),
                        text: text, sendReplies: sendReplies, images: photos.map(\.jpeg))
    }
}

struct PostPhotoPicker: View {
    let model: PostPhotos
    var preview = false
    @State private var selection: [PhotosPickerItem] = []

    var body: some View {
        if !model.photos.isEmpty {
            ScrollView(.horizontal) {
                HStack {
                    ForEach(Array(model.photos.enumerated()), id: \.element.id) { index, photo in
                        VStack {
                            Image(decorative: photo.thumbnail, scale: 1)
                                .resizable().scaledToFit()
                                .frame(width: preview ? 240 : 110, height: preview ? 240 : 110)
                                .accessibilityLabel("Photo \(index + 1)")
                            if !preview {
                                HStack {
                                    Button("Move earlier", systemImage: "chevron.left") {
                                        model.photos.swapAt(index, index - 1)
                                    }.disabled(index == 0)
                                    Button("Remove photo", systemImage: "trash", role: .destructive) {
                                        model.photos.remove(at: index)
                                        model.error = nil
                                    }
                                    Button("Move later", systemImage: "chevron.right") {
                                        model.photos.swapAt(index, index + 1)
                                    }.disabled(index + 1 == model.photos.count)
                                }.labelStyle(.iconOnly).buttonStyle(.borderless)
                            }
                        }
                    }
                }
            }.disabled(model.loading)
        }
        if !preview {
            if model.loading {
                ProgressView("Preparing photos…")
            } else if model.photos.count < 20 {
                let count = model.photos.count
                PhotosPicker(selection: $selection, maxSelectionCount: 20 - model.photos.count,
                             selectionBehavior: .ordered, matching: .images) {
                    Label("Add photos (\(count)/20)", systemImage: "photo.on.rectangle")
                }
                .onChange(of: selection) { _, value in
                    guard !value.isEmpty else { return }
                    selection = []
                    model.add(value)
                }
            }
            if let error = model.error {
                Text(error).foregroundStyle(.red)
                Button("Dismiss") { model.error = nil }
            }
            Text("Still photos are sent as JPEGs. Reselect photos when reopening a draft.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
