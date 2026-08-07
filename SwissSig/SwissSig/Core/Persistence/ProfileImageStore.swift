import SwiftUI
import Combine
import UIKit

/// The reader's own photo, when they have chosen one instead of an illustrated avatar.
///
/// Kept as a file rather than in UserDefaults: defaults are loaded whole on every launch
/// and are the wrong place for image data. Cleared alongside everything else when someone
/// signs out, so the next person on a shared phone does not inherit their face.
@MainActor
final class ProfileImageStore: ObservableObject {
    @Published private(set) var image: UIImage?

    private let fileURL: URL
    /// Stored no larger than this on the long edge. The largest place it is ever drawn is
    /// a 116pt circle, so keeping a full camera-resolution original would cost megabytes
    /// to save nothing visible.
    private let maxDimension: CGFloat = 512

    init(fileName: String = "profile_avatar.jpg") {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
        self.fileURL = (documents ?? FileManager.default.temporaryDirectory).appendingPathComponent(fileName)
        load()
    }

    var hasCustomImage: Bool { image != nil }

    func save(_ newImage: UIImage) {
        let resized = downscaled(newImage)
        image = resized

        guard let data = resized.jpegData(compressionQuality: 0.85) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    func clear() {
        image = nil
        try? FileManager.default.removeItem(at: fileURL)
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        image = UIImage(data: data)
    }

    /// Also normalises orientation — a photo taken in portrait carries an EXIF rotation
    /// that `Image(uiImage:)` honours but a naive crop does not, which is a classic way
    /// for a profile picture to end up sideways.
    private func downscaled(_ source: UIImage) -> UIImage {
        let longEdge = max(source.size.width, source.size.height)
        let scale = longEdge > maxDimension ? maxDimension / longEdge : 1
        let target = CGSize(width: source.size.width * scale, height: source.size.height * scale)

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            source.draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
