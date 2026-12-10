import Foundation
import Testing
import CTagLibBridge
@testable import TagLibAudioMetadata

/// F-09 raw-write coverage. A key owned by RIFF INFO is single-valued. A raw
/// multi-value request for such an owner must reject before mutation, including
/// with verification disabled. ID3v2 remains free to store multiple values.
struct F09WAVInfoWriteTests {
    @Test(arguments: [true, false])
    func typedYearRemovalRejectsBeforeStagingWhileInfoYearExists(_ hasID3Year: Bool) throws {
        try HardeningFixture.withCopy("wav", name: "info-only") { url in
            try Self.seedInfo("ICRD", "1998", at: url)
            try Self.addID3v2Artist(["ID3 artist"], at: url)
            if hasID3Year {
                try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.year: .text("2020")]), to: url)
            }
            let before = try Data(contentsOf: url)
            MetadataFileTransaction.$willStageForTesting.withValue({ _ in
                Issue.record("Typed year removal must reject before staging when ICRD remains")
            }) {
                #expect(throws: TagLibManagerError.self) {
                    try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.year: .remove]), to: url)
                }
                #expect(throws: TagLibManagerError.self) {
                    try TagLibMetadataManager.updateBasicMetadata(at: url) { $0.year = "" }
                }
            }
            #expect(try Data(contentsOf: url) == before)
            try Surface.structured.applyStructured("DATE", [], to: url)
            try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.year: .remove]), to: url)
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).year.isEmpty)
        }
    }

    @Test(arguments: ["syncBasicFieldsToInfo", "bogusPolicy"])
    func bridgeRejectsUnsupportedRIFFPolicy(_ policy: String) throws {
        try HardeningFixture.withCopy("wav", name: "info-only") { url in
            let before = try Data(contentsOf: url)
            #expect(throws: (any Error).self) {
                try TagLibMetadataExtractor.writeStructuredMetadata([
                    "riffPolicy": policy as NSString,
                    "properties": [["key": "ARTIST", "values": ["Changed"]]] as NSArray,
                ], to: url)
            }
            #expect(try Data(contentsOf: url) == before)
        }
    }

    enum Surface: String, CaseIterable, Sendable {
        case delta
        case mergeVerifyOff
        case replaceVerifyOff
        case structured
        case structuredVerifyOff
        case bridgeStructured

        func apply(_ values: [String], to url: URL) throws {
            switch self {
            case .delta:
                try TagLibMetadataManager.applyRawMetadataPatch(
                    RawMetadataPatch(valuesToSet: ["ARTIST": values]),
                    to: url
                )
            case .mergeVerifyOff:
                try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                    ["ARTIST": values],
                    to: url,
                    mode: .merge,
                    verifyAfterWrite: false
                )
            case .replaceVerifyOff:
                try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                    ["ARTIST": values],
                    to: url,
                    mode: .replace,
                    verifyAfterWrite: false
                )
            case .structured, .structuredVerifyOff, .bridgeStructured:
                try applyStructured("ARTIST", values, to: url)
            }
        }

        func applyStructured(_ key: String, _ values: [String], to url: URL) throws {
            if self == .bridgeStructured {
                try TagLibMetadataExtractor.writeStructuredMetadata(
                    ["properties": [["key": key, "values": values]] as NSArray], to: url
                )
            } else {
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    .init(properties: [.init(key: key, values: values)]),
                    to: url, includeProperties: true, verifyAfterWrite: self != .structuredVerifyOff
                )
            }
        }
    }

    @Test(arguments: [Surface.structured, .structuredVerifyOff, .bridgeStructured])
    func structuredDateUpdatesAndRemovesTheInfoOwner(_ surface: Surface) throws {
        try HardeningFixture.withCopy("wav", name: "info-only") { url in
            try Self.seedInfo("ICRD", "1998", at: url)
            let audio = try Self.wavChunks(url).first { $0.id == "data" }?.payload
            let original = try Data(contentsOf: url)
            #expect(throws: (any Error).self) {
                try surface.applyStructured("YEAR", ["2024"], to: url)
            }
            #expect(try Data(contentsOf: url) == original)
            try surface.applyStructured("DATE", ["2024"], to: url)
            #expect(try Self.infoValue("ICRD", url) == "2024")
            #expect(try Self.hasID3v2(url) == false)
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).year == "2024")
            try surface.applyStructured("DATE", [], to: url)
            #expect(try Self.infoValue("ICRD", url) == nil)
            #expect(try Self.hasID3v2(url) == false)
            #expect(try Self.wavChunks(url).first { $0.id == "data" }?.payload == audio)
        }
    }

    @Test func unrelatedID3FrameDoesNotHideInfoYear() throws {
        try HardeningFixture.withCopy("wav", name: "info-only") { url in
            try Self.seedInfo("ICRD", "1998", at: url)
            try Self.addID3v2Artist(["Artist in ID3"], at: url)
            #expect(try Self.infoValue("ICRD", url) == "1998")
            #expect(try TagLibMetadataExtractor.extractMetadata(from: url).year == "1998")
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).year == "1998")
        }
    }

    private static func littleEndian(_ value: Int) -> Data {
        Data((0..<4).map { UInt8((value >> ($0 * 8)) & 0xFF) })
    }

    private static func integer(_ data: Data, _ offset: Int) -> Int {
        (0..<4).reduce(0) { $0 | Int(data[offset + $1]) << ($1 * 8) }
    }

    private static func seedInfo(_ identifier: String, _ value: String, at url: URL) throws {
        var data = try Data(contentsOf: url)
        var text = Data(value.utf8)
        text.append(0)
        var item = Data(identifier.utf8) + littleEndian(text.count) + text
        if text.count % 2 != 0 { item.append(0) }
        var offset = 12
        while offset + 8 <= data.count {
            let length = integer(data, offset + 4)
            let start = offset + 8
            guard length <= data.count - start else { throw F09WriteError.invalidWAV }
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
        throw F09WriteError.invalidWAV
    }

    private static func wavChunks(_ url: URL) throws -> [(id: String, payload: Data)] {
        let data = try Data(contentsOf: url)
        guard data.count >= 12, data.prefix(4) == Data("RIFF".utf8), data[8..<12] == Data("WAVE".utf8) else {
            throw F09WriteError.invalidWAV
        }
        var result: [(String, Data)] = []
        var offset = 12
        while offset + 8 <= data.count {
            let length = integer(data, offset + 4)
            let start = offset + 8
            guard length <= data.count - start else { throw F09WriteError.invalidWAV }
            result.append((String(decoding: data[offset..<(offset + 4)], as: UTF8.self),
                           Data(data[start..<(start + length)])))
            offset = start + length + (length % 2)
        }
        return result
    }

    private static func infoValue(_ identifier: String, _ url: URL) throws -> String? {
        for chunk in try wavChunks(url) where chunk.id == "LIST" && chunk.payload.prefix(4) == Data("INFO".utf8) {
            var offset = 4
            while offset + 8 <= chunk.payload.count {
                let length = integer(chunk.payload, offset + 4)
                let start = offset + 8
                guard length <= chunk.payload.count - start else { throw F09WriteError.invalidWAV }
                if chunk.payload[offset..<(offset + 4)] == Data(identifier.utf8) {
                    return String(data: chunk.payload[start..<(start + length)], encoding: .isoLatin1)?
                        .trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
                }
                offset = start + length + (length % 2)
            }
        }
        return nil
    }

    private static func hasID3v2(_ url: URL) throws -> Bool {
        try wavChunks(url).contains { $0.id == "ID3 " }
    }

    private static func addID3v2Artist(_ values: [String], at url: URL) throws {
        try TagLibMetadataManager.writeStructuredMetadataWithVerification(
            StructuredMetadata(id3v2Frames: [
                .init(frameID: "TPE1", type: "text", values: values),
            ]),
            to: url
        )
    }

    private static func id3v2ArtistValues(_ url: URL) throws -> [String] {
        let payloads = try IndependentID3ContainerProbe.read(url).frames["TPE1"] ?? []
        return payloads.flatMap { payload -> [String] in
            guard let encoding = payload.first else { return [] }
            let body = payload.dropFirst()
            let text: String?
            switch encoding {
            case 0: text = String(data: body, encoding: .isoLatin1)
            case 3: text = String(data: body, encoding: .utf8)
            default: text = nil
            }
            return text?.components(separatedBy: "\0") ?? []
        }
    }

    private static func expectRejection(_ surface: Surface, at url: URL) {
        do {
            try surface.apply(["Artist A", "Artist B"], to: url)
            Issue.record("\(surface.rawValue) unexpectedly wrote multiple values to a RIFF INFO owner")
        } catch TagLibManagerError.operationFailedWithUnderlying(let error) {
            #expect(error.domain == "TagLibMetadataExtractor")
            #expect(error.code == 9255)
            #expect(error.localizedDescription.contains("RIFF INFO property ARTIST"))
        } catch let error as NSError {
            #expect(error.domain == "TagLibMetadataExtractor")
            #expect(error.code == 9255)
            #expect(error.localizedDescription.contains("RIFF INFO property ARTIST"))
        }
    }

    @Test(arguments: Surface.allCases)
    func existingInfoOwnerRejectsMultiValueBeforeMutation(_ surface: Surface) throws {
        try HardeningFixture.withCopy("wav", name: "info-only") { url in
            try Self.seedInfo("IART", "Original", at: url)
            try Self.seedInfo("ICRD", "1998", at: url)
            #expect(try Self.infoValue("IART", url) == "Original")
            let beforeBytes = try Data(contentsOf: url)

            Self.expectRejection(surface, at: url)

            #expect(try Data(contentsOf: url) == beforeBytes)
            #expect(try Self.infoValue("IART", url) == "Original")
            #expect(try Self.infoValue("ICRD", url) == "1998")
            #expect(try Self.hasID3v2(url) == false)
        }
    }

    @Test func singleValueInfoUpdateRemainsRepresentable() throws {
        try HardeningFixture.withCopy("wav", name: "info-only") { url in
            try Self.seedInfo("IART", "Original", at: url)
            try Self.seedInfo("ICRD", "1998", at: url)
            try Surface.delta.apply(["Updated Artist"], to: url)
            #expect(try Self.infoValue("IART", url) == "Updated Artist")
            #expect(try Self.infoValue("ICRD", url) == "1998")
            #expect(try Self.hasID3v2(url) == false)
        }
    }

    @Test func id3v2MultiValueControlSucceeds() throws {
        try HardeningFixture.withCopy("wav", name: "info-only") { url in
            try Self.seedInfo("ICRD", "1998", at: url)
            try Self.addID3v2Artist(["Original"], at: url)
            #expect(try Self.hasID3v2(url))
            #expect(try Self.infoValue("IART", url) == nil)

            try Surface.delta.apply(["Artist A", "Artist B"], to: url)

            #expect(try Self.id3v2ArtistValues(url) == ["Artist A", "Artist B"])
            #expect(try Self.infoValue("IART", url) == nil)
            #expect(try Self.infoValue("ICRD", url) == "1998")
        }
    }

    @Test func dualOwnerKeepsExistingSingleUpdateContract() throws {
        try HardeningFixture.withCopy("wav", name: "info-only") { url in
            try Self.seedInfo("IART", "Info Artist", at: url)
            try Self.addID3v2Artist(["ID3 Artist"], at: url)
            let beforeBytes = try Data(contentsOf: url)

            Self.expectRejection(.delta, at: url)
            #expect(try Data(contentsOf: url) == beforeBytes)
            #expect(try Self.infoValue("IART", url) == "Info Artist")
            #expect(try Self.id3v2ArtistValues(url) == ["ID3 Artist"])

            try Surface.delta.apply(["Updated Artist"], to: url)
            #expect(try Self.infoValue("IART", url) == "Updated Artist")
            #expect(try Self.id3v2ArtistValues(url) == ["Updated Artist"])
        }
    }
}

private enum F09WriteError: Error {
    case invalidWAV
}
