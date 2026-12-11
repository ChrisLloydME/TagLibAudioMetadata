import Foundation
import Testing
import CTagLibBridge
@testable import TagLibAudioMetadata

struct APEFrontArtworkTests {
    private final class StageFlag: @unchecked Sendable {
        var staged = false
    }

    @Test(arguments: ["ape", "mpc", "wv"])
    func frontDescriptionAndReplacementContracts(_ ext: String) throws {
        try ContractFixture.withCopy(ext, name: ext == "wv" ? "testAudioFile" : "hardening") { url in
            let audio = try HardeningFixture.apeState(Data(contentsOf: url)).audio
            let cover = try Data(contentsOf: HardeningFixture.url("jpg", name: "testCover"))
            let back = HardeningFixture.APEItem(flags: 2, value: Data("back.jpg\0".utf8) + cover)
            let front = "COVER ART (FRONT)"
            let rear = "COVER ART (BACK)"
            let seeded: [String: HardeningFixture.APEItem] = [
                "TITLE": .init(flags: 0, value: Data("Keep".utf8)), rear: back,
            ]
            try HardeningFixture.writeAPE(audio: audio, items: seeded, to: url)
            let described = StructuredArtwork(pictureTypeCode: 3, mimeType: "image/jpeg", description: "封面 ©", data: cover)
            try TagLibMetadataManager.applyMetadataPatch(.init(artwork: .replace([described])), to: url)
            var native = try HardeningFixture.apeState(Data(contentsOf: url))
            #expect(native.items[front] == .init(flags: 2, value: Data("封面 ©\0".utf8) + cover))
            #expect(native.items[rear] == nil)
            let art = try #require(try TagLibMetadataManager.readStructuredMetadataResult(from: url).artwork.first)
            #expect(art.description == described.description && art.pictureTypeCode == 3 && art.data == cover)

            var both = native.items
            both[rear] = back
            try HardeningFixture.writeAPE(audio: audio, items: both, to: url)
            try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.title: .text("Elsewhere")]), to: url)
            native = try HardeningFixture.apeState(Data(contentsOf: url))
            #expect(native.items[front] == both[front] && native.items[rear] == back && native.audio == audio)

            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            let replacement = cover + Data([0])
            bridge.artworkData = replacement
            try TagLibMetadataExtractor.writeMetadata(bridge, to: url)
            native = try HardeningFixture.apeState(Data(contentsOf: url))
            #expect(native.items[front]?.value == Data([0]) + replacement)
            #expect(native.items[rear] == back)

            try TagLibMetadataManager.updateBasicMetadata(at: url) { $0.artworkData = cover }
            native = try HardeningFixture.apeState(Data(contentsOf: url))
            #expect(native.items[front]?.value == Data([0]) + cover)
            #expect(native.items[rear] == nil)

            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                .init(artwork: [.init(mimeType: "image/jpeg", description: "", data: cover)]), to: url
            )
            native = try HardeningFixture.apeState(Data(contentsOf: url))
            #expect(native.items[front]?.value == Data([0]) + cover)
            #expect(try TagLibMetadataManager.readStructuredMetadataResult(from: url).artwork.first?.description == nil)
            var final = native.items
            final[rear] = back
            try HardeningFixture.writeAPE(audio: audio, items: final, to: url)
            try TagLibMetadataManager.applyMetadataPatch(.init(artwork: .removeAll), to: url)
            native = try HardeningFixture.apeState(Data(contentsOf: url))
            #expect(native.items[front] == nil && native.items[rear] == nil && native.audio == audio)
        }
    }

    @Test func rejectsInvalidRequestsBeforeStageWithVerificationDisabled() throws {
        try ContractFixture.withCopy("wv") { url in
            let cover = try Data(contentsOf: HardeningFixture.url("jpg", name: "testCover"))
            let front = StructuredArtwork(mimeType: "image/jpeg", data: cover)
            let original = try Data(contentsOf: url)
            let stage = StageFlag()
            try MetadataFileTransaction.$willStageForTesting.withValue({ _ in stage.staged = true }) {
                for artwork in [
                    [front, front],
                    [.init(pictureType: "Back Cover", mimeType: "image/jpeg", data: cover)],
                    [.init(pictureTypeCode: 4, mimeType: "image/jpeg", data: cover)],
                ] {
                    let edits: [() throws -> Void] = [
                        { _ = try TagLibMetadataManager.applyMetadataPatch(.init(artwork: .replace(artwork)), to: url) },
                        { _ = try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                            .init(artwork: artwork), to: url, verifyAfterWrite: false) },
                    ]
                    for edit in edits {
                        do {
                            try edit()
                            Issue.record("Unsupported APE artwork was accepted")
                        } catch TagLibManagerError.unsupportedWritePolicy {}
                    }
                }
            }
            #expect(!stage.staged)
            #expect(try Data(contentsOf: url) == original)
        }
    }
}
