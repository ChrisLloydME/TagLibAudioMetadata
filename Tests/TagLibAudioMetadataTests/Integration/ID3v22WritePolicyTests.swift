import Foundation
import Testing
import CTagLibBridge
@testable import TagLibAudioMetadata

struct ID3v22WritePolicyTests {
    private final class StageFlag: @unchecked Sendable {
        var staged = false
    }

    private static func legacyTag() throws -> Data {
        func frame(_ id: String, _ value: String) -> Data {
            let payload = Data([0]) + Data(value.utf8)
            return Data(id.utf8) + ContractFixture.number(UInt64(payload.count), bytes: 3) + payload
        }
        let frames = frame("TT2", "Legacy title") + frame("TDA", "0906") + frame("TIM", "1030")
        return Data([0x49, 0x44, 0x33, 2, 0, 0]) + (try ContractFixture.synchsafe(frames.count)) + frames
    }

    private static func encodedAudio(_ url: URL) throws -> Data {
        if url.pathExtension == "wav" {
            return try #require(ContractRIFFOracle.read(url).chunks.first { $0.id == "data" }).payload
        }
        var bytes = try Data(contentsOf: url)
        if bytes.prefix(3) == Data("ID3".utf8) {
            bytes = Data(bytes.dropFirst(10 + (try ContractFixture.readSynchsafe(bytes, 6))))
        }
        if bytes.suffix(128).prefix(3) == Data("TAG".utf8) {
            bytes = Data(bytes.dropLast(128))
        }
        return bytes
    }

    @Test(arguments: ["mp3", "aac", "wav", "tta"])
    func primaryV22RejectsOrdinaryWritesAndAllowsErase(_ ext: String) throws {
        try ContractFixture.withCopy(ext) { url in
            let tag = try Self.legacyTag()
            if ext == "wav" {
                try ContractID3Seed.seedContainer(url, tag: tag)
            } else {
                try ContractID3Seed.seedMP3(url, tag: tag)
            }
            let original = try Data(contentsOf: url)
            let audio = try Self.encodedAudio(url)
            #expect(try TagLibMetadataManager.readSnapshot(from: url).structured.id3v2MajorVersion == 2)
            #expect(try TagLibMetadataExtractor.extractMetadata(from: url).title == "Legacy title")
            #expect(original.range(of: Data([0x54, 0x44, 0x41, 0, 0, 5, 0]) + Data("0906".utf8)) != nil)
            #expect(original.range(of: Data([0x54, 0x49, 0x4D, 0, 0, 5, 0]) + Data("1030".utf8)) != nil)

            let swiftWrites: [() throws -> Void] = [
                { try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.title: .text("Edit")]), to: url) },
                { try TagLibMetadataManager.updateBasicMetadata(at: url) { $0.title = "Edit" } },
                { try TagLibMetadataManager.applyRawMetadataPatch(.init(valuesToSet: ["TITLE": ["Edit"]]), to: url) },
                { try TagLibMetadataManager.writeRawMetadataPropertyMapWithVerification(["TITLE": "Edit"], to: url) },
                { try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    .init(id3v2Frames: [.init(frameID: "TIT2", type: "text", values: ["Edit"])]), to: url
                ) },
                { try TagLibMetadataManager.writeTrackNumberText("7", discNumberText: nil, to: url, verifyAfterWrite: false) },
            ]
            let stage = StageFlag()
            try MetadataFileTransaction.$willStageForTesting.withValue({ _ in stage.staged = true }) {
                for write in swiftWrites {
                    do {
                        try write()
                        Issue.record("Ordinary facade write accepted primary ID3v2.2")
                    } catch TagLibManagerError.unsupportedWritePolicy {}
                    #expect(try Data(contentsOf: url) == original)
                }
            }
            #expect(!stage.staged)

            let metadata = TagLibAudioMetadata()
            metadata.title = "Edit"
            let bridgeWrites: [() throws -> Void] = [
                { try TagLibMetadataExtractor.writeMetadata(metadata, to: url) },
                { try TagLibMetadataExtractor.writeRawPropertyMap(["TITLE": "Edit"], to: url) },
                { try TagLibMetadataExtractor.writeRawPropertyMapValues(["TITLE": ["Edit"]], to: url) },
                { try TagLibMetadataExtractor.writeTrackNumber(7, totalTracks: 10, padWidth: 0, to: url) },
                { try TagLibMetadataExtractor.writeTrackNumberText("7", discNumberText: nil, to: url) },
                { try TagLibMetadataExtractor.writeStructuredMetadata(
                    ["id3v2Frames": [["id": "TIT2", "type": "text", "values": ["Edit"]]] as NSArray], to: url
                ) },
            ]
            for write in bridgeWrites {
                do {
                    try write()
                    Issue.record("Ordinary bridge write accepted primary ID3v2.2")
                } catch let error as NSError {
                    #expect(error.domain == "TagLibMetadataExtractor")
                    #expect(error.code == 9291)
                }
                #expect(try Data(contentsOf: url) == original)
            }

            try TagLibMetadataManager.eraseAllMetadataWithVerification(from: url)
            #expect(try TagLibMetadataManager.readSnapshot(from: url).structured.id3v2MajorVersion == nil)
            #expect(try Self.encodedAudio(url) == audio)
        }
    }

    @Test func flacXiphEditsPreserveSecondaryID3v22Prefix() throws {
        try ContractFixture.withCopy("flac") { url in
            let tag = try Self.legacyTag()
            try ContractID3Seed.seedMP3(url, tag: tag)
            let audio = try IndependentFLACProbe.read(Self.encodedAudio(url)).audio
            #expect(try TagLibMetadataManager.readSnapshot(from: url).structured.id3v2MajorVersion == nil)

            try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.title: .text("Xiph edit")]), to: url)
            #expect(try Data(contentsOf: url).prefix(tag.count) == tag)
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).title == "Xiph edit")

            let metadata = try TagLibMetadataExtractor.extractMetadata(from: url)
            metadata.title = "Bridge Xiph edit"
            try TagLibMetadataExtractor.writeMetadata(metadata, to: url)
            #expect(try Data(contentsOf: url).prefix(tag.count) == tag)
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).title == "Bridge Xiph edit")
            #expect(try IndependentFLACProbe.read(Self.encodedAudio(url)).audio == audio)
        }
    }
}
