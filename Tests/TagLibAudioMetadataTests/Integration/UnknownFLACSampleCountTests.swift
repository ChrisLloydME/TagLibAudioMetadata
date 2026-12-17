import Foundation
import Testing
@testable import TagLibAudioMetadata

struct UnknownFLACSampleCountTests {
    enum StereoAssignment: UInt8, CaseIterable, Sendable {
        case leftSide = 8
        case rightSide = 9
        case midSide = 10

        var constantSubframes: Data {
            // The side value (8,388,609) needs a 25-bit signed sample. Its low bit
            // makes a 24-bit read consume the wrong subframe header or padding.
            switch self {
            case .leftSide:
                return Data([0x00, 0x00, 0x00, 0x02, 0x00, 0x40, 0x00, 0x00, 0x80])
            case .rightSide:
                return Data([0x00, 0x40, 0x00, 0x00, 0x80, 0x7f, 0xff, 0xff, 0x00])
            case .midSide:
                return Data([0x00, 0x00, 0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x80])
            }
        }
    }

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
            #expect(snapshot.basic.duration == 0.25)
            #expect(snapshot.basic.sampleRate == 44_100)
            try TagLibMetadataManager.applyMetadataPatch(
                .init(fields: [.title: .text("Unknown sample count")]), to: url, expectedVersion: version
            )
            let saved = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(saved.basic.title == "Unknown sample count")
            #expect(saved.basic.duration == 0.25)
            #expect(saved.fileVersion != version)
            #expect(try encodedAudio(at: url) == before)
        }
    }

    @Test(arguments: ["flac", "oga", "ogg"])
    func oneSecondZeroCountMatchesFixedCountControl(_ ext: String) throws {
        let isNative = ext == "flac"
        let zeroCountBytes = isNative
            ? makeNativeFLAC(streamInfo: makeStreamInfo(totalSamples: 0), frames: makeOneSecondFrames())
            : makeOneSecondOggFLAC(totalSamples: 0)
        let fixedCountBytes = isNative
            ? makeNativeFLAC(streamInfo: makeStreamInfo(totalSamples: 44_100), frames: makeOneSecondFrames())
            : makeOneSecondOggFLAC(totalSamples: 44_100)

        try HardeningFixture.withCopy(ext, name: "testAudioFile") { fixedURL in
            try fixedCountBytes.write(to: fixedURL)
            let fixedSnapshot = try TagLibMetadataManager.readSnapshot(from: fixedURL)
            #expect(fixedSnapshot.basic.duration == 1.0)
            #expect(fixedSnapshot.basic.sampleRate == 44_100)

            try HardeningFixture.withCopy(ext, name: "testAudioFile") { zeroURL in
                try zeroCountBytes.write(to: zeroURL)
                let before = try encodedAudio(at: zeroURL)
                #expect(before.count > 1)

                let snapshot = try TagLibMetadataManager.readSnapshot(from: zeroURL)
                let version = try #require(snapshot.fileVersion)
                #expect(snapshot.basic.duration > 0)
                #expect(snapshot.basic.duration == fixedSnapshot.basic.duration)
                #expect(snapshot.basic.sampleRate == fixedSnapshot.basic.sampleRate)

                try TagLibMetadataManager.applyMetadataPatch(
                    .init(fields: [.title: .text("One second zero count")]),
                    to: zeroURL,
                    expectedVersion: version
                )
                let saved = try TagLibMetadataManager.readSnapshot(from: zeroURL)
                #expect(saved.basic.title == "One second zero count")
                #expect(saved.basic.duration == fixedSnapshot.basic.duration)
                #expect(saved.fileVersion != version)
                #expect(try encodedAudio(at: zeroURL) == before)
            }
        }
    }

    @Test(arguments: StereoAssignment.allCases, ["flac", "oga"])
    func stereo24BitZeroCountRecoversDurationAndPreservesFrames(_ assignment: StereoAssignment, _ ext: String) throws {
        let streamInfo = makeStreamInfo(totalSamples: 0, channels: 2, bitDepth: 24)
        let blockSizes: [UInt64] = [4096, 4096, 31]
        let frames = blockSizes.enumerated().map { index, size in
            makeFrame(
                blockSize: size, number: [UInt8(index)], subframe: assignment.constantSubframes,
                channelAndDepth: (assignment.rawValue << 4) | 0x0c
            )
        }
        let samples = blockSizes.reduce(0, +)
        let duration = Double(samples) / 44_100
        let data = ext == "flac"
            ? makeNativeFLAC(streamInfo: streamInfo, frames: frames)
            : makeOggFLACHeaders(streamInfo: streamInfo) + makeOggPage(flags: 4, granule: samples, sequence: 2, packets: frames)

        try HardeningFixture.withCopy(ext, name: "testAudioFile") { url in
            try data.write(to: url)
            let before = try encodedAudio(at: url)
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            let version = try #require(snapshot.fileVersion)
            #expect(snapshot.basic.channels == 2)
            #expect(snapshot.basic.bitDepth == 24)
            #expect(snapshot.basic.duration == duration)

            try TagLibMetadataManager.applyMetadataPatch(
                .init(fields: [.title: .text("24-bit stereo")]), to: url, expectedVersion: version
            )
            let saved = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(saved.basic.title == "24-bit stereo")
            #expect(saved.basic.duration == duration)
            let savedVersion = try #require(saved.fileVersion)
            #expect(savedVersion != version)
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

    @Test
    func oggIdentificationAndCommentOnBOSPageRejectReadAndWrite() throws {
        let headers = try IndependentOggProbe.packets(in: makeOggFLACHeaders(streamInfo: makeStreamInfo(totalSamples: 0)))
        try #require(headers.count == 2)
        let bos = makeOggPage(flags: 2, granule: 0, sequence: 0, packets: headers)
        let eos = makeOggPage(flags: 4, granule: 44_100, sequence: 1, packets: makeOneSecondFrames())
        let data = bos + eos

        try HardeningFixture.withCopy("oga", name: "testAudioFile") { url in
            try data.write(to: url)
            try expectReadAndWriteRejected(at: url, unchangedBytes: data)
        }
    }

    @Test(arguments: [19, 100, 165])
    func partialFirstFrameNativeFLACRejectsReadAndWrite(retainedBytes: Int) throws {
        try HardeningFixture.withCopy("flac", name: "unknown-samples") { url in
            let data = try Data(contentsOf: url)
            let frameStart = try firstNativeFrame(in: data)
            try #require(frameStart + retainedBytes < data.count)
            // Keep a valid frame header CRC-8 while truncating before the end of frame 0.
            try #require(data[frameStart..<(frameStart + 6)] == Data([0xff, 0xf8, 0xa9, 0x08, 0, 0x50]))
            let truncated = Data(data.prefix(frameStart + retainedBytes))
            try truncated.write(to: url)

            try expectReadAndWriteRejected(at: url, unchangedBytes: truncated)
        }
    }

    @Test
    func corruptFirstFrameCRC16NativeFLACRejectsReadAndWrite() throws {
        try HardeningFixture.withCopy("flac", name: "unknown-samples") { url in
            var data = try Data(contentsOf: url)
            let frameStart = try firstNativeFrame(in: data)
            // Frame 0 in unknown-samples.flac is 353 bytes; the final two bytes are CRC-16.
            let crc16LastByte = frameStart + 352
            try #require(crc16LastByte < data.count)
            data[crc16LastByte] ^= 0x01
            try data.write(to: url)

            try expectReadAndWriteRejected(at: url, unchangedBytes: data)
        }
    }

    @Test(arguments: [19, 100, 165])
    func truncatedFirstFrameOggFLACRejectsReadAndWrite(retainedBytes: Int) throws {
        try HardeningFixture.withCopy("oga", name: "unknown-samples") { url in
            let original = try Data(contentsOf: url)
            let page = try oggAudioPage(in: original)
            let packets = try IndependentOggProbe.packets(in: original)
            let firstAudioFrame = try #require(packets.dropFirst(2).first)
            try #require(retainedBytes < firstAudioFrame.count)
            try #require(firstAudioFrame.prefix(6) == Data([0xff, 0xf8, 0xa9, 0x08, 0, 0x50]))

            // Rebuild page 2 as a syntactically valid EOS Ogg page with valid checksum and
            // positive granule, carrying only a truncated first FLAC frame packet.
            let prefix = Data(original.prefix(page.lowerBound))
            let truncatedPacket = Data(firstAudioFrame.prefix(retainedBytes))
            let serial = Data(original[(page.lowerBound + 14)..<(page.lowerBound + 18)])
            let granule = Data(original[(page.lowerBound + 6)..<(page.lowerBound + 14)])
            var rebuilt = prefix
            let newPageStart = rebuilt.count
            rebuilt.append(Data("OggS".utf8))
            rebuilt.append(0) // version
            rebuilt.append(0x04) // EOS
            rebuilt.append(granule)
            rebuilt.append(serial)
            rebuilt.append(contentsOf: [2, 0, 0, 0]) // page sequence 2
            rebuilt.append(contentsOf: [0, 0, 0, 0]) // CRC placeholder
            rebuilt.append(1) // 1 segment (< 255 bytes)
            rebuilt.append(UInt8(retainedBytes))
            rebuilt.append(truncatedPacket)
            IndependentOggProbe.replaceChecksum(in: &rebuilt, page: newPageStart..<rebuilt.count)
            try rebuilt.write(to: url)

            try expectReadAndWriteRejected(at: url, unchangedBytes: rebuilt)
        }
    }

    @Test
    func corruptFirstFrameCRC16OggFLACRejectsReadAndWrite() throws {
        try HardeningFixture.withCopy("oga", name: "unknown-samples") { url in
            var data = try Data(contentsOf: url)
            let page = try oggAudioPage(in: data)
            let payloadStart = page.lowerBound + 27 + Int(data[page.lowerBound + 26])
            let packets = try IndependentOggProbe.packets(in: data)
            let firstAudioFrame = try #require(packets.dropFirst(2).first)
            try #require(firstAudioFrame.count == 353)
            // Flip the final CRC-16 byte of the first audio packet and repair the Ogg page CRC.
            data[payloadStart + firstAudioFrame.count - 1] ^= 0x01
            IndependentOggProbe.replaceChecksum(in: &data, page: page)
            try data.write(to: url)

            try expectReadAndWriteRejected(at: url, unchangedBytes: data)
        }
    }

    @Test
    func midStreamTruncationAndLaterCorruptionNativeFLACRejectReadAndWrite() throws {
        // Truncation inside frame 1 (after a complete 353-byte frame 0).
        try HardeningFixture.withCopy("flac", name: "unknown-samples") { url in
            let original = try Data(contentsOf: url)
            let frameStart = try firstNativeFrame(in: original)
            let truncated = Data(original.prefix(frameStart + 353 + 50))
            try truncated.write(to: url)
            try expectReadAndWriteRejected(at: url, unchangedBytes: truncated)
        }

        // Corrupt CRC-16 on the final frame of a multi-frame stream.
        try HardeningFixture.withCopy("flac", name: "unknown-samples") { url in
            var corrupted = try Data(contentsOf: url)
            corrupted[corrupted.count - 1] ^= 0x01
            try corrupted.write(to: url)
            try expectReadAndWriteRejected(at: url, unchangedBytes: corrupted)
        }

        // Trailing non-FLAC byte appended after the final frame.
        try HardeningFixture.withCopy("flac", name: "unknown-samples") { url in
            var trailing = try Data(contentsOf: url)
            trailing.append(0x00)
            try trailing.write(to: url)
            try expectReadAndWriteRejected(at: url, unchangedBytes: trailing)
        }
    }

    @Test
    func shortNonfinalBlockRejectsNativeFLACReadAndWrite() throws {
        var frames = makeOneSecondFrames()
        frames[0] = makeSilentFrame(blockSize: 1024, number: 0)
        try HardeningFixture.withCopy("flac", name: "testAudioFile") { url in
            let data = makeNativeFLAC(streamInfo: makeStreamInfo(totalSamples: 0), frames: frames)
            try data.write(to: url)
            try expectReadAndWriteRejected(at: url, unchangedBytes: data)
        }
    }

    @Test
    func nativeVariableBlockDurationUsesSampleNumbers() throws {
        let silence = Data([0x00, 0x00, 0x00])
        let frames = [
            makeFrame(blockSize: 4096, number: [0], subframe: silence, variable: true),
            makeFrame(blockSize: 1024, number: [0xe1, 0x80, 0x80], subframe: silence, variable: true),
            makeFrame(blockSize: 12, number: [0xe1, 0x90, 0x80], subframe: silence, variable: true),
        ]
        let data = makeNativeFLAC(streamInfo: makeStreamInfo(totalSamples: 0, minimumBlock: 1024), frames: frames)
        try HardeningFixture.withCopy("flac", name: "testAudioFile") { url in
            try data.write(to: url)
            #expect(try TagLibMetadataManager.readSnapshot(from: url).basic.duration == 5132.0 / 44_100)
        }
    }

    @Test(arguments: ["frame CRC", "incomplete frame", "page CRC", "granule", "page sequence"])
    func laterOggAudioDamageRejectsReadAndWrite(_ damage: String) throws {
        var frames = makeOneSecondFrames()
        var granule: UInt64 = 44_100
        var sequence: UInt32 = 3
        switch damage {
        case "frame CRC": frames[10][frames[10].count - 1] ^= 1
        case "incomplete frame": frames[10].removeLast()
        case "granule": granule += 1
        case "page sequence": sequence += 1
        default: break
        }
        let firstAudioPage = makeOggPage(flags: 0, granule: 20_480, sequence: 2, packets: Array(frames.prefix(5)))
        var lastAudioPage = makeOggPage(flags: 4, granule: granule, sequence: sequence, packets: Array(frames.dropFirst(5)))
        if damage == "page CRC" { lastAudioPage[22] ^= 1 }

        try HardeningFixture.withCopy("oga", name: "testAudioFile") { url in
            let data = makeOggFLACHeaders(streamInfo: makeStreamInfo(totalSamples: 0)) + firstAudioPage + lastAudioPage
            try data.write(to: url)
            try expectReadAndWriteRejected(at: url, unchangedBytes: data)
        }
    }

    @Test
    func oggGranuleOriginDoesNotExtendDuration() throws {
        let frames = makeOneSecondFrames(startingFrame: 20)
        let first = makeOggPage(flags: 0, granule: 108_680, sequence: 2, packets: Array(frames.prefix(5)))
        let last = makeOggPage(flags: 4, granule: 132_300, sequence: 3, packets: Array(frames.dropFirst(5)))
        try HardeningFixture.withCopy("oga", name: "testAudioFile") { url in
            let headers = makeOggFLACHeaders(streamInfo: makeStreamInfo(totalSamples: 0))
            try (headers + first + last).write(to: url)
            #expect(try TagLibMetadataManager.readSnapshot(from: url).basic.duration == 1.0)
        }
    }

    @Test(arguments: [false, true])
    func oggFrameMayEndOnAContinuationPage(zeroLengthTerminator: Bool) throws {
        let source = try HardeningFixture.url("oga", name: "unknown-samples")
        let original = try Data(contentsOf: source)
        let packets = try IndependentOggProbe.packets(in: original)
        let audio = Array(packets.dropFirst(2))
        let firstFrame = try #require(audio.first)
        try #require(firstFrame.count > 255)

        // A 122-sample verbatim frame takes exactly 255 bytes, including its
        // frame checksums. It is also legal as the only (and final) frame.
        var verbatim = Data([0x02])
        verbatim.append(contentsOf: repeatElement(0, count: 122 * 2))
        let frame = zeroLengthTerminator ? makeFrame(blockSize: 122, number: [0], subframe: verbatim) : firstFrame
        let start = makeOggPage(flags: 0, granule: .max, sequence: 2, laces: [255], payload: frame.prefix(255))
        let end = makeOggPage(
            flags: zeroLengthTerminator ? 5 : 1, granule: zeroLengthTerminator ? 122 : 1024,
            sequence: 3, laces: [UInt8(frame.count - 255)], payload: frame.dropFirst(255)
        )
        let last = zeroLengthTerminator ? Data() :
            makeOggPage(flags: 4, granule: 11_025, sequence: 4, packets: Array(audio.dropFirst()))
        let data = makeOggPage(flags: 2, granule: 0, sequence: 0, packets: [packets[0]]) +
            makeOggPage(flags: 0, granule: 0, sequence: 1, packets: [packets[1]]) + start + end + last
        let duration = zeroLengthTerminator ? 122.0 / 44_100 : 0.25

        try HardeningFixture.withCopy("oga", name: "testAudioFile") { url in
            try data.write(to: url)
            let before = try encodedAudio(at: url)
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            let version = try #require(snapshot.fileVersion)
            #expect(snapshot.basic.duration == duration)
            try TagLibMetadataManager.applyMetadataPatch(
                .init(fields: [.title: .text("Continued frame")]), to: url, expectedVersion: version
            )
            #expect(try TagLibMetadataManager.readSnapshot(from: url).basic.duration == duration)
            #expect(try encodedAudio(at: url) == before)
        }
    }

    private func expectReadAndWriteRejected(at url: URL, unchangedBytes: Data) throws {
        #expect(throws: TagLibManagerError.self) {
            try TagLibMetadataManager.readSnapshot(from: url)
        }
        let version = try TagLibMetadataManager.fileVersion(at: url)
        #expect(throws: TagLibManagerError.self) {
            try TagLibMetadataManager.applyMetadataPatch(
                .init(fields: [.title: .text("Should not write")]), to: url, expectedVersion: version
            )
        }
        #expect(try Data(contentsOf: url) == unchangedBytes)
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

    private func makeStreamInfo(
        totalSamples: UInt64, minimumBlock: UInt64 = 4096, channels: UInt64 = 1, bitDepth: UInt64 = 16
    ) -> Data {
        var info = Data()
        info.append(HardeningFixture.number(minimumBlock, bytes: 2, little: false))
        info.append(contentsOf: [0x10, 0x00]) // maximum block size = 4096
        info.append(contentsOf: repeatElement(UInt8(0), count: 6)) // unknown frame sizes
        let packed = (UInt64(44_100) << 44) | ((channels - 1) << 41) | ((bitDepth - 1) << 36) | (totalSamples & 0xf_ffff_ffff)
        info.append(HardeningFixture.number(packed, bytes: 8, little: false))
        info.append(contentsOf: repeatElement(UInt8(0), count: 16)) // unset MD5
        return info
    }

    private func makeOneSecondFrames(startingFrame: UInt8 = 0) -> [Data] {
        // 10 * 4096 + 3140 = 44,100 samples = 1.0 s at 44.1 kHz.
        (0..<11).map { index in
            makeSilentFrame(blockSize: index == 10 ? 3140 : 4096, number: startingFrame + UInt8(index))
        }
    }

    private func makeSilentFrame(blockSize: UInt64, number: UInt8) -> Data {
        makeFrame(blockSize: blockSize, number: [number], subframe: Data([0x00, 0x00, 0x00]))
    }

    private func makeFrame(
        blockSize: UInt64, number: [UInt8], subframe: Data, variable: Bool = false, channelAndDepth: UInt8 = 0x08
    ) -> Data {
        var frame = Data([0xff, variable ? 0xf9 : 0xf8, 0x79, channelAndDepth]) // 44.1 kHz
        frame.append(contentsOf: number)
        frame.append(HardeningFixture.number(blockSize - 1, bytes: 2, little: false))
        frame.append(flacCRC8(frame))
        frame.append(subframe)
        frame.append(HardeningFixture.number(UInt64(flacCRC16(frame)), bytes: 2, little: false))
        return frame
    }

    private func makeVorbisCommentPayload() -> Data {
        let vendor = Data("TagLibTest".utf8)
        var payload = Data()
        payload.append(HardeningFixture.number(UInt64(vendor.count), bytes: 4, little: true))
        payload.append(vendor)
        payload.append(contentsOf: [0, 0, 0, 0])
        return payload
    }

    private func makeNativeFLAC(streamInfo: Data, frames: [Data]) -> Data {
        let comment = makeVorbisCommentPayload()
        var out = Data("fLaC".utf8)
        out.append(contentsOf: [0x00, 0x00, 0x00, 34]) // STREAMINFO (not last)
        out.append(streamInfo)
        out.append(0x84) // Vorbis comment (last)
        out.append(HardeningFixture.number(UInt64(comment.count), bytes: 3, little: false))
        out.append(comment)
        for frame in frames { out.append(frame) }
        return out
    }

    private func makeOneSecondOggFLAC(totalSamples: UInt64) -> Data {
        makeOggFLACHeaders(streamInfo: makeStreamInfo(totalSamples: totalSamples)) +
            makeOggPage(flags: 0x04, granule: 44_100, sequence: 2, packets: makeOneSecondFrames())
    }

    private func makeOggPage(flags: UInt8, granule: UInt64, sequence: UInt32, packets: [Data]) -> Data {
        var laces: [UInt8] = []
        for packet in packets {
            laces += repeatElement(255, count: packet.count / 255)
            laces.append(UInt8(packet.count % 255))
        }
        return makeOggPage(flags: flags, granule: granule, sequence: sequence, laces: laces, payload: packets.reduce(Data(), +))
    }

    private func makeOggPage(flags: UInt8, granule: UInt64, sequence: UInt32, laces: [UInt8], payload: Data) -> Data {
        let serial = Data([0x78, 0x56, 0x34, 0x12])
        var page = Data("OggS".utf8)
        page.append(0)
        page.append(flags)
        page.append(HardeningFixture.number(granule, bytes: 8, little: true))
        page.append(serial)
        page.append(HardeningFixture.number(UInt64(sequence), bytes: 4, little: true))
        page.append(contentsOf: [0, 0, 0, 0])
        page.append(UInt8(laces.count))
        page.append(contentsOf: laces)
        page.append(payload)
        IndependentOggProbe.replaceChecksum(in: &page, page: 0..<page.count)
        return page
    }

    private func makeOggFLACHeaders(streamInfo: Data) -> Data {
        var idPacket = Data([0x7f]) + Data("FLAC".utf8) + Data([1, 0, 0, 1]) + Data("fLaC".utf8)
        idPacket.append(contentsOf: [0x00, 0x00, 0x00, 34])
        idPacket.append(streamInfo)

        let comment = makeVorbisCommentPayload()
        var commentPacket = Data([0x84])
        commentPacket.append(HardeningFixture.number(UInt64(comment.count), bytes: 3, little: false))
        commentPacket.append(comment)

        return makeOggPage(flags: 0x02, granule: 0, sequence: 0, packets: [idPacket]) +
            makeOggPage(flags: 0x00, granule: 0, sequence: 1, packets: [commentPacket])
    }

    private func flacCRC8(_ data: Data) -> UInt8 {
        data.reduce(0) { crc, byte in
            var value = crc ^ byte
            for _ in 0..<8 { value = (value << 1) ^ (value & 0x80 != 0 ? 7 : 0) }
            return value
        }
    }

    private func flacCRC16(_ data: Data) -> UInt16 {
        data.reduce(0) { crc, byte in
            var value = crc ^ (UInt16(byte) << 8)
            for _ in 0..<8 { value = (value << 1) ^ (value & 0x8000 != 0 ? 0x8005 : 0) }
            return value
        }
    }
}
