import Foundation
import Testing
@testable import TagLibAudioMetadata
import CTagLibBridge

/// C-03 coverage: MPEG (MP3/MP2) and TrueAudio (TTA) ID3v1 fallback, dual-tag
/// precedence, non-last vs last-frame deletion without silently stripping ID3v1,
/// and TrueAudio ID3v2.3 reject-write / allow-erase behavior.
struct MPEGTrueAudioID3v1Tests {
    enum Format: String, CaseIterable, Sendable {
        case mp3
        case mp2
        case tta

        var fixture: (ext: String, name: String) {
            switch self {
            case .mp3: ("mp3", "testAudioFile")
            case .mp2: ("mp2", "erase-layer2")
            case .tta: ("tta", "testAudioFile")
            }
        }
    }

    private final class StageFlag: @unchecked Sendable {
        var staged = false
    }

    private static func stripAllTags(_ data: Data) -> Data {
        var bytes = data
        if bytes.prefix(3) == Data("ID3".utf8), bytes.count >= 10 {
            let length = bytes[6..<10].reduce(0) { ($0 << 7) | Int($1) }
            if 10 + length <= bytes.count {
                bytes = Data(bytes.dropFirst(10 + length))
            }
        }
        if bytes.count >= 128, bytes.suffix(128).prefix(3) == Data("TAG".utf8) {
            bytes = Data(bytes.dropLast(128))
        }
        return bytes
    }

    private static func makeID3v1(
        title: String = "Legacy Title",
        artist: String = "Legacy Artist",
        album: String = "Legacy Album",
        year: String = "1999",
        comment: String = "Legacy Comment",
        track: UInt8 = 5,
        genre: UInt8 = 17
    ) -> Data {
        func fixed(_ text: String, _ width: Int) -> Data {
            let bytes = Data(text.utf8.prefix(width))
            return bytes + Data(repeating: 0, count: width - bytes.count)
        }
        var commentField = fixed(comment, 28)
        commentField.append(contentsOf: [0, track])
        var tag = Data("TAG".utf8)
        tag.append(fixed(title, 30))
        tag.append(fixed(artist, 30))
        tag.append(fixed(album, 30))
        tag.append(fixed(year, 4))
        tag.append(commentField)
        tag.append(genre)
        return tag
    }

    private static func utf8Frame(_ id: String, _ text: String) -> Data {
        HardeningFixture.frame(id, Data([3]) + Data(text.utf8))
    }

    private static func id3v23Tag(frames: [(String, String)]) -> Data {
        func bigEndian32(_ value: Int) -> Data {
            Data([
                UInt8((value >> 24) & 0xFF), UInt8((value >> 16) & 0xFF),
                UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF),
            ])
        }
        func syncsafe(_ value: Int) -> Data {
            Data([
                UInt8((value >> 21) & 0x7F), UInt8((value >> 14) & 0x7F),
                UInt8((value >> 7) & 0x7F), UInt8(value & 0x7F),
            ])
        }
        var body = Data()
        for (id, text) in frames {
            let payload = Data([0]) + Data(text.utf8)
            body.append(Data(id.utf8))
            body.append(bigEndian32(payload.count))
            body.append(contentsOf: [0, 0])
            body.append(payload)
        }
        var tag = Data("ID3".utf8)
        tag.append(contentsOf: [3, 0, 0])
        tag.append(syncsafe(body.count))
        tag.append(body)
        return tag
    }

    @Test(arguments: Format.allCases)
    func dualTagDoesNotLeakID3v1YearOrAbsentFields(_ format: Format) throws {
        let (ext, name) = format.fixture
        try HardeningFixture.withCopy(ext, name: name) { url in
            let audio = Self.stripAllTags(try Data(contentsOf: url))
            let id3v2 = HardeningFixture.id3(
                Self.utf8Frame("TIT2", "Modern Title") + Self.utf8Frame("TPE1", "Modern Artist")
            )
            let id3v1 = Self.makeID3v1()
            try (id3v2 + audio + id3v1).write(to: url)

            let lowLevel = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(lowLevel.title == "Modern Title")
            #expect(lowLevel.artist == "Modern Artist")
            #expect(lowLevel.album == nil)
            #expect(lowLevel.year == nil)
            #expect(lowLevel.comment == nil)
            #expect(lowLevel.genre == nil)
            #expect(lowLevel.trackNumber == 0)

            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(snapshot.structured.id3v2MajorVersion == 4)
            #expect(snapshot.basic.title == "Modern Title")
            #expect(snapshot.basic.artist == "Modern Artist")
            #expect(snapshot.basic.album.isEmpty)
            #expect(snapshot.basic.year.isEmpty)
            #expect(snapshot.basic.comment.isEmpty)
            #expect(snapshot.basic.genre.isEmpty)
            #expect(snapshot.basic.track == 0)
            #expect(snapshot.raw.properties.first { $0.key == "DATE" } == nil)
        }
    }

    @Test(arguments: Format.allCases)
    func typedDeletionOfNonLastFieldDoesNotResurrectID3v1AndPreservesBytes(_ format: Format) throws {
        let (ext, name) = format.fixture
        try HardeningFixture.withCopy(ext, name: name) { url in
            let audio = Self.stripAllTags(try Data(contentsOf: url))
            let id3v2 = HardeningFixture.id3(
                Self.utf8Frame("TIT2", "Modern Title") + Self.utf8Frame("TPE1", "Modern Artist")
            )
            let id3v1 = Self.makeID3v1()
            try (id3v2 + audio + id3v1).write(to: url)

            try TagLibMetadataManager.applyMetadataPatch(
                MetadataPatch(fields: [.artist: .remove]),
                to: url
            )

            let afterBytes = try Data(contentsOf: url)
            #expect(afterBytes.suffix(128) == id3v1)
            #expect(Self.stripAllTags(afterBytes) == audio)

            let lowLevel = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(lowLevel.title == "Modern Title")
            #expect(lowLevel.artist == nil)
            #expect(lowLevel.year == nil)

            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(snapshot.basic.title == "Modern Title")
            #expect(snapshot.basic.artist.isEmpty)
            #expect(snapshot.basic.year.isEmpty)
            #expect(snapshot.raw.properties.first { $0.key == "ARTIST" } == nil)
        }
    }

    @Test(arguments: Format.allCases)
    func deletingLastID3v2FrameWithSecondaryID3v1RejectsAndPreservesBytes(_ format: Format) throws {
        let (ext, name) = format.fixture
        try HardeningFixture.withCopy(ext, name: name) { url in
            let audio = Self.stripAllTags(try Data(contentsOf: url))
            let id3v2 = HardeningFixture.id3(Self.utf8Frame("TIT2", "Only Title"))
            let id3v1 = Self.makeID3v1()
            let original = id3v2 + audio + id3v1
            try original.write(to: url)

            // Typed patch must reject before staging.
            let stageFlag = StageFlag()
            MetadataFileTransaction.$willStageForTesting.withValue({ _ in stageFlag.staged = true }) {
                #expect(throws: TagLibManagerError.self) {
                    try TagLibMetadataManager.applyMetadataPatch(
                        MetadataPatch(fields: [.title: .remove]),
                        to: url
                    )
                }
            }
            #expect(stageFlag.staged == false)
            #expect(try Data(contentsOf: url) == original)

            // These facade routes may depend on the final native frame set.
            try Self.expectUnsupportedPolicy {
                try TagLibMetadataManager.applyRawMetadataPatch(.init(removingKeys: ["TITLE"]), to: url)
            }
            #expect(try Data(contentsOf: url) == original)

            try Self.expectUnsupportedPolicy {
                try TagLibMetadataManager.writeRawMetadataPropertyMapWithVerification(
                    [:], to: url, verifyAfterWrite: false
                )
            }
            #expect(try Data(contentsOf: url) == original)

            try Self.expectUnsupportedPolicy {
                try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                    [:], to: url, verifyAfterWrite: false
                )
            }
            #expect(try Data(contentsOf: url) == original)

            try Self.expectUnsupportedPolicy {
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(id3v2Frames: [
                        .init(frameID: "TIT2", type: "text", values: []),
                    ]),
                    to: url,
                    verifyAfterWrite: false
                )
            }
            #expect(try Data(contentsOf: url) == original)

            // Low-level full write with all fields empty must reject.
            #expect(throws: (any Error).self) {
                try TagLibMetadataExtractor.writeMetadata(TagLibAudioMetadata(), to: url)
            }
            #expect(try Data(contentsOf: url) == original)

            // Explicit erase still succeeds and preserves encoded audio.
            let eraseResult = try TagLibMetadataManager.eraseAllMetadataWithVerification(from: url)
            #expect(eraseResult.warnings.isEmpty)
            let erasedBytes = try Data(contentsOf: url)
            #expect(erasedBytes == audio)
        }
    }

    private static func expectUnsupportedPolicy(_ write: () throws -> Void) throws {
        do {
            try write()
            Issue.record("Expected unsupportedWritePolicy")
        } catch TagLibManagerError.unsupportedWritePolicy {}
    }

    @Test(arguments: Format.allCases)
    func numberTextRejectsLastFrameClearBeforeStaging(_ format: Format) throws {
        let (ext, name) = format.fixture
        try HardeningFixture.withCopy(ext, name: name) { url in
            let audio = Self.stripAllTags(try Data(contentsOf: url))
            let footer = Self.makeID3v1()
            let original = HardeningFixture.id3(Self.utf8Frame("TRCK", "4")) + audio + footer
            try original.write(to: url)
            let stage = StageFlag()
            try MetadataFileTransaction.$willStageForTesting.withValue({ _ in stage.staged = true }) {
                try Self.expectUnsupportedPolicy {
                    try TagLibMetadataManager.writeTrackNumberText(
                        "", discNumberText: nil, to: url, verifyAfterWrite: false
                    )
                }
            }
            #expect(!stage.staged)
            #expect(try Data(contentsOf: url) == original)

            try TagLibMetadataManager.writeTrackNumberText("", discNumberText: "2", to: url)
            let id3 = try ContractID3Oracle.read(url)
            #expect(id3.frame("TRCK") == nil)
            #expect(id3.frame("TPOS")?.payload.dropFirst() == Data("2".utf8))
            let after = try Data(contentsOf: url)
            #expect(after.suffix(128) == footer)
            #expect(Self.stripAllTags(after) == audio)
        }
    }

    @Test(arguments: Format.allCases)
    func id3v1OnlyFallsBackOnReadPromotesOnPartialDeleteAndRejectsFullDelete(_ format: Format) throws {
        let (ext, name) = format.fixture
        try HardeningFixture.withCopy(ext, name: name) { url in
            let audio = Self.stripAllTags(try Data(contentsOf: url))
            let id3v1 = Self.makeID3v1()
            try (audio + id3v1).write(to: url)

            // Read fallback agrees across Low-Level and Swift.
            let lowLevel = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(lowLevel.title == "Legacy Title")
            #expect(lowLevel.artist == "Legacy Artist")
            #expect(lowLevel.album == "Legacy Album")
            #expect(lowLevel.year == "1999")
            #expect(lowLevel.comment == "Legacy Comment")

            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(snapshot.structured.id3v2MajorVersion == nil)
            #expect(snapshot.basic.title == "Legacy Title")
            #expect(snapshot.basic.artist == "Legacy Artist")
            #expect(snapshot.basic.album == "Legacy Album")
            #expect(snapshot.basic.year == "1999")
            #expect(snapshot.basic.comment == "Legacy Comment")

            // Deleting one field promotes remaining legacy fields to ID3v2 and preserves ID3v1.
            try TagLibMetadataManager.applyMetadataPatch(
                MetadataPatch(fields: [.artist: .remove]),
                to: url
            )
            let afterPartial = try Data(contentsOf: url)
            #expect(afterPartial.suffix(128) == id3v1)
            #expect(Self.stripAllTags(afterPartial) == audio)
            let afterSnapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(afterSnapshot.structured.id3v2MajorVersion == 4)
            #expect(afterSnapshot.basic.title == "Legacy Title")
            #expect(afterSnapshot.basic.artist.isEmpty)
            #expect(afterSnapshot.basic.year == "1999")

            // On a title-only ID3v1 file, deleting title alone leaves ID3v2 empty and rejects pre-staging.
            let titleOnlyID3v1 = Self.makeID3v1(
                title: "Only Legacy", artist: "", album: "", year: "", comment: "", track: 0, genre: 255
            )
            let titleOnlyFile = audio + titleOnlyID3v1
            try titleOnlyFile.write(to: url)
            let stageFlag = StageFlag()
            MetadataFileTransaction.$willStageForTesting.withValue({ _ in stageFlag.staged = true }) {
                #expect(throws: TagLibManagerError.self) {
                    try TagLibMetadataManager.applyMetadataPatch(
                        MetadataPatch(fields: [.title: .remove]),
                        to: url
                    )
                }
            }
            #expect(stageFlag.staged == false)
            #expect(try Data(contentsOf: url) == titleOnlyFile)
        }
    }

    @Test func trueAudioID3v23RejectsOrdinaryWritesPreStagingButAllowsExplicitErase() throws {
        try HardeningFixture.withCopy("tta", name: "testAudioFile") { url in
            let audio = Self.stripAllTags(try Data(contentsOf: url))
            let v23 = Self.id3v23Tag(frames: [("TIT2", "Legacy v2.3"), ("TPE1", "Artist")])
            let id3v1 = Self.makeID3v1()
            let original = v23 + audio + id3v1
            try original.write(to: url)

            #expect(try TagLibMetadataManager.readSnapshot(from: url).structured.id3v2MajorVersion == 3)

            let stageFlag = StageFlag()
            MetadataFileTransaction.$willStageForTesting.withValue({ _ in stageFlag.staged = true }) {
                #expect(throws: TagLibManagerError.self) {
                    try TagLibMetadataManager.applyMetadataPatch(
                        MetadataPatch(fields: [.title: .text("Updated")]),
                        to: url
                    )
                }
            }
            #expect(stageFlag.staged == false)
            #expect(try Data(contentsOf: url) == original)

            let eraseResult = try TagLibMetadataManager.eraseAllMetadataWithVerification(from: url)
            #expect(eraseResult.warnings.isEmpty)
            #expect(try Data(contentsOf: url) == audio)
        }
    }
}
