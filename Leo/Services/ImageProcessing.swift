import UIKit
import ImageIO

/// Shrinks photos before they are stored. Re-encoding as JPEG also drops
/// EXIF metadata such as GPS location.
enum ImageProcessing {
    struct Prepared {
        let photo: Data
        let thumbnail: Data
    }

    static func prepare(_ data: Data) -> Prepared? {
        guard
            let photo = downsampledJPEG(from: data, maxPixelSize: 1600, quality: 0.8),
            let thumbnail = downsampledJPEG(from: data, maxPixelSize: 240, quality: 0.7)
        else { return nil }
        return Prepared(photo: photo, thumbnail: thumbnail)
    }

    static func prepare(_ image: UIImage) -> Prepared? {
        guard let data = image.jpegData(compressionQuality: 0.95) else { return nil }
        return prepare(data)
    }

    private static func downsampledJPEG(from data: Data, maxPixelSize: Int, quality: CGFloat) -> Data? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: quality)
    }
}

extension ImageProcessing {
    /// A smaller JPEG for sending to the estimate service (keeps uploads fast).
    static func estimateJPEG(from data: Data) -> Data? {
        downsampledJPEGForUpload(from: data)
    }

    private static func downsampledJPEGForUpload(from data: Data) -> Data? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024,
        ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: image).jpegData(compressionQuality: 0.7)
    }
}
