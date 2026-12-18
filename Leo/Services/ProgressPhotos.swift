import UIKit

/// Progress photos for a weigh-in, kept on this phone only (not synced).
enum ProgressPhotos {
    private static var root: URL {
        URL.documentsDirectory.appending(path: "ProgressPhotos", directoryHint: .isDirectory)
    }

    private static func folder(_ id: UUID) -> URL {
        root.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    static func files(for id: UUID) -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder(id), includingPropertiesForKeys: [.creationDateKey])) ?? []
        return urls.filter { $0.pathExtension == "jpg" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func add(_ data: Data, to id: UUID) {
        guard let image = UIImage(data: data) else { return }
        // Shrink to at most 1600 px on the long side to save space.
        let scale = min(1, 1600 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let resized = UIGraphicsImageRenderer(size: size).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        guard let jpeg = resized.jpegData(compressionQuality: 0.8) else { return }
        try? FileManager.default.createDirectory(at: folder(id), withIntermediateDirectories: true)
        let name = "\(Int(Date.now.timeIntervalSince1970 * 1000))-\(UUID().uuidString.prefix(4)).jpg"
        try? jpeg.write(to: folder(id).appending(path: name), options: [.atomic, .completeFileProtection])
    }

    static func remove(_ url: URL) {
        try? FileManager.default.removeItem(at: url)
    }

    static func removeAll(for id: UUID) {
        try? FileManager.default.removeItem(at: folder(id))
    }
}
