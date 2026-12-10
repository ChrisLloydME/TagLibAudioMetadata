import Foundation
import Testing
import TagLibAudioMetadata

/// Verified erase removes native ID3 frames while preserving encoded audio.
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

    private static func frame(_ id: String, _ payload: Data, version: UInt8) -> Data {
        let size = version == 3 ? bigEndian(payload.count, count: 4) : syncsafe(payload.count)
        return Data(id.utf8) + size + Data([0, 0]) + payload
    }

    private static func tag(_ frames: Data, version: UInt8) -> Data {
        Data("ID3".utf8) + Data([version, 0, 0]) + syncsafe(frames.count) + frames
    }

    private static func nativeFrames(_ tag: Data) throws -> [String: [Data]] {
        guard tag.count >= 10, tag.prefix(3) == Data("ID3".utf8), [3, 4].contains(tag[3]), tag[5] == 0,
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
            let size = tag[3] == 3 ? integer(tag, offset + 4, 4)
                : tag[(offset + 4)..<(offset + 8)].reduce(0) { $0 << 7 | Int($1) }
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
        case .aac, .mp2:
            let audio = try Data(contentsOf: url)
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
        case .mp2: ("mp2", "erase-layer2")
        }
    }

    @Test(arguments: Format.allCases, [UInt8(3), 4])
    func verifiedEraseRemovesNativeFramesAndKeepsAudio(_ format: Format, _ version: UInt8) throws {
        let (ext, name) = try Self.fixture(format)
        try HardeningFixture.withCopy(ext, name: name) { url in
            let cover = try Data(contentsOf: HardeningFixture.url("jpg", name: "testCover"))
            var picture = Data([0])
            picture.append(Data("image/jpeg".utf8))
            picture.append(contentsOf: [0, 3])
            picture.append(Data("Front".utf8))
            picture.append(0)
            picture.append(cover)
            let payloads: [(String, Data)] = [
                ("TIT2", Data([0]) + Data("Wipe title".utf8)),
                ("APIC", picture),
                ("UFID", Data("https://example.org/id".utf8) + Data([0, 1])),
                ("PRIV", Data("example.org".utf8) + Data([0, 1])),
                ("POPM", Data("example@example.org".utf8) + Data([0, 128, 0, 0, 0, 1])),
            ]
            let frames = payloads.reduce(into: Data()) {
                $0.append(Self.frame($1.0, $1.1, version: version))
            }
            let tag = Self.tag(frames, version: version)
            try Self.seed(format, at: url, tag: tag)

            let before = try Self.tagAndAudio(format, at: url)
            let beforeFrames = try Self.nativeFrames(try #require(before.tag))
            #expect(Set(beforeFrames.keys) == Set(payloads.map(\.0)))
            #expect(try TagLibMetadataManager.readSnapshot(from: url).structured.id3v2MajorVersion == Int(version))

            let result = try TagLibMetadataManager.eraseAllMetadataWithVerification(from: url)
            #expect(result.warnings.isEmpty)

            let after = try Self.tagAndAudio(format, at: url)
            #expect(after.tag == nil)
            #expect(after.audio == before.audio)

            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(snapshot.basic.title.isEmpty)
            #expect(snapshot.structured.artwork.isEmpty)
            #expect(snapshot.structured.id3v2Frames.isEmpty)
        }
    }
}

private enum FormatError: Error {
    case invalidTag
    case invalidContainer
}
