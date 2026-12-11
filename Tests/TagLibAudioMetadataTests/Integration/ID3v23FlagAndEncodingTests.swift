import Foundation
import Testing
import TagLibAudioMetadata

/// F-04 flag and nonstandard-encoding decisions. Flagged or grouped date frames
/// cannot retain their frame headers through TagLib's save path, so they are a
/// preflight read-only rejection with byte-for-byte rollback. Nonstandard v2.3
/// UTF-8 date text is accepted on read and survives unrelated facade edits.
struct ID3v23FlagAndEncodingTests {
    static let flagRejectionReason =
        "ID3v2.3 date frames with status, format, or grouping flags cannot be preserved on save."

    enum FlagLayout: String, CaseIterable, Sendable {
        case statusAlter
        case statusFileAlter
        case statusReadOnly
        case grouping
        case statusAndGrouping

        var status: UInt8 {
            switch self {
            case .statusAlter, .statusAndGrouping: 0x20
            case .statusFileAlter: 0x40
            case .statusReadOnly: 0x80
            case .grouping: 0
            }
        }

        var format: UInt8 {
            switch self {
            case .grouping, .statusAndGrouping: 0x20
            default: 0
            }
        }

        var groupID: UInt8? {
            switch self {
            case .grouping, .statusAndGrouping: 7
            default: nil
            }
        }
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
                    MetadataPatch(fields: [.title: .text("Unrelated Edit")]),
                    to: url
                )
            case .basic:
                try TagLibMetadataManager.updateBasicMetadata(at: url) {
                    $0.title = "Unrelated Edit"
                }
            case .raw:
                try TagLibMetadataManager.applyRawMetadataPatch(
                    RawMetadataPatch(valuesToSet: ["TITLE": ["Unrelated Edit"]]),
                    to: url
                )
            case .structured:
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(id3v2Frames: [
                        .init(frameID: "TIT2", type: "text", values: ["Unrelated Edit"]),
                    ]),
                    to: url
                )
            }
        }
    }

    private static let expectedDates: [String: [String]] = [
        "TYER": ["2004"],
        "TDAT": ["0906"],
        "TORY": ["1999"],
    ]

    private static func seedFlagged(_ url: URL, layout: FlagLayout) throws {
        let frames = ContractID3Seed.frame(
            "TYER",
            ContractID3Seed.text("TYER", "2004", encoding: 0),
            status: layout.status,
            format: layout.format,
            groupID: layout.groupID
        )
            + ContractID3Seed.frame("TDAT", ContractID3Seed.text("TDAT", "0906", encoding: 0))
            + ContractID3Seed.frame("TORY", ContractID3Seed.text("TORY", "1999", encoding: 0))
            + ContractID3Seed.frame("TIT2", ContractID3Seed.text("TIT2", "Seed", encoding: 0))
        try ContractID3Seed.seedMP3(url, tag: try ContractID3Seed.tag(frames, version: 3))
    }

    private static func seedUTF8(_ url: URL) throws {
        func utf8Text(_ value: String) -> Data {
            Data([3]) + Data(value.utf8) + Data([0])
        }
        let frames = ContractID3Seed.frame("TYER", utf8Text("2024"))
            + ContractID3Seed.frame("TDAT", utf8Text("1508"))
            + ContractID3Seed.frame("TORY", utf8Text("1999"))
            + ContractID3Seed.frame("TIT2", ContractID3Seed.text("TIT2", "Seed", encoding: 3))
        try ContractID3Seed.seedMP3(url, tag: try ContractID3Seed.tag(frames, version: 3))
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

    private static func expectFlagRejection(_ surface: Surface, at url: URL) {
        do {
            try surface.apply(to: url)
            Issue.record("\(surface.rawValue) unexpectedly accepted a flagged ID3v2.3 date layout")
        } catch TagLibManagerError.unsupportedWritePolicy(let reason) {
            #expect(reason == Self.flagRejectionReason)
        } catch {
            Issue.record("\(surface.rawValue) threw an unexpected error: \(error)")
        }
    }

    @Test(arguments: FlagLayout.allCases, Surface.allCases)
    func flaggedDateLayoutRejectsWithoutMutation(
        _ layout: FlagLayout,
        _ surface: Surface
    ) throws {
        try ContractFixture.withCopy("mp3") { url in
            try Self.seedFlagged(url, layout: layout)
            let before = try ContractID3Oracle.read(url)
            #expect(before.version == 3)
            #expect(before.frame("TYER")?.status == layout.status)
            #expect(before.frame("TYER")?.format == layout.format)
            #expect(before.frame("TYER")?.groupID == layout.groupID)
            let beforeBytes = try ContractFixture.bytes(url)

            Self.expectFlagRejection(surface, at: url)

            #expect(try ContractFixture.bytes(url) == beforeBytes)
            let after = try ContractID3Oracle.read(url)
            #expect(after.version == 3)
            #expect(after.frame("TYER")?.status == layout.status)
            #expect(after.frame("TYER")?.format == layout.format)
            #expect(after.frame("TYER")?.groupID == layout.groupID)
            #expect(after.frame("TYER")?.text == "2004")
            #expect(after.frame("TDAT")?.text == "0906")
            #expect(after.frame("TORY")?.text == "1999")
            #expect(after.audio == before.audio)
        }
    }

    @Test(arguments: Surface.allCases)
    func utf8DateTextReadsAndSurvivesUnrelatedEdit(_ surface: Surface) throws {
        try ContractFixture.withCopy("mp3") { url in
            try Self.seedUTF8(url)
            let before = try ContractID3Oracle.read(url)
            #expect(before.version == 3)
            #expect(before.frame("TYER")?.payload.first == 3)
            #expect(before.frame("TDAT")?.payload.first == 3)
            #expect(before.frame("TORY")?.payload.first == 3)
            let beforeDates = try Self.dates(at: url)
            #expect(beforeDates == [
                "TYER": ["2024"],
                "TDAT": ["1508"],
                "TORY": ["1999"],
            ])

            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(snapshot.structured.id3v2MajorVersion == 3)
            #expect(snapshot.basic.year == "2024")
            #expect(snapshot.basic.date == "1508")

            try surface.apply(to: url)

            #expect(try TagLibMetadataManager.readMetadataResult(from: url).title == "Unrelated Edit")
            let afterDates = try Self.dates(at: url)
            #expect(afterDates == beforeDates)
            let after = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(after.basic.year == snapshot.basic.year)
            #expect(after.basic.date == snapshot.basic.date)
            #expect(after.structured.id3v2MajorVersion == 3)
        }
    }

    @Test func utf8ProtectedDateChangeRejectsWithoutMutation() throws {
        try ContractFixture.withCopy("mp3") { url in
            try Self.seedUTF8(url)
            let original = try ContractFixture.bytes(url)
            #expect(throws: MetadataPatchValidationError.unsupportedFieldForFormat(
                field: .year,
                format: "ID3v2.3 independent dates (read-only)"
            )) {
                try TagLibMetadataManager.applyMetadataPatch(
                    MetadataPatch(fields: [.year: .text("2025")]),
                    to: url
                )
            }
            #expect(try ContractFixture.bytes(url) == original)
        }
    }
}
