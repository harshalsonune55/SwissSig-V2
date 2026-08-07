import SwiftUI
import UIKit

/// Two colours pulled from an article's photo, used to light the space around the card.
struct AmbientPalette: Equatable {
    let primary: Color
    let secondary: Color

    /// Used before an image resolves and for articles with no photo at all.
    static let neutral = AmbientPalette(
        primary: Color(hex: 0x2A2F3A),
        secondary: Color(hex: 0x14161B)
    )
}

/// Shared, in-memory store for article photos and the ambient palette derived from
/// them. The card and the backdrop ask for the same URL, so the image is downloaded and
/// analysed exactly once and both get the cached result.
@MainActor
final class ArticleImageStore {
    static let shared = ArticleImageStore()

    /// Why a photo did not arrive, which is not the same question as whether it did.
    ///
    /// The feed drops a card whose image cannot be shown, so "no image" has to distinguish
    /// a URL that will never work from a reader who has walked into a lift. Treating both
    /// as failure would silently burn the whole deck the moment the connection dropped.
    enum LoadResult {
        case loaded(UIImage)
        /// The URL will not produce an image however often it is asked: a 4xx, or bytes
        /// that are not a decodable image.
        case unusable
        /// The attempt failed for a reason that may not recur — offline, timeout, 5xx.
        case transient
    }

    private var images: [URL: UIImage] = [:]
    private var palettes: [URL: AmbientPalette] = [:]
    private var inFlight: [URL: Task<LoadResult, Never>] = [:]

    /// Bounded so a long swiping session can't grow the cache without limit.
    private let cacheLimit = 60
    private var insertionOrder: [URL] = []

    private init() {}

    func cachedImage(for url: URL) -> UIImage? { images[url] }

    func load(for url: URL) async -> LoadResult {
        if let cached = images[url] { return .loaded(cached) }
        if let running = inFlight[url] { return await running.value }

        let task = Task<LoadResult, Never> {
            do {
                let (data, response) = try await URLSession.shared.data(from: url)
                guard let http = response as? HTTPURLResponse else { return .transient }
                guard (200..<300).contains(http.statusCode) else {
                    // A 4xx says the URL itself is wrong; a 5xx says the publisher's CDN is
                    // having a bad minute and may well serve the same photo next time.
                    return (400..<500).contains(http.statusCode) ? .unusable : .transient
                }
                guard let image = UIImage(data: data) else { return .unusable }
                return .loaded(image)
            } catch {
                // Offline, DNS failure, timeout: the story is fine, the connection isn't.
                return .transient
            }
        }
        inFlight[url] = task
        let result = await task.value
        inFlight[url] = nil

        if case .loaded(let image) = result {
            store(image, for: url)
        }
        return result
    }

    /// Convenience for callers that only care whether a photo arrived — the ambient
    /// backdrop has nothing to do differently for a broken URL versus a dropped connection.
    func image(for url: URL) async -> UIImage? {
        guard case .loaded(let image) = await load(for: url) else { return nil }
        return image
    }

    func palette(for url: URL) async -> AmbientPalette? {
        if let cached = palettes[url] { return cached }
        guard let image = await image(for: url) else { return nil }
        let palette = PaletteExtractor.palette(from: image)
        palettes[url] = palette
        return palette
    }

    private func store(_ image: UIImage, for url: URL) {
        images[url] = image
        insertionOrder.append(url)
        while insertionOrder.count > cacheLimit {
            let oldest = insertionOrder.removeFirst()
            images[oldest] = nil
            palettes[oldest] = nil
        }
    }
}

enum PaletteExtractor {
    /// Side length of the thumbnail the histogram runs over. 32×32 is 1024 samples —
    /// enough to be representative, cheap enough to do inline while a card animates.
    private static let sampleSize = 32

    static func palette(from image: UIImage) -> AmbientPalette {
        guard let buckets = histogram(of: image), !buckets.isEmpty else { return .neutral }

        // Rank by how much of the image a colour covers, weighted towards vivid colours
        // so a mostly-grey photo with one strong accent still lights the room with the
        // accent rather than the grey.
        let ranked = buckets.sorted { lhs, rhs in
            score(lhs) > score(rhs)
        }

        guard let top = ranked.first else { return .neutral }
        // Prefer a second colour that is visibly different from the first, so the glow
        // has some gradient to it instead of two near-identical tones.
        let second = ranked.dropFirst().first { distance($0, top) > 0.18 } ?? ranked.dropFirst().first ?? top

        return AmbientPalette(
            primary: glowColor(from: top),
            secondary: glowColor(from: second)
        )
    }

    private struct Bucket {
        var count: Int
        var red: Double
        var green: Double
        var blue: Double

        var averageRed: Double { red / Double(count) }
        var averageGreen: Double { green / Double(count) }
        var averageBlue: Double { blue / Double(count) }
    }

    private static func histogram(of image: UIImage) -> [Bucket]? {
        guard let cgImage = image.cgImage else { return nil }

        let side = sampleSize
        let bytesPerRow = side * 4
        var pixels = [UInt8](repeating: 0, count: side * side * 4)

        guard let context = CGContext(
            data: &pixels,
            width: side,
            height: side,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: side, height: side))

        // Quantise to 3 bits per channel: coarse enough to group shades of the same
        // colour together, fine enough to keep distinct colours apart.
        var buckets: [Int: Bucket] = [:]
        for index in stride(from: 0, to: pixels.count, by: 4) {
            let alpha = Double(pixels[index + 3]) / 255
            guard alpha > 0.75 else { continue }

            let red = Double(pixels[index]) / 255
            let green = Double(pixels[index + 1]) / 255
            let blue = Double(pixels[index + 2]) / 255

            // Skip near-black and blown-out white: neither says anything about the
            // photo's mood and both wash the glow out.
            let brightness = max(red, max(green, blue))
            guard brightness > 0.12, brightness < 0.97 else { continue }

            let key = (Int(red * 7) << 6) | (Int(green * 7) << 3) | Int(blue * 7)
            if var existing = buckets[key] {
                existing.count += 1
                existing.red += red
                existing.green += green
                existing.blue += blue
                buckets[key] = existing
            } else {
                buckets[key] = Bucket(count: 1, red: red, green: green, blue: blue)
            }
        }

        return Array(buckets.values)
    }

    private static func score(_ bucket: Bucket) -> Double {
        let saturation = saturation(of: bucket)
        return Double(bucket.count) * (0.35 + saturation)
    }

    private static func saturation(of bucket: Bucket) -> Double {
        let high = max(bucket.averageRed, max(bucket.averageGreen, bucket.averageBlue))
        let low = min(bucket.averageRed, min(bucket.averageGreen, bucket.averageBlue))
        guard high > 0 else { return 0 }
        return (high - low) / high
    }

    private static func distance(_ lhs: Bucket, _ rhs: Bucket) -> Double {
        let dr = lhs.averageRed - rhs.averageRed
        let dg = lhs.averageGreen - rhs.averageGreen
        let db = lhs.averageBlue - rhs.averageBlue
        return (dr * dr + dg * dg + db * db).squareRoot()
    }

    /// Pushes the sampled colour into a range that actually reads as light against the
    /// app's black background: saturation floored so it isn't grey, brightness pinned to
    /// a mid range so it neither disappears nor glares.
    private static func glowColor(from bucket: Bucket) -> Color {
        let color = UIColor(
            red: CGFloat(bucket.averageRed),
            green: CGFloat(bucket.averageGreen),
            blue: CGFloat(bucket.averageBlue),
            alpha: 1
        )

        var hue: CGFloat = 0
        var saturation: CGFloat = 0
        var brightness: CGFloat = 0
        var alpha: CGFloat = 0
        guard color.getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha) else {
            return AmbientPalette.neutral.primary
        }

        return Color(
            hue: Double(hue),
            saturation: Double(min(max(saturation, 0.45), 0.9)),
            brightness: Double(min(max(brightness, 0.5), 0.85))
        )
    }
}
