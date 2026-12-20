import CoreGraphics
import Foundation
import ImageIO

/// The sleigh's images decoded from the embedded masks (spec 049 FR-010,
/// plan D6): the four gallop frames, or the static silhouette alone when a
/// frame cannot be decoded, or nothing when neither can, so the sleigh is
/// skipped silently (edge case "Santa artwork missing or unreadable").
enum SantaArtwork {
    /// Decoded once, on first use, on the main actor.
    @MainActor static let images: [CGImage]? = images(frames: SantaArtworkData.gallopFrames,
                                                      fallback: SantaArtworkData.staticFallback)

    /// One mask from its base64 PNG, nil when it cannot be read (spec 049
    /// FR-010).
    static func decode(_ base64: String) -> CGImage? {
        guard let data = Data(base64Encoded: base64),
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetCount(source) > 0 else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }

    /// The gallop frames when all decode, else the fallback alone, else nil
    /// (spec 049 FR-010).
    static func images(frames: [String], fallback: String) -> [CGImage]? {
        let decoded = frames.compactMap(decode)
        if !decoded.isEmpty, decoded.count == frames.count {
            return decoded
        }
        return decode(fallback).map { [$0] }
    }
}
