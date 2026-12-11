import Foundation
import Testing
@testable import TagLibAudioMetadata

/// R30/F-19: ordinary FLAC (including embedded artwork) must not materialize
/// the structured view for the ID3v2.3 date preflight. A leading v2.3 tag still
/// takes the protection path; v2.4 and non-ID3 prefixes stay bounded.
struct F19FLACDatePreflightTests {
    @Test func normalFLACWithArtworkSkipsStructuredPreflight() throws {
        try HardeningFixture.withCopy("flac", name: "testAudioFile") { url in
            let cover = try Data(contentsOf: HardeningFixture.url("jpg", name: "testCover"))
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                StructuredMetadata(artwork: [
                    .init(container: "flac", pictureTypeCode: 3, mimeType: "image/jpeg",
                          description: "Front", data: cover),
                ]),
                to: url
            )
            var structuredReads = 0
            let baseline = try ID3v23DateSafety.baseline(at: url) { _ in
                structuredReads += 1
                return StructuredMetadata(id3v2MajorVersion: 3)
            }
            #expect(baseline == nil)
            #expect(structuredReads == 0)

            try TagLibMetadataManager.applyMetadataPatch(
                .init(fields: [.title: .text("Normal FLAC edit")]), to: url
            )
            let after = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            #expect(after.artwork.map(\.data) == [cover])
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).title == "Normal FLAC edit")
        }
    }

    @Test func leadingID3v23TagKeepsDateProtectionAndV24SkipsIt() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("R30-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let legacyV23 = directory.appendingPathComponent("legacy-v23.flac")
        try (Data([0x49, 0x44, 0x33, 3]) + Data(repeating: 0, count: 64)).write(to: legacyV23)
        let expected = StructuredID3v2Frame(frameID: "TYER", type: "text", values: ["2024"])
        var v23Reads = 0
        let v23Frames = try ID3v23DateSafety.baseline(at: legacyV23) { _ in
            v23Reads += 1
            return StructuredMetadata(id3v2Frames: [expected], id3v2MajorVersion: 3)
        }
        #expect(v23Reads == 1)
        #expect(v23Frames == [expected])

        let legacyV24 = directory.appendingPathComponent("legacy-v24.flac")
        try (Data([0x49, 0x44, 0x33, 4]) + Data(repeating: 0, count: 64)).write(to: legacyV24)
        var v24Reads = 0
        let v24Frames = try ID3v23DateSafety.baseline(at: legacyV24) { _ in
            v24Reads += 1
            return StructuredMetadata(id3v2MajorVersion: 4)
        }
        #expect(v24Reads == 0)
        #expect(v24Frames == nil)
    }
}
