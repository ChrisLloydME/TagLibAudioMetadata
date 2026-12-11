import Foundation
import Testing
import TagLibAudioMetadata

/// F-04 trailing-terminator regressions. A single legal Latin-1 or UTF-16 NUL
/// terminator is semantically part of the ID3v2.3 text encoding, not an empty
/// date value. Non-date edits must preserve the literal date owners; a real
/// protected date change must reject without touching the original bytes.
struct ID3v23TerminatorTests {
    enum TextEncoding: String, CaseIterable, Sendable {
        case latin1
        case utf16
    }

    enum Surface: String, CaseIterable, Sendable {
        case typed
        case basic
        case raw
        case structured

        func apply(to url: URL) throws {
            switch self {
            case .typed:
                try TagLibMetadataManager.applyMetadataPatch(
                    MetadataPatch(fields: [.title: .text("Edited")]),
                    to: url
                )
            case .basic:
                try TagLibMetadataManager.updateBasicMetadata(at: url) {
                    $0.title = "Edited"
                }
            case .raw:
                try TagLibMetadataManager.applyRawMetadataPatch(
                    RawMetadataPatch(valuesToSet: ["TITLE": ["Edited"]]),
                    to: url
                )
            case .structured:
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(id3v2Frames: [
                        .init(frameID: "TIT2", type: "text", values: ["Edited"]),
                    ]),
                    to: url
                )
            }
        }
    }

    private static let expectedDates: [String: [String]] = [
        "TYER": ["2024"],
        "TDAT": ["1508"],
        "TORY": ["1999"],
    ]

    private static func withV23Tag(_ encoding: TextEncoding, _ body: (URL) throws -> Void) throws {
        try HardeningFixture.withCopy("mp3", name: "testAudioFile") { url in
            try writeV23Tag(to: url, encoding: encoding)
            try body(url)
        }
    }

    private static func writeV23Tag(to url: URL, encoding: TextEncoding) throws {
        var audio = try Data(contentsOf: url)
        if audio.starts(with: Data("ID3".utf8)) {
            guard audio.count >= 10 else { throw TagLibManagerError.invalidFile }
            let size = audio[6..<10].reduce(0) { ($0 << 7) | Int($1) }
            guard size <= audio.count - 10 else { throw TagLibManagerError.invalidFile }
            audio = Data(audio.dropFirst(10 + size))
        }

        var body = Data()
        for (identifier, value) in [("TYER", "2024"), ("TDAT", "1508"), ("TORY", "1999")] {
            let payload = textPayload(value, encoding: encoding)
            body.append(Data(identifier.utf8))
            body.append(HardeningFixture.number(UInt64(payload.count), bytes: 4))
            body.append(contentsOf: [0, 0])
            body.append(payload)
        }
        let header = Data([0x49, 0x44, 0x33, 3, 0, 0]) + syncsafe(body.count)
        try (header + body + audio).write(to: url)
    }

    private static func textPayload(_ value: String, encoding: TextEncoding) -> Data {
        switch encoding {
        case .latin1:
            return Data([0])
                + (value.data(using: .isoLatin1) ?? Data(value.utf8))
                + Data([0])
        case .utf16:
            var payload = Data([1, 0xFF, 0xFE])
            for unit in value.utf16 {
                payload.append(UInt8(unit & 0xFF))
                payload.append(UInt8(unit >> 8))
            }
            payload.append(contentsOf: [0, 0])
            return payload
        }
    }

    private static func syncsafe(_ value: Int) -> Data {
        Data([
            UInt8((value >> 21) & 0x7F),
            UInt8((value >> 14) & 0x7F),
            UInt8((value >> 7) & 0x7F),
            UInt8(value & 0x7F),
        ])
    }

    private static func dates(at url: URL) throws -> [String: [String]] {
        var result: [String: [String]] = [:]
        for frame in try IndependentLegacyID3DateProbe.frames(at: url) {
            guard let identifier = frame["id"] as? String,
                  let values = frame["values"] as? [String] else { continue }
            result[identifier] = values
        }
        return result
    }

    @Test(arguments: TextEncoding.allCases, Surface.allCases)
    func nonDateEditPreservesLegalTerminator(
        _ encoding: TextEncoding,
        _ surface: Surface
    ) throws {
        try Self.withV23Tag(encoding) { url in
            #expect(try Self.dates(at: url) == Self.expectedDates)
            let beforeBasic = try TagLibMetadataManager.readSnapshot(from: url).basic
            #expect(beforeBasic.year == "2024")
            #expect(beforeBasic.date == "1508")

            try surface.apply(to: url)

            #expect(try TagLibMetadataManager.readMetadataResult(from: url).title == "Edited")
            #expect(try Self.dates(at: url) == Self.expectedDates)
            let afterBasic = try TagLibMetadataManager.readSnapshot(from: url).basic
            #expect(afterBasic.year == beforeBasic.year)
            #expect(afterBasic.date == beforeBasic.date)
        }
    }

    @Test(arguments: TextEncoding.allCases)
    func protectedDateChangeRejectsAndLeavesOriginalBytes(_ encoding: TextEncoding) throws {
        try Self.withV23Tag(encoding) { url in
            let original = try Data(contentsOf: url)
            #expect(throws: MetadataPatchValidationError.unsupportedFieldForFormat(
                field: .year,
                format: "ID3v2.3 independent dates (read-only)"
            )) {
                try TagLibMetadataManager.applyMetadataPatch(
                    MetadataPatch(fields: [.year: .text("2025")]),
                    to: url
                )
            }
            #expect(try Data(contentsOf: url) == original)
        }
    }
}
