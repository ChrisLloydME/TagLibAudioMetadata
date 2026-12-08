import Foundation
import Testing
import CTagLibBridge
import TagLibAudioMetadata

/// R15/F-06: the Low-Level FLAC wipe must remove native PICTURE blocks as well
/// as the comment/tag surface, without touching the encoded audio frames.
struct F06FLACWipeTests {
    @Test func lowLevelWipeRemovesPicturesAndTagsButKeepsAudio() throws {
        try HardeningFixture.withCopy("flac", name: "testAudioFile") { url in
            let cover = try Data(contentsOf: HardeningFixture.url("jpg", name: "testCover"))
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                StructuredMetadata(
                    properties: [
                        .init(key: "TITLE", values: ["Wipe title"]),
                        .init(key: "ARTIST", values: ["Wipe artist"]),
                        .init(key: "COMMENT", values: ["Wipe comment"]),
                    ],
                    artwork: [
                        .init(pictureTypeCode: 3, mimeType: "image/jpeg", description: "Front", data: cover),
                    ]
                ),
                to: url,
                includeProperties: true
            )

            let before = try IndependentFLACProbe.read(url)
            #expect(before.comments["TITLE"] == ["Wipe title"])
            #expect(before.comments["ARTIST"] == ["Wipe artist"])
            #expect(before.comments["COMMENT"] == ["Wipe comment"])
            #expect(before.otherBlocks[6]?.count == 1)

            try TagLibMetadataExtractor.wipeMetadata(from: url)

            let after = try IndependentFLACProbe.read(url)
            #expect(after.comments.isEmpty)
            #expect(after.otherBlocks[6] == nil)
            #expect(after.audio == before.audio)

            let reopened = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(reopened.basic.title.isEmpty)
            #expect(reopened.basic.artist.isEmpty)
            #expect(reopened.basic.comment.isEmpty)
            #expect(reopened.structured.artwork.isEmpty)
        }
    }
}
