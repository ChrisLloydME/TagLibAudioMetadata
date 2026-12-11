import Foundation
import Testing
import CTagLibBridge
import TagLibAudioMetadata

/// F-09 read coverage. INFO-only WAV must report no ID3v2 tag and expose its
/// ICRD year; ID3v1-only MPEG must fall back to the ID3v1 year. A real ID3v2
/// tag remains authoritative in both containers.
struct F09LegacyYearTests {
    enum RawSurface: CaseIterable {
        case bridgeScalar, bridgeValues, merge, replaceScalar, replaceValues, structured
    }

    enum LegacyTag: CaseIterable {
        case id3v1, apev2
    }
    private static func littleEndian(_ value: Int) -> Data {
        Data((0..<4).map { UInt8((value >> ($0 * 8)) & 0xFF) })
    }

    private static func readInteger(_ data: Data, _ offset: Int, _ count: Int) -> Int {
        (0..<count).reduce(0) { $0 | Int(data[offset + $1]) << ($1 * 8) }
    }

    private static func seedICRD(_ value: String, at url: URL) throws {
        var data = try Data(contentsOf: url)
        var text = Data(value.utf8)
        text.append(0)
        var item = Data("ICRD".utf8) + littleEndian(text.count) + text
        if text.count % 2 != 0 { item.append(0) }
        var offset = 12
        while offset + 8 <= data.count {
            let length = readInteger(data, offset + 4, 4)
            let start = offset + 8
            guard length <= data.count - start else { throw F09Error.invalidWAV }
            if data[offset..<(offset + 4)] == Data("LIST".utf8), length >= 4,
               data[start..<(start + 4)] == Data("INFO".utf8) {
                data.insert(contentsOf: item, at: start + length)
                data.replaceSubrange((offset + 4)..<(offset + 8), with: littleEndian(length + item.count))
                data.replaceSubrange(4..<8, with: littleEndian(data.count - 8))
                try data.write(to: url)
                return
            }
            offset = start + length + (length % 2)
        }
        throw F09Error.invalidWAV
    }

    private static func wavChunks(_ url: URL) throws -> [(id: String, payload: Data)] {
        let data = try Data(contentsOf: url)
        guard data.count >= 12, data.prefix(4) == Data("RIFF".utf8), data[8..<12] == Data("WAVE".utf8) else {
            throw F09Error.invalidWAV
        }
        var result: [(String, Data)] = []
        var offset = 12
        while offset + 8 <= data.count {
            let length = readInteger(data, offset + 4, 4)
            let start = offset + 8
            guard length <= data.count - start else { throw F09Error.invalidWAV }
            result.append((String(decoding: data[offset..<(offset + 4)], as: UTF8.self),
                           Data(data[start..<(start + length)])))
            offset = start + length + (length % 2)
        }
        return result
    }

    private static func wavHasID3v2(_ url: URL) throws -> Bool {
        try wavChunks(url).contains { $0.id == "ID3 " }
    }

    private static func wavInfoValue(_ identifier: String, _ url: URL) throws -> String? {
        for chunk in try wavChunks(url) where chunk.id == "LIST" && chunk.payload.prefix(4) == Data("INFO".utf8) {
            var offset = 4
            while offset + 8 <= chunk.payload.count {
                let length = readInteger(chunk.payload, offset + 4, 4)
                let start = offset + 8
                guard length <= chunk.payload.count - start else { throw F09Error.invalidWAV }
                if chunk.payload[offset..<(offset + 4)] == Data(identifier.utf8) {
                    return String(data: chunk.payload[start..<(start + length)], encoding: .isoLatin1)?
                        .trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
                }
                offset = start + length + (length % 2)
            }
        }
        return nil
    }

    private static func legacyTag(year: String) -> Data {
        func fixed(_ value: String, _ width: Int) -> Data {
            let bytes = Data(value.utf8.prefix(width))
            return bytes + Data(repeating: 0, count: width - bytes.count)
        }
        return Data("TAG".utf8)
            + fixed("Legacy Title", 30) + fixed("Legacy Artist", 30)
            + fixed("Legacy Album", 30) + fixed(year, 4)
            + fixed("Legacy Comment", 30) + Data([0])
    }

    private static func mp3WithoutTags(_ url: URL) throws -> Data {
        var data = try Data(contentsOf: url)
        if data.prefix(3) == Data("ID3".utf8) {
            guard data.count >= 10 else { throw F09Error.invalidMP3 }
            let length = data[6..<10].reduce(0) { ($0 << 7) | Int($1) }
            guard length <= data.count - 10 else { throw F09Error.invalidMP3 }
            data = Data(data.dropFirst(10 + length))
        }
        if data.count >= 128, data.suffix(128).prefix(3) == Data("TAG".utf8) {
            data = Data(data.dropLast(128))
        }
        return data
    }

    private static func id3v1Year(_ url: URL) throws -> String {
        let data = try Data(contentsOf: url)
        guard data.count >= 128, data.suffix(128).prefix(3) == Data("TAG".utf8) else {
            throw F09Error.invalidID3v1
        }
        let start = data.count - 128 + 93
        return String(decoding: data[start..<(start + 4)], as: UTF8.self)
    }

    private static func addID3v2Year(_ year: String, at url: URL) throws {
        try TagLibMetadataManager.writeStructuredMetadataWithVerification(
            StructuredMetadata(id3v2Frames: [
                .init(frameID: "TDRC", type: "text", values: [year]),
            ]),
            to: url
        )
    }

    @Test func infoOnlyWAVReportsNoID3v2AndReadsICRDYear() throws {
        try HardeningFixture.withCopy("wav", name: "info-only") { url in
            try Self.seedICRD("1998", at: url)
            #expect(try Self.wavHasID3v2(url) == false)
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(snapshot.structured.id3v2MajorVersion == nil)
            #expect(snapshot.structured.id3v2Frames.isEmpty)
            #expect(snapshot.basic.year == "1998")
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).year == "1998")
            #expect(snapshot.raw.properties.first { $0.key == "DATE" }?.values == ["1998"])
            #expect(try Self.wavInfoValue("ICRD", url) == "1998")
        }
    }

    @Test func realID3v2WAVRemainsAuthoritativeOverINFO() throws {
        try HardeningFixture.withCopy("wav", name: "info-only") { url in
            try Self.seedICRD("1998", at: url)
            try Self.addID3v2Year("2004", at: url)
            #expect(try Self.wavHasID3v2(url))
            #expect(try Self.wavInfoValue("ICRD", url) == "1998")
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(snapshot.structured.id3v2MajorVersion == 4)
            #expect(snapshot.basic.year == "2004")
        }
    }

    @Test func id3v1OnlyMP3FallsBackToLegacyYear() throws {
        try HardeningFixture.withCopy("mp3", name: "testAudioFile") { url in
            let audio = try Self.mp3WithoutTags(url)
            let legacy = Self.legacyTag(year: "1999")
            try (audio + legacy).write(to: url)
            #expect(try Data(contentsOf: url).prefix(3) != Data("ID3".utf8))
            #expect(try Self.id3v1Year(url) == "1999")
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(snapshot.structured.id3v2MajorVersion == nil)
            #expect(snapshot.structured.id3v2Frames.isEmpty)
            #expect(snapshot.basic.year == "1999")
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).year == "1999")
            #expect(snapshot.raw.properties.first { $0.key == "DATE" }?.values == ["1999"])
            #expect(snapshot.raw.properties.first { $0.key == "YEAR" } == nil)
            try TagLibMetadataManager.applyRawMetadataPatch(.init(valuesToSet: ["TITLE": ["Edited"]]), to: url)
            let promoted = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(promoted.basic.year == "1999")
            #expect(promoted.basic.date.isEmpty)
            #expect(promoted.raw.properties.first { $0.key == "DATE" }?.values == ["1999"])
            #expect(try Data(contentsOf: url).suffix(128) == legacy)
        }
    }

    @Test(arguments: RawSurface.allCases)
    func firstRawMPEGWriteKeepsExplicitYearAndDate(_ surface: RawSurface) throws {
        try HardeningFixture.withCopy("mp3", name: "testAudioFile") { url in
            let audio = try Self.mp3WithoutTags(url)
            let legacy = Self.legacyTag(year: "1987")
            try (audio + legacy).write(to: url)
            let input = ["TITLE": "Edited", "YEAR": "1999", "DATE": "2024-06-07"]
            let values = input.mapValues { [$0] }
            switch surface {
            case .bridgeScalar:
                try TagLibMetadataExtractor.writeRawPropertyMap(input, to: url)
            case .bridgeValues:
                try TagLibMetadataExtractor.writeRawPropertyMapValues(values, to: url)
            case .merge:
                try TagLibMetadataManager.applyRawMetadataPatch(.init(valuesToSet: values), to: url)
            case .replaceScalar:
                try TagLibMetadataManager.writeRawMetadataPropertyMapWithVerification(input, to: url)
            case .replaceValues:
                try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(values, to: url)
            case .structured:
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    .init(properties: values.map { .init(key: $0.key, values: $0.value) }),
                    to: url, includeProperties: true
                )
            }
            let bytes = try Data(contentsOf: url)
            let frames = try HardeningFixture.frames(bytes)
            #expect(frames["TDRC"] == [Data([3]) + Data("1999".utf8)])
            #expect(frames["TXXX"]?.contains(Data([3]) + Data("DATE\02024-06-07".utf8)) == true)
            #expect(bytes.suffix(audio.count + legacy.count) == audio + legacy)
        }
    }

    @Test func firstRawMPEGDeltaKeepsInheritedAndRequestedDatesSeparate() throws {
        try HardeningFixture.withCopy("mp3", name: "testAudioFile") { url in
            let audio = try Self.mp3WithoutTags(url)
            let legacy = Self.legacyTag(year: "1987")
            let cases: [(patch: RawMetadataPatch, year: String, date: String)] = [
                (.init(valuesToSet: ["YEAR": ["1999"]]), "1999", ""),
                (.init(valuesToSet: ["DATE": ["2024-06-07"]]), "1987", "2024-06-07"),
                (.init(removingKeys: ["DATE"]), "", ""),
            ]
            for (patch, year, date) in cases {
                try (audio + legacy).write(to: url)
                try TagLibMetadataManager.applyRawMetadataPatch(patch, to: url)
                let result = try TagLibMetadataManager.readMetadataResult(from: url)
                #expect(result.year == year)
                #expect(result.date == date)
                #expect(try Data(contentsOf: url).suffix(128) == legacy)
            }
        }
    }

    @Test(arguments: [RawSurface.replaceScalar, .replaceValues, .structured], LegacyTag.allCases)
    func firstMPEGWriteVerifiesContentGroupAndWorkSeparately(_ surface: RawSurface, _ source: LegacyTag) throws {
        try HardeningFixture.withCopy("mp3", name: "testAudioFile") { url in
            let audio = try Self.mp3WithoutTags(url)
            let original: Data
            switch source {
            case .id3v1:
                original = audio + Self.legacyTag(year: "1987")
            case .apev2:
                try HardeningFixture.writeAPE(
                    audio: audio, items: ["TITLE": .init(flags: 0, value: Data("Legacy title".utf8))], to: url
                )
                original = try Data(contentsOf: url)
            }
            for includesWork in [false, true] {
                try original.write(to: url)
                var input = ["TITLE": "Edited", "CONTENTGROUP": "Content group"]
                if includesWork { input["WORK"] = "Work" }
                let values = input.mapValues { [$0] }
                switch surface {
                case .replaceScalar:
                    try TagLibMetadataManager.writeRawMetadataPropertyMapWithVerification(input, to: url)
                case .replaceValues:
                    try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(values, to: url)
                case .structured:
                    try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                        .init(properties: values.map { .init(key: $0.key, values: $0.value) }),
                        to: url, includeProperties: true
                    )
                default:
                    Issue.record("Unexpected write surface")
                    return
                }
                let bytes = try Data(contentsOf: url)
                let frames = try HardeningFixture.frames(bytes)
                let workPrefix = Data([3]) + Data("WORK\0".utf8)
                #expect(frames["TIT1"] == [Data([3]) + Data("Content group".utf8)])
                #expect((frames["TXXX"] ?? []).filter { $0.starts(with: workPrefix) }
                        == (includesWork ? [workPrefix + Data("Work".utf8)] : []))
                #expect(bytes.suffix(original.count) == original)
            }
        }
    }

    @Test func realID3v2MP3RemainsAuthoritativeOverID3v1() throws {
        try HardeningFixture.withCopy("mp3", name: "testAudioFile") { url in
            let audio = try Self.mp3WithoutTags(url)
            let legacy = Self.legacyTag(year: "1999")
            try (audio + legacy).write(to: url)
            try Self.addID3v2Year("2004", at: url)
            #expect(try Data(contentsOf: url).prefix(3) == Data("ID3".utf8))
            #expect(try Self.id3v1Year(url) == "1999")
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(snapshot.structured.id3v2MajorVersion == 4)
            #expect(snapshot.basic.year == "2004")
        }
    }
}

private enum F09Error: Error {
    case invalidWAV
    case invalidMP3
    case invalidID3v1
}
