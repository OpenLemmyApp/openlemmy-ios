import AVFoundation
import OpenLemmyKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// A picture or video uploaded to the account's instance, ready to go into a text.
struct Attachment: Equatable {
    let upload: UploadedImage
    let isVideo: Bool

    /// What goes into the text: pictures show inline, videos as their link (which the app
    /// and Lemmy's web page play).
    var markdown: String {
        isVideo ? upload.url.absoluteString : "![](\(upload.url.absoluteString))"
    }

    static func == (lhs: Attachment, rhs: Attachment) -> Bool { lhs.upload.url == rhs.upload.url }
}

/// Uploads what was picked, with the same privacy rules everywhere: photos are redrawn so no
/// location or camera details go along, videos are copied without their metadata.
enum AttachmentUpload {
    enum Failure: LocalizedError {
        case unreadable

        var errorDescription: String? {
            String(localized: "This file can't be attached. Pictures and videos can.")
        }
    }

    static func upload(_ item: PhotosPickerItem, using client: any LemmyClient) async throws -> Attachment {
        if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
            guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { throw Failure.unreadable }
            defer { try? FileManager.default.removeItem(at: movie.url) }
            return try await uploadVideo(at: movie.url, using: client)
        }
        guard let data = try await item.loadTransferable(type: Data.self) else { throw Failure.unreadable }
        let isGIF = item.supportedContentTypes.contains { $0.conforms(to: .gif) }
        return try await uploadPicture(data, isGIF: isGIF, using: client)
    }

    /// A file from the Files app.
    static func upload(fileAt url: URL, using client: any LemmyClient) async throws -> Attachment {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let type = UTType(filenameExtension: url.pathExtension)
        if type?.conforms(to: .movie) == true {
            // Copy out first: the file may be gone from reach once the scope ends.
            let copy = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + "." + url.pathExtension)
            try FileManager.default.copyItem(at: url, to: copy)
            defer { try? FileManager.default.removeItem(at: copy) }
            return try await uploadVideo(at: copy, using: client)
        }
        guard type?.conforms(to: .image) == true else { throw Failure.unreadable }
        let data = try Data(contentsOf: url)
        return try await uploadPicture(data, isGIF: type?.conforms(to: .gif) == true, using: client)
    }

    /// A picture the app drew itself (the My Lemming card).
    static func upload(png data: Data, using client: any LemmyClient) async throws -> Attachment {
        try await uploadPicture(data, isGIF: false, using: client)
    }

    private static func uploadPicture(_ data: Data, isGIF: Bool, using client: any LemmyClient) async throws -> Attachment {
        // A GIF would lose its animation if redrawn; GIFs carry no location data.
        if isGIF {
            let image = try await client.uploadImage(data, filename: "image.gif", mimeType: "image/gif")
            return Attachment(upload: image, isVideo: false)
        }
        let prepared = try await Task.detached(priority: .userInitiated) {
            try ImagePreparation.prepare(data)
        }.value
        let image = try await client.uploadImage(prepared.data, filename: prepared.filename, mimeType: prepared.mimeType)
        return Attachment(upload: image, isVideo: false)
    }

    private static func uploadVideo(at url: URL, using client: any LemmyClient) async throws -> Attachment {
        let clean = try await withoutMetadata(url)
        defer { try? FileManager.default.removeItem(at: clean) }
        let data = try Data(contentsOf: clean)
        let video = try await client.uploadImage(data, filename: "video.mp4", mimeType: "video/mp4")
        return Attachment(upload: video, isVideo: true)
    }

    /// A copy of the video as MP4 without location, device or date details. The picture and
    /// sound are copied as they are, not re-encoded.
    static func withoutMetadata(_ url: URL) async throws -> URL {
        // Only a file already on the phone: a web address would be fetched around Tor.
        guard url.isFileURL else { throw Failure.unreadable }
        let asset = AVURLAsset(url: url)
        guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw Failure.unreadable
        }
        export.metadata = []
        export.metadataItemFilter = .forSharing()
        export.shouldOptimizeForNetworkUse = true
        let output = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + ".mp4")
        try await export.export(to: output, as: .mp4)
        return output
    }
}

/// A video from the photo library, copied to a temporary file.
struct PickedMovie: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let copy = FileManager.default.temporaryDirectory
                .appending(path: UUID().uuidString + "." + received.file.pathExtension)
            try FileManager.default.copyItem(at: received.file, to: copy)
            return PickedMovie(url: copy)
        }
    }
}

/// The paperclip: picks a photo, video or file and uploads it to the instance.
struct AttachButton: View {
    /// Offers the My Lemming card too (in chats), when there is a lemming.
    var offersLemmingCard = false
    let onAttach: (Attachment) -> Void

    @Environment(AppModel.self) private var app
    @State private var showsPhotos = false
    @State private var showsFiles = false
    @State private var item: PhotosPickerItem?
    @State private var isUploading = false
    @State private var error: String?

    var body: some View {
        Menu {
            Button("Photo or video", systemImage: "photo.on.rectangle") { showsPhotos = true }
            Button("File", systemImage: "folder") { showsFiles = true }
            if offersLemmingCard, LemmingLook.decode(UserDefaults.standard.data(forKey: LemmingPrefs.key) ?? Data()) != nil {
                Button("My lemming card", systemImage: "rectangle.portrait.on.rectangle.portrait") {
                    let accounts = app.accounts.accounts
                    run { client in
                        guard let png = LemmingPrefs.savedCardPNG(accounts: accounts) else {
                            throw AttachmentUpload.Failure.unreadable
                        }
                        return try await AttachmentUpload.upload(png: png, using: client)
                    }
                }
            }
        } label: {
            Group {
                if isUploading {
                    ProgressView()
                } else {
                    Image(systemName: "paperclip")
                        .font(.title3)
                }
            }
            .frame(width: 28, height: 28)
        }
        .disabled(isUploading)
        .accessibilityLabel(isUploading ? "Uploading…" : "Attach")
        .photosPicker(isPresented: $showsPhotos, selection: $item,
                      matching: .any(of: [.images, .videos]), photoLibrary: .shared())
        .fileImporter(isPresented: $showsFiles, allowedContentTypes: [.image, .movie]) { result in
            guard case let .success(url) = result else { return }
            run { try await AttachmentUpload.upload(fileAt: url, using: $0) }
        }
        .onChange(of: item) { _, picked in
            guard let picked else { return }
            item = nil
            run { try await AttachmentUpload.upload(picked, using: $0) }
        }
        .alert("Couldn't attach", isPresented: .init(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private func run(_ work: @escaping (any LemmyClient) async throws -> Attachment) {
        guard let client = app.client else { return }
        isUploading = true
        Task {
            defer { isUploading = false }
            do {
                onAttach(try await work(client))
            } catch {
                self.error = error.shownMessage
            }
        }
    }
}
