import Foundation
import Testing
import TagLibAudioMetadata

/// R16/F-06: verified erase must remove removable APIC frames from concrete
/// ID3v2.3 tags on AAC, AIFF, DSF and MP2 while preserving the encoded audio.
struct F06ID3v23EraseTests {
    enum Format: String, CaseIterable, Sendable {
        case aac
        case aiff
        case dsf
        case mp2
    }

    private static func syncsafe(_ value: Int) -> Data {
        Data([
            UInt8((value >> 21) & 0x7F), UInt8((value >> 14) & 0x7F),
            UInt8((value >> 7) & 0x7F), UInt8(value & 0x7F),
        ])
    }

    private static func bigEndian(_ value: Int, count: Int) -> Data {
        Data((0..<count).map { UInt8((value >> ((count - 1 - $0) * 8)) & 0xFF) })
    }

    private static func integer(_ data: Data, _ offset: Int, _ count: Int) -> Int {
        (0..<count).reduce(0) { $0 << 8 | Int(data[offset + $1]) }
    }

    private static func v23Frame(_ id: String, _ payload: Data) -> Data {
        Data(id.utf8) + bigEndian(payload.count, count: 4) + Data([0, 0]) + payload
    }

    private static func v23Tag(_ frames: Data) -> Data {
        Data("ID3".utf8) + Data([3, 0, 0]) + syncsafe(frames.count) + frames
    }

    private static func v23Frames(_ tag: Data) throws -> [String: [Data]] {
        guard tag.count >= 10, tag.prefix(3) == Data("ID3".utf8), tag[3] == 3, tag[5] == 0,
              tag[6..<10].allSatisfy({ $0 < 128 }) else { throw FormatError.invalidTag }
        let end = 10 + tag[6..<10].reduce(0) { $0 << 7 | Int($1) }
        guard end <= tag.count else { throw FormatError.invalidTag }
        var offset = 10
        var result: [String: [Data]] = [:]
        while offset < end, tag[offset] != 0 {
            guard end - offset >= 10,
                  let id = String(data: tag[offset..<(offset + 4)], encoding: .ascii) else {
                throw FormatError.invalidTag
            }
            let size = integer(tag, offset + 4, 4)
            let start = offset + 10
            guard size <= end - start else { throw FormatError.invalidTag }
            result[id, default: []].append(Data(tag[start..<(start + size)]))
            offset = start + size
        }
        return result
    }

    private static func leadingTag(_ url: URL) throws -> (tag: Data, audio: Data) {
        let data = try Data(contentsOf: url)
        guard data.count >= 10, data.prefix(3) == Data("ID3".utf8),
              data[6..<10].allSatisfy({ $0 < 128 }) else { throw FormatError.invalidTag }
        let end = 10 + data[6..<10].reduce(0) { $0 << 7 | Int($1) }
        guard end <= data.count else { throw FormatError.invalidTag }
        return (Data(data.prefix(end)), Data(data.dropFirst(end)))
    }

    private static func aiffChunks(_ url: URL) throws -> (formSize: Int, chunks: [(id: String, payload: Data)]) {
        let data = try Data(contentsOf: url)
        guard data.count >= 12, data.prefix(4) == Data("FORM".utf8),
              data[8..<12] == Data("AIFF".utf8) else { throw FormatError.invalidContainer }
        var chunks: [(String, Data)] = []
        var offset = 12
        while offset + 8 <= data.count {
            guard let id = String(data: data[offset..<(offset + 4)], encoding: .ascii) else {
                throw FormatError.invalidContainer
            }
            let size = integer(data, offset + 4, 4)
            let start = offset + 8
            guard size <= data.count - start else { throw FormatError.invalidContainer }
            chunks.append((id, Data(data[start..<(start + size)])))
            offset = start + size + size % 2
        }
        return (integer(data, 4, 4), chunks)
    }

    private static func replaceAIFFTag(_ tag: Data, at url: URL) throws {
        var data = try Data(contentsOf: url)
        guard data.count >= 12, data.prefix(4) == Data("FORM".utf8),
              data[8..<12] == Data("AIFF".utf8) else { throw FormatError.invalidContainer }
        var offset = 12
        while offset + 8 <= data.count {
            let size = integer(data, offset + 4, 4)
            let start = offset + 8
            guard size <= data.count - start else { throw FormatError.invalidContainer }
            if data[offset..<(offset + 4)] == Data("ID3 ".utf8) {
                var replacement = tag
                if replacement.count % 2 != 0 { replacement.append(0) }
                data.replaceSubrange(start..<(start + size + size % 2), with: replacement)
                data.replaceSubrange(offset + 4..<(offset + 8), with: bigEndian(tag.count, count: 4))
                data.replaceSubrange(4..<8, with: bigEndian(data.count - 8, count: 4))
                try data.write(to: url)
                return
            }
            offset = start + size + size % 2
        }
        var replacement = Data("ID3 ".utf8) + bigEndian(tag.count, count: 4) + tag
        if tag.count % 2 != 0 { replacement.append(0) }
        data.append(replacement)
        data.replaceSubrange(4..<8, with: bigEndian(data.count - 8, count: 4))
        try data.write(to: url)
    }

    private static func tagAndAudio(_ format: Format, at url: URL) throws -> (tag: Data?, audio: Data) {
        switch format {
        case .aac, .mp2:
            let data = try Data(contentsOf: url)
            if data.prefix(3) == Data("ID3".utf8) {
                let state = try leadingTag(url)
                return (state.tag, state.audio)
            }
            return (nil, data)
        case .aiff:
            let state = try aiffChunks(url)
            return (state.chunks.first { $0.id == "ID3 " }?.payload,
                    state.chunks.first { $0.id == "SSND" }?.payload ?? Data())
        case .dsf:
            let state = try HardeningFixture.dsdState(Data(contentsOf: url), ext: "dsf")
            return (state.tag.isEmpty ? nil : state.tag, state.audio)
        }
    }

    private static func seed(_ format: Format, at url: URL, tag: Data) throws {
        switch format {
        case .aac:
            let audio = try Data(contentsOf: url)
            try (tag + audio).write(to: url)
        case .mp2:
            let audio = try IndependentID3Probe.read(url).audio
            try (tag + audio).write(to: url)
        case .aiff:
            try replaceAIFFTag(tag, at: url)
        case .dsf:
            try HardeningFixture.seedDSDTag(tag, at: url)
        }
    }

    private static func fixture(_ format: Format) throws -> (String, String) {
        switch format {
        case .aac: ("aac", "testAudioFile")
        case .aiff: ("aiff", "clean-room")
        case .dsf: ("dsf", "hardening")
        case .mp2: ("mp3", "testAudioFile")
        }
    }

    @Test(arguments: Format.allCases)
    func verifiedEraseRemovesID3v23ArtworkAndKeepsAudio(_ format: Format) throws {
        let (ext, name) = try Self.fixture(format)
        try HardeningFixture.withCopy(ext, name: name) { url in
            let cover = try Data(contentsOf: HardeningFixture.url("jpg", name: "testCover"))
            let frames = Self.v23Frame(
                "TIT2", Data([3]) + Data("Wipe title".utf8)
            ) + Self.v23Frame(
                "APIC",
                Data([3]) + Data("image/jpeg".utf8) + Data([0, 3])
                    + Data("Front".utf8) + Data([0]) + cover
            )
            let tag = Self.v23Tag(frames)
            try Self.seed(format, at: url, tag: tag)

            let before = try Self.tagAndAudio(format, at: url)
            let beforeFrames = try Self.v23Frames(try #require(before.tag))
            #expect(beforeFrames["APIC"]?.count == 1)
            #expect(beforeFrames["TIT2"]?.count == 1)
            #expect(try TagLibMetadataManager.readSnapshot(from: url).structured.id3v2MajorVersion == 3)

            _ = try TagLibMetadataManager.eraseAllMetadataWithVerification(from: url)

            let after = try Self.tagAndAudio(format, at: url)
            if let afterTag = after.tag, !afterTag.isEmpty {
                #expect(afterTag[3] == 3)
                let afterFrames = try Self.v23Frames(afterTag)
                #expect(afterFrames["APIC"] == nil)
                #expect(afterFrames["TIT2"] == nil)
            }
            #expect(after.audio == before.audio)

            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(snapshot.basic.title.isEmpty)
            #expect(snapshot.structured.artwork.isEmpty)
            #expect(snapshot.structured.id3v2Frames.contains { $0.frameID == "APIC" } == false)
        }
    }
}

private enum FormatError: Error {
    case invalidTag
    case invalidContainer
}
