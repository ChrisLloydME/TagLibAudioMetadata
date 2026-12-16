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
            // The Ogg fixture's first two pages carry only STREAMINFO and comments.
            let end = ext == "flac" ? try firstNativeFrame(in: data) : try oggAudioPage(in: data).lowerBound
            try data.prefix(end).write(to: url)
            #expect(throws: TagLibManagerError.self) {
                try TagLibMetadataManager.readSnapshot(from: url)
            }
        }
    }

    @Test(arguments: ["flac", "oga"])
    func corruptFirstFrameHeaderRejectsSnapshot(_ ext: String) throws {
        try HardeningFixture.withCopy(ext, name: "unknown-samples") { url in
            var data = try Data(contentsOf: url)
            let page = ext == "oga" ? try oggAudioPage(in: data) : nil
            let frame: Int
            if let page {
                frame = page.lowerBound + 27 + Int(data[page.lowerBound + 26])
            } else {
                frame = try firstNativeFrame(in: data)
            }
            // The sixth byte is the header CRC-8 of the first frame in both fixtures.
            try #require(frame <= data.count - 6)
            try #require(data[frame..<(frame + 6)] == Data([0xff, 0xf8, 0xa9, 0x08, 0, 0x50]))
            data[frame + 5] ^= 1
            if let page { IndependentOggProbe.replaceChecksum(in: &data, page: page) }
            try data.write(to: url)
            #expect(throws: TagLibManagerError.self) {
                try TagLibMetadataManager.readSnapshot(from: url)
            }
        }
    }

    @Test(arguments: [false, true])
    func oggAudioPageWithoutValidEndingRejectsSnapshot(zeroGranule: Bool) throws {
        try HardeningFixture.withCopy("oga", name: "unknown-samples") { url in
            var data = try Data(contentsOf: url)
            let page = try oggAudioPage(in: data)
            let start = page.lowerBound
            try #require(data[start + 5] & 0x04 != 0)
            try #require(try HardeningFixture.integer(data, start + 6, 8, little: true) > 0)
            if zeroGranule {
                data.replaceSubrange((start + 6)..<(start + 14), with: repeatElement(UInt8(0), count: 8))
            } else {
                data[start + 5] &= ~0x04
            }
            IndependentOggProbe.replaceChecksum(in: &data, page: page)
            try data.write(to: url)
            #expect(throws: TagLibManagerError.self) {
                try TagLibMetadataManager.readSnapshot(from: url)
            }
        }
    }

    private func firstNativeFrame(in data: Data) throws -> Int {
        data.count - (try IndependentFLACProbe.read(data)).audio.count
    }

    private func oggAudioPage(in data: Data) throws -> Range<Int> {
        let pages = try IndependentOggProbe.pages(in: data)
        try #require(pages.count == 3)
        return pages[2]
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
