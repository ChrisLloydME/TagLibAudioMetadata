import Foundation
import Testing
@testable import TagLibAudioMetadata

struct UnknownFLACSampleCountTests {
    // FFmpeg encoded the same 44.1 kHz tone to a native FLAC pipe and to an Ogg
    // file. Both decode to PCM MD5 c4f8204a156298b62e9eb85255953c61.
    @Test(arguments: ["flac", "oga", "ogg"])
    func unknownDurationCanReadAndWriteWithoutChangingAudio(_ ext: String) throws {
        let source = try HardeningFixture.url(ext == "flac" ? "flac" : "oga", name: "unknown-samples")
        try HardeningFixture.withCopy(ext, name: "testAudioFile") { url in
            try Data(contentsOf: source).write(to: url)
            let before = try encodedAudio(at: url)
            #expect(before.count > 1)

            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            let version = try #require(snapshot.fileVersion)
            #expect(snapshot.basic.duration == 0)
            #expect(snapshot.basic.sampleRate == 44_100)
            try TagLibMetadataManager.applyMetadataPatch(
                .init(fields: [.title: .text("Unknown sample count")]), to: url, expectedVersion: version
            )
            let saved = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(saved.basic.title == "Unknown sample count")
            #expect(saved.basic.duration == 0)
            #expect(saved.fileVersion != version)
            #expect(try encodedAudio(at: url) == before)
        }
    }

    @Test(arguments: ["flac", "oga"])
    func missingAudioStillRejectsSnapshot(_ ext: String) throws {
        try HardeningFixture.withCopy(ext, name: "unknown-samples") { url in
            let data = try Data(contentsOf: url)
            let end: Int
            if ext == "flac" {
                end = data.count - (try IndependentFLACProbe.read(data)).audio.count
            } else {
                // First two pages carry only STREAMINFO and comments.
                end = (0..<2).reduce(0) { offset, _ in
                    let lacing = Int(data[offset + 26])
                    let dataStart = offset + 27 + lacing
                    return dataStart + data[(offset + 27)..<dataStart].reduce(0) { $0 + Int($1) }
                }
            }
            try data.prefix(end).write(to: url)
            #expect(throws: TagLibManagerError.self) {
                try TagLibMetadataManager.readSnapshot(from: url)
            }
        }
    }

    private func encodedAudio(at url: URL) throws -> [Data] {
        let data = try Data(contentsOf: url)
        let info: Data
        let audio: [Data]
        if url.pathExtension == "flac" {
            let probe = try IndependentFLACProbe.read(data)
            info = try #require(probe.otherBlocks[0]?.first)
            audio = [probe.audio]
        } else {
            let packets = try IndependentOggProbe.packets(in: data)
            let identification = try #require(packets.first)
            #expect(identification.prefix(5) == Data([0x7f]) + Data("FLAC".utf8))
            info = Data(identification.dropFirst(17))
            let headerCount = Int(identification[7]) * 256 + Int(identification[8])
            audio = Array(packets.dropFirst(headerCount + 1))
        }
        #expect(info.count == 34)
        #expect(info[13] & 0xf == 0)
        #expect(info[14..<18].allSatisfy { $0 == 0 })
        return [info] + audio
    }
}
