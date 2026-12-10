import Foundation
import Testing
import CTagLibBridge
@testable import TagLibAudioMetadata

/// Regression coverage for F-10. The four-byte iTunes ID and TV owners are
/// rendered as QuickTime signed 32-bit type-21 data, so their public range is
/// `0...Int32.max`; the eight-byte `plID`/`cnID` owners retain the wider range.
struct MP4IntegerRangeRepairTests {
    struct FourByteCase: Sendable {
        let field: MetadataFieldKey
        let atom: String
    }

    private static let fourByteCases: [FourByteCase] = [
        .init(field: .itunesArtistID, atom: "atID"),
        .init(field: .itunesGenreID, atom: "geID"),
        .init(field: .itunesComposerID, atom: "cmID"),
        .init(field: .itunesCountryID, atom: "sfID"),
        .init(field: .tvEpisode, atom: "tves"),
        .init(field: .tvSeason, atom: "tvsn"),
    ]

    private static let siblingKey = "----:com.apple.iTunes:UNRELATED"

    private func dataHeaders(
        for key: String, in oracle: ContractMP4Oracle
    ) throws -> [(type: UInt32, payload: Data)] {
        guard let rawAtom = oracle.items[key]?.first else { return [] }
        let outer = try ContractMP4Oracle.atoms(rawAtom, 0..<rawAtom.count)
        guard outer.count == 1 else { return [] }
        var headers: [(type: UInt32, payload: Data)] = []
        for child in try ContractMP4Oracle.atoms(rawAtom, outer[0].payload) where child.type == "data" {
            let bytes = Data(rawAtom[child.payload])
            guard bytes.count >= 8 else { continue }
            let type = bytes.prefix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
            headers.append((type: type, payload: Data(bytes.dropFirst(8))))
        }
        return headers
    }

    private func seedSiblings(at url: URL) throws {
        try ContractMP4Seed.seed([
            .init(key: "\u{00A9}nam", value: .text("Sibling Title")),
            .init(key: Self.siblingKey, value: .text("Keep")),
        ], to: url)
    }

    @Test(arguments: fourByteCases)
    func typedPatchWritesInt32BoundaryAndPreservesSiblings(_ testCase: FourByteCase) throws {
        try ContractFixture.withCopy("m4a") { url in
            try seedSiblings(at: url)
            let before = try ContractMP4Oracle.read(url)

            try TagLibMetadataManager.applyMetadataPatch(
                MetadataPatch(fields: [testCase.field: .integer(Int(Int32.max))]),
                to: url
            )

            let after = try ContractMP4Oracle.read(url)
            let headers = try dataHeaders(for: testCase.atom, in: after)
            #expect(headers.count == 1)
            #expect(headers.first?.type == 21)
            #expect(headers.first?.payload.count == 4)
            #expect(headers.first?.payload == Data([0x7F, 0xFF, 0xFF, 0xFF]))
            #expect(try after.integer(testCase.atom) == Int(Int32.max))

            let basic = try TagLibMetadataManager.readMetadataResult(from: url)
            switch testCase.field {
            case .itunesArtistID: #expect(basic.itunesArtistID == String(Int32.max))
            case .itunesGenreID: #expect(basic.itunesGenreID == String(Int32.max))
            case .itunesComposerID: #expect(basic.itunesComposerID == String(Int32.max))
            case .itunesCountryID: #expect(basic.itunesCountryID == String(Int32.max))
            case .tvEpisode: #expect(basic.tvEpisode == Int(Int32.max))
            case .tvSeason: #expect(basic.tvSeason == Int(Int32.max))
            default: Issue.record("Unexpected case \(testCase.field)")
            }

            #expect(after.items["\u{00A9}nam"] == before.items["\u{00A9}nam"])
            #expect(after.items[Self.siblingKey] == before.items[Self.siblingKey])
            #expect(after.audio == before.audio)
        }
    }

    @Test(arguments: fourByteCases)
    func typedPatchRejectsInt32OverflowWithoutMutation(_ testCase: FourByteCase) throws {
        try ContractFixture.withCopy("m4a") { url in
            let before = try ContractFixture.bytes(url)
            for value in [Int(Int32.max) + 1, Int(UInt32.max)] {
                #expect(throws: MetadataPatchValidationError.integerOutOfRange(
                    field: testCase.field, minimum: 0, maximum: Int(Int32.max), actual: value
                )) {
                    try TagLibMetadataManager.applyMetadataPatch(
                        MetadataPatch(fields: [
                            .title: .text("Must not save"),
                            testCase.field: .integer(value),
                        ]),
                        to: url
                    )
                }
                #expect(try ContractFixture.bytes(url) == before)
            }
        }
    }

    @Test func basicMetadataUsesTheSameFourByteRange() throws {
        try ContractFixture.withCopy("m4a") { url in
            let before = try ContractFixture.bytes(url)
            let expected = MetadataPatchValidationError.integerOutOfRange(
                field: .tvEpisode, minimum: 0, maximum: Int(Int32.max), actual: Int(Int32.max) + 1
            )
            #expect(throws: expected) {
                try TagLibMetadataManager.updateBasicMetadata(at: url) {
                    $0.tvEpisode = Int(Int32.max) + 1
                }
            }
            #expect(throws: expected) {
                var basic = try TagLibMetadataManager.readMetadataResult(from: url)
                basic.tvEpisode = Int(Int32.max) + 1
                try TagLibMetadataManager.replaceBasicMetadata(basic, to: url)
            }
            #expect(try ContractFixture.bytes(url) == before)
        }
    }

    @Test func mp4EditorUsesTheSameFourByteRange() throws {
        let cases: [(MetadataFieldKey, String)] = [
            (.itunesArtistID, "atID"),
            (.itunesGenreID, "geID"),
            (.itunesComposerID, "cmID"),
            (.itunesCountryID, "sfID"),
        ]
        for (field, atom) in cases {
            try ContractFixture.withCopy("m4a") { url in
                let version = try TagLibMetadataManager.fileVersion(at: url)
                try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                    [field: .integer(Int(Int32.max))],
                    to: url,
                    expectedVersion: version
                )
                let accepted = try ContractMP4Oracle.read(url)
                let headers = try dataHeaders(for: atom, in: accepted)
                #expect(headers.first?.type == 21)
                #expect(headers.first?.payload == Data([0x7F, 0xFF, 0xFF, 0xFF]))

                let beforeOverflow = try ContractFixture.bytes(url)
                #expect(throws: MetadataPatchValidationError.integerOutOfRange(
                    field: field, minimum: 0, maximum: Int(Int32.max), actual: Int(Int32.max) + 1
                )) {
                    try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                        [field: .integer(Int(Int32.max) + 1)],
                        to: url,
                        expectedVersion: try TagLibMetadataManager.fileVersion(at: url)
                    )
                }
                #expect(try ContractFixture.bytes(url) == beforeOverflow)
            }
        }
    }

    @Test func lowLevelFullModelNarrowsArtistAndGenreOwners() throws {
        let cases: [(MetadataFieldKey, String)] = [
            (.itunesArtistID, "atID"),
            (.itunesGenreID, "geID"),
        ]
        for (field, atom) in cases {
            try ContractFixture.withCopy("m4a") { url in
                let model = try TagLibMetadataExtractor.extractMetadata(from: url)
                if field == .itunesArtistID {
                    model.itunesArtistId = String(Int32.max)
                } else {
                    model.itunesGenreId = String(Int32.max)
                }
                _ = try TagLibMetadataManager.writeTagMetadata(model, to: url)
                let accepted = try ContractMP4Oracle.read(url)
                let headers = try dataHeaders(for: atom, in: accepted)
                #expect(headers.first?.type == 21)
                #expect(headers.first?.payload == Data([0x7F, 0xFF, 0xFF, 0xFF]))

                let beforeOverflow = try ContractFixture.bytes(url)
                if field == .itunesArtistID {
                    model.itunesArtistId = String(Int(Int32.max) + 1)
                } else {
                    model.itunesGenreId = String(Int(Int32.max) + 1)
                }
                #expect(throws: (any Error).self) {
                    try TagLibMetadataExtractor.writeMetadata(model, to: url)
                }
                #expect(try ContractFixture.bytes(url) == beforeOverflow)
            }
        }
    }

    @Test func lowLevelStructuredAtomsEnforceAllSixFourByteOwners() throws {
        for testCase in Self.fourByteCases {
            try ContractFixture.withCopy("m4a") { url in
                let atom = StructuredMP4Atom(
                    key: testCase.atom, type: "uint", value: String(Int32.max)
                )
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(mp4Atoms: [atom]),
                    to: url
                )
                let accepted = try ContractMP4Oracle.read(url)
                let headers = try dataHeaders(for: testCase.atom, in: accepted)
                #expect(headers.first?.type == 21)
                #expect(headers.first?.payload == Data([0x7F, 0xFF, 0xFF, 0xFF]))

                let beforeOverflow = try ContractFixture.bytes(url)
                #expect(throws: (any Error).self) {
                    try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                        StructuredMetadata(mp4Atoms: [
                            .init(
                                key: testCase.atom,
                                type: "uint",
                                value: String(Int(Int32.max) + 1)
                            ),
                        ]),
                        to: url
                    )
                }
                #expect(try ContractFixture.bytes(url) == beforeOverflow)
            }
        }
    }

    @Test func sixtyFourBitOwnersRetainTheirWiderRange() throws {
        let cases: [(MetadataFieldKey, String, [Int])] = [
            (.itunesAlbumID, "plID", [
                Int(Int32.max) + 1, Int(UInt32.max), Int(UInt32.max) + 1, Int(Int64.max),
            ]),
            (.itunesCatalogID, "cnID", [
                Int(Int32.max) + 1, Int(UInt32.max), Int(UInt32.max) + 1, Int(Int64.max),
            ]),
        ]
        for (field, atom, values) in cases {
            for value in values {
                try ContractFixture.withCopy("m4a") { url in
                    try TagLibMetadataManager.applyMetadataPatch(
                        MetadataPatch(fields: [field: .integer(value)]),
                        to: url
                    )
                    let after = try ContractMP4Oracle.read(url)
                    let headers = try dataHeaders(for: atom, in: after)
                    #expect(headers.first?.type == 21)
                    #expect(headers.first?.payload.count == 8)
                    #expect(try after.integer(atom) == value)
                    let basic = try TagLibMetadataManager.readMetadataResult(from: url)
                    let readback = field == .itunesAlbumID ? basic.itunesAlbumID : basic.itunesCatalogID
                    #expect(readback == String(value))
                }
            }
        }
    }

    @Test(arguments: ["TVEPISODE", "TVSEASON"])
    func rawAndStructuredPropertiesEnforceSignedAtomWidth(_ key: String) throws {
        let atom = key == "TVEPISODE" ? "tves" : "tvsn"
        try ContractFixture.withCopy("m4a") { url in
            let limit = String(Int32.max)
            try TagLibMetadataExtractor.writeRawPropertyMapValues([key: [limit]], to: url)
            let native = try dataHeaders(for: atom, in: ContractMP4Oracle.read(url))
            #expect(native.first?.type == 21)
            #expect(native.first?.payload == Data([0x7F, 0xFF, 0xFF, 0xFF]))
            let original = try ContractFixture.bytes(url)
            let overflow = String(Int(Int32.max) + 1)
            try MetadataFileTransaction.$willStageForTesting.withValue({ _ in
                Issue.record("An invalid MP4 integer must reject before staging")
            }) {
                let writes: [() throws -> Void] = [
                    { try TagLibMetadataExtractor.writeRawPropertyMap([key: overflow], to: url) },
                    { try TagLibMetadataExtractor.writeRawPropertyMapValues([key: [overflow]], to: url) },
                    { _ = try TagLibMetadataManager.writeRawMetadataPropertyMapWithVerification(
                        [key: overflow], to: url, mode: .merge, verifyAfterWrite: false
                    ) },
                    { _ = try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                        [key: [overflow]], to: url, verifyAfterWrite: false
                    ) },
                    { _ = try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                        .init(properties: [.init(key: key, values: [overflow])]), to: url,
                        includeProperties: true, verifyAfterWrite: false
                    ) },
                ]
                for write in writes {
                    #expect(throws: (any Error).self) { try write() }
                    let after = try ContractFixture.bytes(url)
                    #expect(after == original)
                }
            }
        }
    }
}
