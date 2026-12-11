import Foundation
import Testing
import TagLibAudioMetadata

/// R18/F-13: Basic artwork is intentionally single-image. A new Basic image
/// replaces the whole embedded collection, clearing removes it all, and an
/// unrelated Basic edit leaves existing multi-image collections untouched.
struct F13BasicArtworkTests {
    private static func seedMultiArtwork(at url: URL, ext: String) throws -> (front: Data, back: Data, replacement: Data) {
        let front = try Data(contentsOf: HardeningFixture.url("jpg", name: "testCover"))
        var back = front
        back.append(0)
        var replacement = front
        replacement.append(1)
        let container = ext == "mp3" ? "id3v2" : "mp4"
        try TagLibMetadataManager.writeStructuredMetadataWithVerification(
            StructuredMetadata(artwork: [
                .init(container: container, pictureTypeCode: 3, mimeType: "image/jpeg",
                      description: "Front", data: front),
                .init(container: container, pictureTypeCode: 4, mimeType: "image/jpeg",
                      description: "Back", data: back),
            ]),
            to: url
        )
        let seeded = try TagLibMetadataManager.readStructuredMetadataResult(from: url).artwork
        #expect(seeded.count == 2)
        #expect(Set(seeded.map(\.data)) == Set([front, back]))
        return (front, back, replacement)
    }

    @Test(arguments: ["mp3", "m4a"])
    func basicReplacementOwnsTheWholeCollection(_ ext: String) throws {
        try HardeningFixture.withCopy(ext, name: "testAudioFile") { url in
            let (_, _, replacement) = try Self.seedMultiArtwork(at: url, ext: ext)
            var basic = try TagLibMetadataManager.readMetadataResult(from: url)
            basic.artworkData = replacement
            try TagLibMetadataManager.replaceBasicMetadata(basic, to: url)

            let after = try TagLibMetadataManager.readStructuredMetadataResult(from: url).artwork
            #expect(after.count == 1)
            #expect(after.first?.data == replacement)
        }
    }

    @Test(arguments: ["mp3", "m4a"])
    func basicUpdateReplacementOwnsTheWholeCollection(_ ext: String) throws {
        try HardeningFixture.withCopy(ext, name: "testAudioFile") { url in
            let (_, _, replacement) = try Self.seedMultiArtwork(at: url, ext: ext)
            try TagLibMetadataManager.updateBasicMetadata(at: url) { metadata in
                metadata.artworkData = replacement
            }

            let after = try TagLibMetadataManager.readStructuredMetadataResult(from: url).artwork
            #expect(after.count == 1)
            #expect(after.first?.data == replacement)
        }
    }

    @Test(arguments: ["mp3", "m4a"])
    func basicClearingRemovesTheWholeCollection(_ ext: String) throws {
        try HardeningFixture.withCopy(ext, name: "testAudioFile") { url in
            _ = try Self.seedMultiArtwork(at: url, ext: ext)
            var basic = try TagLibMetadataManager.readMetadataResult(from: url)
            basic.artworkData = nil
            basic.artworkMIMEType = nil
            try TagLibMetadataManager.replaceBasicMetadata(basic, to: url)

            #expect(try TagLibMetadataManager.readStructuredMetadataResult(from: url).artwork.isEmpty)
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).artworkData == nil)
        }
    }

    @Test(arguments: ["mp3", "m4a"])
    func unrelatedBasicEditPreservesExistingMultiArtwork(_ ext: String) throws {
        try HardeningFixture.withCopy(ext, name: "testAudioFile") { url in
            let (front, back, _) = try Self.seedMultiArtwork(at: url, ext: ext)
            try TagLibMetadataManager.updateBasicMetadata(at: url) { metadata in
                metadata.title = "Unrelated Basic edit"
            }

            let after = try TagLibMetadataManager.readStructuredMetadataResult(from: url).artwork
            #expect(after.count == 2)
            #expect(Set(after.map(\.data)) == Set([front, back]))
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).title == "Unrelated Basic edit")
        }
    }
}
