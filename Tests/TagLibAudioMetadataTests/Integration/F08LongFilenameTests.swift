import Foundation
import Testing
import CTagLibBridge
import TagLibAudioMetadata

/// R19/F-08: both transaction engines must stage valid long source names in a
/// same-directory fixed-length sibling name, preserve the extension, keep the
/// audio, and clean the temporary file after success.
struct F08LongFilenameTests {
    private static func withLongCopy(_ ext: String, _ body: (URL, URL) throws -> Void) throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("LongFilename-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let base = String(repeating: "a", count: 240)
        let url = directory.appendingPathComponent(base).appendingPathExtension(ext)
        try FileManager.default.copyItem(
            at: try HardeningFixture.url(ext, name: "testAudioFile"),
            to: url
        )
        try body(url, directory)
    }

    private static func mp3Audio(_ url: URL) throws -> Data {
        try IndependentID3Probe.read(url).audio
    }

    private static func m4aAudio(_ url: URL) throws -> [Data] {
        try IndependentMP4Probe.read(url).audio
    }

    @Test(arguments: ["mp3", "m4a"])
    func facadeAndBridgeStageLongLegalNamesAndCleanUp(_ ext: String) throws {
        try Self.withLongCopy(ext) { url, directory in
            let before: Any = ext == "mp3" ? try Self.mp3Audio(url) : try Self.m4aAudio(url)

            try TagLibMetadataManager.applyMetadataPatch(
                .init(fields: [.title: .text("Long facade title")]),
                to: url
            )
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).title == "Long facade title")
            if ext == "mp3" {
                #expect(try Self.mp3Audio(url) == before as! Data)
            } else {
                #expect(try Self.m4aAudio(url) == before as! [Data])
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path)
                .allSatisfy { !$0.contains(".taglib-") })

            let metadata = TagLibAudioMetadata()
            metadata.title = "Long bridge title"
            try TagLibMetadataExtractor.writeMetadata(metadata, to: url)
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).title == "Long bridge title")
            if ext == "mp3" {
                #expect(try Self.mp3Audio(url) == before as! Data)
            } else {
                #expect(try Self.m4aAudio(url) == before as! [Data])
            }
            #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path)
                .allSatisfy { !$0.contains(".taglib-") })
            #expect(url.lastPathComponent.count == 244)
        }
    }
}
