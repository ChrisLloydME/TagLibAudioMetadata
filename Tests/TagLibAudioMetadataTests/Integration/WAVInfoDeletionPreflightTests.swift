import Foundation
import Testing
import CTagLibBridge
@testable import TagLibAudioMetadata

/// C-04 coverage: WAV RIFF INFO field ownership and pre-staging rejection when
/// Basic or Typed deletion would resurface a RIFF INFO value.
struct WAVInfoDeletionPreflightTests {
    private final class StageFlag: @unchecked Sendable {
        var staged = false
    }

    enum OwnershipState: String, CaseIterable, Sendable {
        case infoOnly
        case both
        case id3v2Only
    }

    struct FieldSpec: Sendable, CustomTestStringConvertible {
        let field: MetadataFieldKey
        let infoFourCC: String
        let id3FrameID: String
        let rawKey: String
        let infoValue: String
        let id3Value: String
        let infoProjectsToPropertyMap: Bool

        var testDescription: String {
            "\(field.rawValue)(\(infoFourCC))"
        }

        func clearBasic(_ meta: inout BasicMetadata) {
            switch field {
            case .title: meta.title = ""
            case .artist: meta.artist = ""
            case .album: meta.album = ""
            case .genre: meta.genre = ""
            case .comment: meta.comment = ""
            case .copyright: meta.copyright = ""
            case .composer: meta.composer = ""
            case .year: meta.year = ""
            default: break
            }
        }

        func readBasic(_ meta: BasicMetadata) -> String {
            switch field {
            case .title: meta.title
            case .artist: meta.artist
            case .album: meta.album
            case .genre: meta.genre
            case .comment: meta.comment
            case .copyright: meta.copyright
            case .composer: meta.composer
            case .year: meta.year
            default: ""
            }
        }
    }

    private static let allFieldSpecs: [FieldSpec] = [
        FieldSpec(field: .title, infoFourCC: "INAM", id3FrameID: "TIT2", rawKey: "TITLE", infoValue: "Info Title", id3Value: "ID3 Title", infoProjectsToPropertyMap: true),
        FieldSpec(field: .artist, infoFourCC: "IART", id3FrameID: "TPE1", rawKey: "ARTIST", infoValue: "Info Artist", id3Value: "ID3 Artist", infoProjectsToPropertyMap: true),
        FieldSpec(field: .album, infoFourCC: "IPRD", id3FrameID: "TALB", rawKey: "ALBUM", infoValue: "Info Album", id3Value: "ID3 Album", infoProjectsToPropertyMap: true),
        FieldSpec(field: .genre, infoFourCC: "IGNR", id3FrameID: "TCON", rawKey: "GENRE", infoValue: "Jazz", id3Value: "Rock", infoProjectsToPropertyMap: true),
        FieldSpec(field: .comment, infoFourCC: "ICMT", id3FrameID: "COMM", rawKey: "COMMENT", infoValue: "Info Comment", id3Value: "ID3 Comment", infoProjectsToPropertyMap: true),
        FieldSpec(field: .copyright, infoFourCC: "ICOP", id3FrameID: "TCOP", rawKey: "COPYRIGHT", infoValue: "Info Copyright", id3Value: "ID3 Copyright", infoProjectsToPropertyMap: true),
        FieldSpec(field: .composer, infoFourCC: "IMUS", id3FrameID: "TCOM", rawKey: "COMPOSER", infoValue: "Info Composer", id3Value: "ID3 Composer", infoProjectsToPropertyMap: true),
        FieldSpec(field: .year, infoFourCC: "ICRD", id3FrameID: "TDRC", rawKey: "DATE", infoValue: "1998", id3Value: "2024", infoProjectsToPropertyMap: true),
    ]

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
            guard length <= data.count - start else { throw WAVInfoTestError.invalidWAV }
            if data[offset..<(offset + 4)] == Data("LIST".utf8), length >= 4,
               data[start..<(start + 4)] == Data("INFO".utf8) {
                // Replace existing subchunk with the same identifier if present.
                var subOffset = start + 4
                let listEnd = start + length
                while subOffset + 8 <= listEnd {
                    let subLen = integer(data, subOffset + 4)
                    let subStart = subOffset + 8
                    let subEnd = subStart + subLen + (subLen % 2)
                    guard subEnd <= listEnd else { throw WAVInfoTestError.invalidWAV }
                    if data[subOffset..<(subOffset + 4)] == Data(identifier.utf8) {
                        data.replaceSubrange(subOffset..<subEnd, with: item)
                        let newListLen = length - (subEnd - subOffset) + item.count
                        data.replaceSubrange((offset + 4)..<(offset + 8), with: littleEndian(newListLen))
                        data.replaceSubrange(4..<8, with: littleEndian(data.count - 8))
                        try data.write(to: url)
                        return
                    }
                    subOffset = subEnd
                }
                data.insert(contentsOf: item, at: listEnd)
                data.replaceSubrange((offset + 4)..<(offset + 8), with: littleEndian(length + item.count))
                data.replaceSubrange(4..<8, with: littleEndian(data.count - 8))
                try data.write(to: url)
                return
            }
            offset = start + length + (length % 2)
        }
        throw WAVInfoTestError.invalidWAV
    }

    private static func infoValue(_ identifier: String, _ url: URL) throws -> String? {
        let data = try Data(contentsOf: url)
        guard data.count >= 12, data.prefix(4) == Data("RIFF".utf8), data[8..<12] == Data("WAVE".utf8) else {
            throw WAVInfoTestError.invalidWAV
        }
        var offset = 12
        while offset + 8 <= data.count {
            let length = integer(data, offset + 4)
            let start = offset + 8
            guard length <= data.count - start else { throw WAVInfoTestError.invalidWAV }
            if data[offset..<(offset + 4)] == Data("LIST".utf8), length >= 4,
               data[start..<(start + 4)] == Data("INFO".utf8) {
                var subOffset = start + 4
                let listEnd = start + length
                while subOffset + 8 <= listEnd {
                    let subLen = integer(data, subOffset + 4)
                    let subStart = subOffset + 8
                    guard subStart + subLen <= listEnd else { throw WAVInfoTestError.invalidWAV }
                    if data[subOffset..<(subOffset + 4)] == Data(identifier.utf8) {
                        return String(data: data[subStart..<(subStart + subLen)], encoding: .isoLatin1)?
                            .trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
                    }
                    subOffset = subStart + subLen + (subLen % 2)
                }
            }
            offset = start + length + (length % 2)
        }
        return nil
    }

    /// Observe which INFO FourCCs TagLib actually maps into PropertyMap/Basic.
    @Test func probeActualRiffInfoProjection() throws {
        try HardeningFixture.withCopy("wav", name: "info-only") { url in
            for spec in Self.allFieldSpecs {
                try Self.seedInfo(spec.infoFourCC, spec.infoValue, at: url)
            }
            let snap = try TagLibMetadataManager.readSnapshot(from: url)
            let rawKeys = Set(snap.raw.properties.map { $0.key.uppercased() })
            for spec in Self.allFieldSpecs {
                let projected = rawKeys.contains(spec.rawKey) || !spec.readBasic(snap.basic).isEmpty
                #expect(
                    projected == spec.infoProjectsToPropertyMap,
                    "Unexpected RIFF INFO projection for \(spec.testDescription): rawKeys=\(rawKeys.sorted()), basic=\(spec.readBasic(snap.basic))"
                )
            }
        }
    }

    @Test(arguments: allFieldSpecs, OwnershipState.allCases)
    func wavDeletionPreflightMatchesActualInfoOwnership(_ spec: FieldSpec, _ state: OwnershipState) throws {
        try HardeningFixture.withCopy("wav", name: "info-only") { url in
            // Clear any pre-existing INFO fields from the base fixture so each field is isolated.
            try TagLibMetadataManager.eraseAllMetadataWithVerification(from: url)
            // Re-seed an empty-ish INFO anchor only when needed by adding a neutral ID3v2 anchor.
            try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.grouping: .text("Anchor")]), to: url)

            if state == .infoOnly || state == .both {
                // Create a LIST/INFO chunk if erase stripped it.
                if try Self.infoValue("INAM", url) == nil {
                    try Self.appendEmptyInfoListIfNeeded(at: url)
                }
                try Self.seedInfo(spec.infoFourCC, spec.infoValue, at: url)
            }
            if state == .both || state == .id3v2Only {
                try TagLibMetadataManager.applyMetadataPatch(.init(fields: [spec.field: .text(spec.id3Value)]), to: url)
            }

            let beforeBytes = try Data(contentsOf: url)
            let beforeSnap = try TagLibMetadataManager.readSnapshot(from: url)
            let infoResurfaces = (state == .infoOnly || state == .both) && spec.infoProjectsToPropertyMap

            if infoResurfaces {
                #expect(!spec.readBasic(beforeSnap.basic).isEmpty)

                // Typed deletion must reject BEFORE staging and leave bytes untouched.
                let typedStageFlag = StageFlag()
                MetadataFileTransaction.$willStageForTesting.withValue({ _ in typedStageFlag.staged = true }) {
                    #expect(throws: TagLibManagerError.self) {
                        try TagLibMetadataManager.applyMetadataPatch(
                            MetadataPatch(fields: [spec.field: .remove]),
                            to: url
                        )
                    }
                }
                #expect(typedStageFlag.staged == false, "Typed removal of \(spec.testDescription) (\(state)) staged instead of rejecting preflight")
                #expect(try Data(contentsOf: url) == beforeBytes)

                // Basic update deletion must also reject BEFORE staging and leave bytes untouched.
                let basicStageFlag = StageFlag()
                MetadataFileTransaction.$willStageForTesting.withValue({ _ in basicStageFlag.staged = true }) {
                    #expect(throws: TagLibManagerError.self) {
                        try TagLibMetadataManager.updateBasicMetadata(at: url) { meta in
                            spec.clearBasic(&meta)
                        }
                    }
                }
                #expect(basicStageFlag.staged == false, "Basic removal of \(spec.testDescription) (\(state)) staged instead of rejecting preflight")
                #expect(try Data(contentsOf: url) == beforeBytes)

                // Explicit Raw removal removes INFO (and ID3v2) and allows subsequent verification.
                try TagLibMetadataManager.applyRawMetadataPatch(
                    RawMetadataPatch(removingKeys: [spec.rawKey]),
                    to: url
                )
                #expect(try Self.infoValue(spec.infoFourCC, url) == nil)
                let afterRaw = try TagLibMetadataManager.readSnapshot(from: url)
                #expect(spec.readBasic(afterRaw.basic).isEmpty)

                // Re-seed INFO and verify Structured property edit/removal also works explicitly.
                try Self.appendEmptyInfoListIfNeeded(at: url)
                try Self.seedInfo(spec.infoFourCC, spec.infoValue, at: url)
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(properties: [.init(key: spec.rawKey, values: [])]),
                    to: url,
                    includeProperties: true
                )
                #expect(try Self.infoValue(spec.infoFourCC, url) == nil)
            } else {
                // INFO will NOT resurface the field, so Typed deletion must succeed!
                try TagLibMetadataManager.applyMetadataPatch(
                    MetadataPatch(fields: [spec.field: .remove]),
                    to: url
                )
                let afterTyped = try TagLibMetadataManager.readSnapshot(from: url)
                #expect(spec.readBasic(afterTyped.basic).isEmpty)
            }
        }
    }

    @Test func wavUnrelatedInfoAndNonRemovalEditsPreserveInfoAndAllowID3Deletion() throws {
        try HardeningFixture.withCopy("wav", name: "info-only") { url in
            try TagLibMetadataManager.eraseAllMetadataWithVerification(from: url)
            try Self.appendEmptyInfoListIfNeeded(at: url)
            try Self.seedInfo("INAM", "Info Title", at: url)
            try Self.seedInfo("ICRD", "1998", at: url)
            try TagLibMetadataManager.applyMetadataPatch(
                MetadataPatch(fields: [
                    .artist: .text("ID3 Artist"),
                    .standaloneDate: .text("2024-05-06"),
                ]),
                to: url
            )

            // Updating title writes ID3v2 TIT2 and leaves INFO INAM untouched.
            try TagLibMetadataManager.applyMetadataPatch(
                MetadataPatch(fields: [.title: .text("Updated ID3 Title")]),
                to: url
            )
            #expect(try Self.infoValue("INAM", url) == "Info Title")
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).title == "Updated ID3 Title")

            // Deleting ID3v2-only artist and standaloneDate succeeds even while INFO has INAM and ICRD.
            try TagLibMetadataManager.applyMetadataPatch(
                MetadataPatch(fields: [.artist: .remove, .standaloneDate: .remove]),
                to: url
            )
            #expect(try Self.infoValue("INAM", url) == "Info Title")
            #expect(try Self.infoValue("ICRD", url) == "1998")
            let after = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(after.basic.artist.isEmpty)
            #expect(after.basic.date.isEmpty)
            #expect(after.basic.year == "1998")
        }
    }

    @Test(arguments: [false, true])
    func trackTextClearChecksNativeIPRT(verify: Bool) throws {
        try HardeningFixture.withCopy("wav", name: "info-only") { url in
            try TagLibMetadataManager.eraseAllMetadataWithVerification(from: url)
            try Self.appendEmptyInfoListIfNeeded(at: url)
            try Self.seedInfo("IPRT", "7", at: url)
            #expect(try TagLibMetadataManager.readSnapshot(from: url).basic.track == 7)
            try TagLibMetadataManager.writeTrackNumberText("9", discNumberText: "2", to: url)
            let before = try Data(contentsOf: url)

            let stage = StageFlag()
            try MetadataFileTransaction.$willStageForTesting.withValue({ _ in stage.staged = true }) {
                do {
                    try TagLibMetadataManager.writeTrackNumberText(
                        "", discNumberText: nil, to: url, verifyAfterWrite: verify
                    )
                    Issue.record("An empty track request accepted an INFO fallback")
                } catch TagLibManagerError.unsupportedWritePolicy {}
            }
            #expect(!stage.staged)
            #expect(try Data(contentsOf: url) == before)

            try TagLibMetadataManager.writeTrackNumberText("0", discNumberText: nil, to: url)
            let id3 = try ContractID3Oracle.read(url)
            #expect(id3.frame("TRCK")?.payload.dropFirst() == Data("0".utf8))
            #expect(id3.frame("TPOS")?.payload.dropFirst() == Data("2".utf8))
            #expect(try Self.infoValue("IPRT", url) == "7")

            try TagLibMetadataManager.applyRawMetadataPatch(.init(removingKeys: ["TRACKNUMBER"]), to: url)
            #expect(try Self.infoValue("IPRT", url) == nil)
            try Self.appendEmptyInfoListIfNeeded(at: url)
            try Self.seedInfo("IPRT", "7", at: url)
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                .init(properties: [.init(key: "TRACKNUMBER", values: [])]), to: url, includeProperties: true
            )
            #expect(try Self.infoValue("IPRT", url) == nil)

            try TagLibMetadataManager.writeTrackNumberText("9", discNumberText: nil, to: url)
            try TagLibMetadataManager.writeTrackNumberText("", discNumberText: nil, to: url)
            let cleared = try ContractID3Oracle.read(url)
            #expect(cleared.frame("TRCK") == nil)
            #expect(cleared.frame("TPOS")?.payload.dropFirst() == Data("2".utf8))
        }
    }

    private static func appendEmptyInfoListIfNeeded(at url: URL) throws {
        var data = try Data(contentsOf: url)
        var offset = 12
        while offset + 8 <= data.count {
            let length = integer(data, offset + 4)
            let start = offset + 8
            guard length <= data.count - start else { throw WAVInfoTestError.invalidWAV }
            if data[offset..<(offset + 4)] == Data("LIST".utf8), length >= 4,
               data[start..<(start + 4)] == Data("INFO".utf8) {
                return
            }
            offset = start + length + (length % 2)
        }
        let infoList = Data("LIST".utf8) + littleEndian(4) + Data("INFO".utf8)
        data.append(infoList)
        data.replaceSubrange(4..<8, with: littleEndian(data.count - 8))
        try data.write(to: url)
    }
}

private enum WAVInfoTestError: Error {
    case invalidWAV
}
