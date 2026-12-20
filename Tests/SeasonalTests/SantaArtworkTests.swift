import CoreGraphics
import Foundation
import Testing
@testable import Seasonal

/// The embedded artwork and its fallbacks (spec 049 FR-010, edge case
/// "Santa artwork missing or unreadable").
@Suite struct SantaArtworkTests {
    @Test func allFramesDecode() throws {
        #expect(SantaArtworkData.gallopFrames.count == 4)
        for string in SantaArtworkData.gallopFrames + [SantaArtworkData.staticFallback] {
            let image = try #require(SantaArtwork.decode(string))
            #expect(image.height == 96)
            let ratio = Double(image.width) / Double(image.height)
            #expect(ratio >= 3 && ratio <= 4.5)
        }
        #expect(SantaArtwork.images(frames: SantaArtworkData.gallopFrames, fallback: SantaArtworkData.staticFallback)?.count == 4)
    }

    @Test func corruptStringsFallBackOrSkip() {
        #expect(SantaArtwork.decode("not base64 at all") == nil)
        #expect(SantaArtwork.decode("aGVsbG8=") == nil)
        let broken = ["aGVsbG8="] + SantaArtworkData.gallopFrames.dropFirst()
        #expect(SantaArtwork.images(frames: broken, fallback: SantaArtworkData.staticFallback)?.count == 1)
        #expect(SantaArtwork.images(frames: broken, fallback: "aGVsbG8=") == nil)
    }
}
