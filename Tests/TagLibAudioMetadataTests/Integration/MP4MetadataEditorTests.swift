import Foundation
#if canImport(AVFoundation)
import AVFoundation
#endif
import CTagLibBridge
import TagLibAudioMetadata
import Testing

struct MP4MetadataEditorTests {
    @Test func editsProviderWrittenAtomsAndSeparateTextInOneTransaction() throws {
        try ContractFixture.withCopy("m4a") { url in
            try TagLibMetadataManager.applyMetadataPatch(
                MetadataPatch(fields: [
                    .itunesAlbumID: .integer(6_829_122_413),
                    .itunesArtistID: .integer(479_756_766),
                    .itunesCatalogID: .integer(6_829_122_414),
                ], explicitAdvisory: .notExplicit),
                to: url
            )
            let legacy = "----:com.apple.iTunes:ITUNESALBUMID"
            try TagLibMetadataManager.applyRawMetadataPatch(
                RawMetadataPatch(valuesToSet: ["ITUNESALBUMID": ["42"], "EDITOR_NOTE": ["One", "Two"]]),
                to: url
            )
            let original = try ContractMP4Oracle.read(url)
            var evidence = ContractCase(
                scenario: "S-MP4-EDITOR-01",
                runtimeTest: "editsProviderWrittenAtomsAndSeparateTextInOneTransaction",
                adapter: "facade.applyMP4EditorPatch"
            )
            evidence.check("seed.album", try original.integer("plID") == 6_829_122_413)
            evidence.check("seed.catalog", try original.integer("cnID") == 6_829_122_414)
            evidence.check("seed.advisory", try original.integer("rtng") == 0)
            evidence.check("seed.albumAlias", try original.text(legacy) == "42")
            var snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            let rows = Dictionary(uniqueKeysWithValues: snapshot.editableMP4Fields.map { ($0.field, $0) })
            #expect(rows[.itunesAlbumID]?.atomKey == "plID")
            evidence.check("projection.album", rows[.itunesAlbumID]?.atom?.value == "6829122413")
            #expect(rows[.itunesArtistID]?.atom?.value == "479756766")
            #expect(rows[.itunesCatalogID]?.atom?.value == "6829122414")
            #expect(rows[.explicitContent]?.atom?.value == "0")
            #expect(snapshot.raw.properties.first { $0.key == "ITUNESALBUMID" }?.values == ["42"])
            #expect(!snapshot.raw.properties.contains { $0.key == "ITUNESCATALOGID" })

            let result = try PublicSurfaceAdapters.invoke(.facadeApplyMP4EditorPatch, url: url, input:
                .mp4EditorPatch([
                    .itunesAlbumID: .integer(6_829_122_415),
                    .itunesArtistID: .integer(Int(Int32.max)),
                    .itunesCatalogID: .remove,
                ], RawMetadataPatch(valuesToSet: ["EDITOR_NOTE": ["New", "New"]]),
                    expectedVersion: try #require(snapshot.fileVersion)))
            if case .write = result { evidence.check("write.returned", true) }
            else { evidence.check("write.returned", false) }
            let edited = try ContractMP4Oracle.read(url)
            evidence.check("native.album", try edited.integer("plID") == 6_829_122_415)
            #expect(edited.values["plID"]?.first?.count == 8)
            #expect(try edited.integer("atID") == Int(Int32.max))
            #expect(edited.values["atID"]?.first?.count == 4)
            evidence.check("native.catalog.absent", edited.items["cnID"] == nil)
            evidence.check("legacy.albumAlias.preserved", edited.items[legacy] == original.items[legacy])
            evidence.check("native.advisory.preserved", edited.items["rtng"] == original.items["rtng"])
            evidence.check("audio.unchanged", edited.audio == original.audio)
            #expect(edited.payloads("----:com.apple.iTunes:EDITOR_NOTE") == [Data("New".utf8), Data("New".utf8)])

            snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            evidence.check("raw.note", snapshot.raw.properties.first { $0.key == "EDITOR_NOTE" }?.values == ["New", "New"])
            try evidence.finish()
            let catalog = try #require(snapshot.editableMP4Fields.first { $0.field == .itunesCatalogID })
            #expect(catalog.atomKey == "cnID")
            #expect(catalog.atom == nil)

            // Exercise rtng codes 1 and 2, Store ID boundary 0 and Int.max, and atID removal.
            try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                [
                    .itunesAlbumID: .integer(0),
                    .itunesArtistID: .remove,
                    .itunesCatalogID: .integer(Int.max),
                    .explicitContent: .integer(1),
                ],
                to: url,
                expectedVersion: try #require(snapshot.fileVersion)
            )
            let boundaries = try ContractMP4Oracle.read(url)
            #expect(try boundaries.integer("plID") == 0)
            #expect(boundaries.items["atID"] == nil)
            #expect(try boundaries.integer("cnID") == Int.max)
            #expect(boundaries.values["cnID"]?.first?.count == 8)
            #expect(try boundaries.integer("rtng") == 1)
            #expect(boundaries.values["rtng"]?.first?.count == 1)

            snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                [.explicitContent: .integer(2)],
                to: url,
                expectedVersion: try #require(snapshot.fileVersion)
            )
            let cleanAdvisory = try ContractMP4Oracle.read(url)
            #expect(try cleanAdvisory.integer("rtng") == 2)
            #expect(cleanAdvisory.values["rtng"]?.first?.count == 1)

            snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                [.itunesAlbumID: .remove, .itunesCatalogID: .integer(6_829_122_414), .explicitContent: .remove],
                raw: RawMetadataPatch(removingKeys: ["EDITOR_NOTE"]),
                to: url,
                expectedVersion: try #require(snapshot.fileVersion)
            )
            let cleared = try ContractMP4Oracle.read(url)
            #expect(cleared.items["plID"] == nil)
            #expect(cleared.items["rtng"] == nil)
            #expect(try cleared.integer("cnID") == 6_829_122_414)
            #expect(cleared.values["cnID"]?.first?.count == 8)
            #expect(try cleared.text(legacy) == "42")
            #expect(cleared.items["----:com.apple.iTunes:EDITOR_NOTE"] == nil)
            #expect(cleared.items["----:com.apple.iTunes:ITUNESCATALOGID"] == nil)
        }
    }

    @Test func discoversAndEditsAllWritableNonPropertyMapMP4Fields() throws {
        let expectedFields: [(field: MetadataFieldKey, atomKey: String)] = [
            (.itunesAlbumID, "plID"),
            (.itunesArtistID, "atID"),
            (.itunesCatalogID, "cnID"),
            (.itunesGenreID, "geID"),
            (.itunesMediaType, "stik"),
            (.itunesPurchaseDate, "purd"),
            (.itunesAccount, "apID"),
            (.itunesComposerID, "cmID"),
            (.itunesCountryID, "sfID"),
            (.itunesHDVideo, "hdvd"),
            (.storeDescription, "sdes"),
            (.explicitContent, "rtng"),
            (.director, "©dir"),
            (.publisher, "©pub"),
            (.conductor, "©con"),
        ]
        try ContractFixture.withCopy("m4a") { url in
            let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x01, 0x02, 0x03, 0x04])
            let customFreeform = "----:com.example.custom:TRACKER"
            try TagLibMetadataManager.applyMetadataPatch(
                MetadataPatch(
                    fields: [
                        .itunesAlbumID: .integer(6_829_122_413),
                        .itunesArtistID: .integer(479_756_766),
                        .itunesCatalogID: .integer(6_829_122_414),
                        .itunesGenreID: .integer(14),
                        .itunesMediaType: .integer(1),
                        .itunesPurchaseDate: .text("2025-01-02 03:04:05"),
                        .itunesAccount: .text("buyer@example.com"),
                        .itunesComposerID: .integer(98_765),
                        .itunesCountryID: .integer(143_441),
                        .itunesHDVideo: .boolean(false),
                        .storeDescription: .text("Initial store note"),
                        .director: .values(["Director One", "Director Two"]),
                        .publisher: .text("Initial Label"),
                        .conductor: .values(["Conductor One", "Conductor Two"]),
                    ],
                    explicitAdvisory: .notExplicit,
                    artwork: .replace([StructuredArtwork(mimeType: "image/png", data: png)])
                ),
                to: url
            )
            // Seed read-only `rate` and a non-iTunes freeform that must survive editor saves untouched.
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                StructuredMetadata(mp4Atoms: [
                    StructuredMP4Atom(key: "rate", type: "stringList", values: ["80"]),
                    StructuredMP4Atom(key: customFreeform, type: "stringList", values: ["keep-me"]),
                ]),
                to: url
            )
            let seededOracle = try ContractMP4Oracle.read(url)
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)

            // Every writable non-PropertyMap native MP4 field is surfaced; read-only `rate` is excluded.
            let rows = snapshot.editableMP4Fields
            #expect(rows.map(\.field) == expectedFields.map(\.field))
            #expect(rows.map(\.atomKey) == expectedFields.map(\.atomKey))
            #expect(!rows.contains { $0.field == .rate })

            let byField = Dictionary(uniqueKeysWithValues: rows.map { ($0.field, $0) })
            #expect(byField[.itunesGenreID]?.atom?.value == "14")
            #expect(byField[.itunesMediaType]?.atom?.value == "1")
            #expect(byField[.itunesPurchaseDate]?.atom?.values == ["2025-01-02 03:04:05"])
            #expect(byField[.itunesAccount]?.atom?.values == ["buyer@example.com"])
            #expect(byField[.itunesComposerID]?.atom?.value == "98765")
            #expect(byField[.itunesCountryID]?.atom?.value == "143441")
            #expect(byField[.itunesHDVideo]?.atom?.value == "0")
            #expect(byField[.storeDescription]?.atom?.values == ["Initial store note"])
            #expect(byField[.director]?.atom?.values == ["Director One", "Director Two"])
            #expect(byField[.publisher]?.atom?.values == ["Initial Label"])
            #expect(byField[.conductor]?.atom?.values == ["Conductor One", "Conductor Two"])

            // None of these 15 fields are projected into raw.properties.
            let rawKeys = Set(snapshot.raw.properties.map { $0.key.uppercased() })
            for key in [
                "ITUNESALBUMID", "ITUNESARTISTID", "ITUNESCATALOGID", "ITUNESGENREID",
                "ITUNESMEDIATYPE", "ITUNESPURCHASEDATE", "ITUNESACCOUNT", "ITUNESCOMPOSERID",
                "ITUNESCOUNTRYID", "ITUNESHDVIDEO", "STOREDESCRIPTION", "ITUNESADVISORY",
                "DIRECTOR", "LABEL", "PUBLISHER", "CONDUCTOR",
            ] {
                #expect(!rawKeys.contains(key), "Expected \(key) to be absent from raw.properties")
            }

            // Edit every newly supported field + raw delta in a single transaction.
            try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                [
                    .itunesGenreID: .integer(Int(Int32.max)),
                    .itunesMediaType: .integer(255),
                    .itunesPurchaseDate: .text("  2026-06-07 08:09:10  "),
                    .itunesAccount: .text("edited@example.com"),
                    .itunesComposerID: .integer(0),
                    .itunesCountryID: .integer(143_462),
                    .itunesHDVideo: .boolean(true),
                    .storeDescription: .text("Updated store description"),
                    .director: .values(["Alice; One", "Bob Two"]),
                    .publisher: .text("Updated Label"),
                    .conductor: .text("Solo Conductor"),
                ],
                raw: RawMetadataPatch(valuesToSet: ["TITLE": ["Editor Title"]]),
                to: url,
                expectedVersion: try #require(snapshot.fileVersion)
            )
            let editedOracle = try ContractMP4Oracle.read(url)
            #expect(try editedOracle.integer("geID") == Int(Int32.max))
            #expect(editedOracle.values["geID"]?.first?.count == 4)
            #expect(try editedOracle.integer("stik") == 255)
            #expect(editedOracle.values["stik"]?.first?.count == 1)
            #expect(try editedOracle.text("purd") == "2026-06-07 08:09:10")
            #expect(try editedOracle.text("apID") == "edited@example.com")
            #expect(try editedOracle.integer("cmID") == 0)
            #expect(editedOracle.values["cmID"]?.first?.count == 4)
            #expect(try editedOracle.integer("sfID") == 143_462)
            #expect(try editedOracle.integer("hdvd") == 1)
            #expect(try editedOracle.text("sdes") == "Updated store description")
            #expect(editedOracle.payloads("©dir") == [Data("Alice; One".utf8), Data("Bob Two".utf8)])
            #expect(try editedOracle.text("©pub") == "Updated Label")
            #expect(editedOracle.payloads("©con") == [Data("Solo Conductor".utf8)])
            #expect(try editedOracle.text("©nam") == "Editor Title")

            // Untouched native atoms, artwork, non-iTunes freeform, rate, and audio remain intact.
            #expect(editedOracle.items["plID"] == seededOracle.items["plID"])
            #expect(editedOracle.items["atID"] == seededOracle.items["atID"])
            #expect(editedOracle.items["cnID"] == seededOracle.items["cnID"])
            #expect(editedOracle.items["rtng"] == seededOracle.items["rtng"])
            #expect(editedOracle.items["covr"] == seededOracle.items["covr"])
            #expect(editedOracle.items["rate"] == seededOracle.items["rate"])
            #expect(editedOracle.items[customFreeform] == seededOracle.items[customFreeform])
            #expect(editedOracle.audio == seededOracle.audio)

            // Zero duplicate iTunes freeforms were synthesized for any edited native atom.
            let freeformKeys = editedOracle.items.keys.filter { $0.lowercased().hasPrefix("----:com.apple.itunes:") }
            #expect(freeformKeys.isEmpty)

            // Remove all 15 editable fields in one native-only transaction.
            let afterEditSnapshot = try TagLibMetadataManager.readSnapshot(from: url)
            let removeAll = Dictionary(uniqueKeysWithValues: expectedFields.map { ($0.field, MetadataPatchValue.remove) })
            try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                removeAll,
                to: url,
                expectedVersion: try #require(afterEditSnapshot.fileVersion)
            )
            let clearedOracle = try ContractMP4Oracle.read(url)
            for (_, atomKey) in expectedFields {
                #expect(clearedOracle.items[atomKey] == nil, "Expected \(atomKey) to be removed")
            }
            #expect(clearedOracle.items["covr"] == seededOracle.items["covr"])
            #expect(clearedOracle.items["rate"] == seededOracle.items["rate"])
            #expect(clearedOracle.items[customFreeform] == seededOracle.items[customFreeform])
            #expect(try clearedOracle.text("©nam") == "Editor Title")
            #expect(clearedOracle.audio == seededOracle.audio)
        }
    }

    @Test(arguments: [false, true])
    func semanticGroupingRemovalVerifiesCanonicalAtom(withSiblings: Bool) throws {
        let canonical = "----:com.apple.iTunes:GROUPING"
        let mixedCase = "----:com.apple.iTunes:Grouping"
        try ContractFixture.withCopy("m4a") { url in
            var items: [ContractMP4Item] = [.init(key: canonical, value: .text("Canonical grouping"))]
            if withSiblings {
                items += [
                    .init(key: mixedCase, value: .text("Mixed-case grouping")),
                    .init(key: "©grp", value: .text("Native content group")),
                ]
            }
            try ContractMP4Seed.seed(items, to: url)
            let before = try ContractMP4Oracle.read(url)
            #expect(try before.text(canonical) == "Canonical grouping")
            if withSiblings {
                #expect(try before.text(mixedCase) == "Mixed-case grouping")
                #expect(try before.text("©grp") == "Native content group")
            }
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            let version = try #require(snapshot.fileVersion)
            try TagLibMetadataManager.applyMetadataPatch(
                .init(fields: [.grouping: .remove]), to: url, expectedVersion: version
            )
            let after = try ContractMP4Oracle.read(url, allowingAbsentMetadata: true)
            #expect(after.items[canonical] == nil)
            #expect(after.items[mixedCase] == before.items[mixedCase])
            #expect(after.items["©grp"] == before.items["©grp"])
            #expect(after.audio == before.audio)
            let display = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(display.basic.grouping == (withSiblings ? "Mixed-case grouping" : ""))
        }
    }

    @Test(arguments: [
        SemanticAtom(field: .barcode, display: \.barcode, key: "----:com.apple.iTunes:BARCODE",
                     alias: "UPC", sibling: "Barcode"),
        SemanticAtom(field: .releaseType, display: \.releaseType, key: "----:com.apple.iTunes:MusicBrainz Album Type",
                     alias: "RELEASETYPE", sibling: "musicbrainz album type"),
        SemanticAtom(field: .publisher, display: \.publisher, key: "©pub",
                     alias: "LABEL", sibling: "Publisher"),
    ])
    func semanticTextEditsPreserveCaseDistinctFreeforms(_ entry: SemanticAtom) throws {
        let alias = "----:com.apple.iTunes:" + entry.alias
        let sibling = "----:com.apple.iTunes:" + entry.sibling
        try ContractFixture.withCopy("m4a") { url in
            try ContractMP4Seed.seed([
                .init(key: entry.key, value: .text("Canonical")),
                .init(key: alias, value: .text("Registered alias")),
                .init(key: sibling, value: .text("Case-distinct fallback")),
            ], to: url)
            let originalBytes = try Data(contentsOf: url)
            let before = try ContractMP4Oracle.read(url)
            #expect(try before.text(entry.key) == "Canonical")
            #expect(try before.text(alias) == "Registered alias")
            #expect(try before.text(sibling) == "Case-distinct fallback")
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(snapshot.basic[keyPath: entry.display] == "Canonical")
            let originalVersion = try #require(snapshot.fileVersion)

            try TagLibMetadataManager.applyMetadataPatch(
                .init(fields: [entry.field: .text("Updated")]), to: url,
                expectedVersion: originalVersion
            )
            let updated = try ContractMP4Oracle.read(url)
            #expect(try updated.text(entry.key) == "Updated")
            #expect(updated.items[alias] == nil)
            #expect(updated.items[sibling] == before.items[sibling])
            #expect(updated.audio == before.audio)
            let updatedSnapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(updatedSnapshot.basic[keyPath: entry.display] == "Updated")

            try originalBytes.write(to: url)
            let version = try TagLibMetadataManager.fileVersion(at: url)
            try TagLibMetadataManager.applyMetadataPatch(
                .init(fields: [entry.field: .remove]), to: url, expectedVersion: version
            )
            let after = try ContractMP4Oracle.read(url)
            #expect(after.items[entry.key] == nil)
            #expect(after.items[alias] == nil)
            #expect(after.items[sibling] == before.items[sibling])
            #expect(after.audio == before.audio)
            let display = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(display.basic[keyPath: entry.display] == "Case-distinct fallback")
        }
    }

    struct SemanticAtom: Sendable {
        let field: MetadataFieldKey
        let display: KeyPath<BasicMetadata, String> & Sendable
        let key: String
        let alias: String
        let sibling: String
    }

    @Test func rawGroupingAndDatePreserveSingleOwnerWithoutDuplication() throws {
        let cases: [(rawKey: String, nativeAtom: String, freeformKey: String, initialNative: String, initialFreeform: String, updated: String)] = [
            ("GROUPING", "©grp", "----:com.apple.iTunes:GROUPING", "Native Group", "Freeform Group", "Edited Group"),
            ("DATE", "©day", "----:com.apple.iTunes:DATE", "2020", "2021-02-03", "2025-04-05"),
        ]
        for entry in cases {
            // 1. Only native atom present: raw edit updates native atom only; raw remove removes native atom only.
            for useEditor in [false, true] {
                try ContractFixture.withCopy("m4a") { url in
                    try ContractMP4Seed.seed([.init(key: entry.nativeAtom, value: .text(entry.initialNative))], to: url)
                    let before = try ContractMP4Oracle.read(url)
                    let version = try TagLibMetadataManager.fileVersion(at: url)
                    let setPatch = RawMetadataPatch(valuesToSet: [entry.rawKey: [entry.updated]])
                    if useEditor {
                        try TagLibMetadataManager.applyMP4MetadataEditorPatch([:], raw: setPatch, to: url, expectedVersion: version)
                    } else {
                        try TagLibMetadataManager.applyRawMetadataPatch(setPatch, to: url, expectedVersion: version)
                    }
                    let edited = try ContractMP4Oracle.read(url)
                    #expect(try edited.text(entry.nativeAtom) == entry.updated)
                    #expect(edited.items[entry.freeformKey] == nil)
                    #expect(edited.audio == before.audio)

                    let removeVersion = try TagLibMetadataManager.fileVersion(at: url)
                    let removePatch = RawMetadataPatch(removingKeys: [entry.rawKey])
                    if useEditor {
                        try TagLibMetadataManager.applyMP4MetadataEditorPatch([:], raw: removePatch, to: url, expectedVersion: removeVersion)
                    } else {
                        try TagLibMetadataManager.applyRawMetadataPatch(removePatch, to: url, expectedVersion: removeVersion)
                    }
                    let removed = try ContractMP4Oracle.read(url, allowingAbsentMetadata: true)
                    #expect(removed.items[entry.nativeAtom] == nil)
                    #expect(removed.items[entry.freeformKey] == nil)
                    #expect(removed.audio == before.audio)
                }
            }

            // 2. Neither present: raw set creates only native atom, never a second freeform copy.
            try ContractFixture.withCopy("m4a") { url in
                try ContractMP4Seed.seed([.init(key: "©nam", value: .text("Baseline"))], to: url)
                let version = try TagLibMetadataManager.fileVersion(at: url)
                try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                    [:],
                    raw: RawMetadataPatch(valuesToSet: [entry.rawKey: [entry.updated]]),
                    to: url,
                    expectedVersion: version
                )
                let created = try ContractMP4Oracle.read(url)
                #expect(try created.text(entry.nativeAtom) == entry.updated)
                #expect(created.items[entry.freeformKey] == nil)
            }

            // 3. Only freeform present: unrelated raw edit, targeted raw edit, and raw remove never synthesize native atom.
            for useEditor in [false, true] {
                try ContractFixture.withCopy("m4a") { url in
                    try ContractMP4Seed.seed([
                        .init(key: "©nam", value: .text("Baseline")),
                        .init(key: entry.freeformKey, value: .text(entry.initialFreeform)),
                    ], to: url)
                    let before = try ContractMP4Oracle.read(url)

                    // Unrelated raw edit must not synthesize native atom from projected freeform.
                    let unrelatedVersion = try TagLibMetadataManager.fileVersion(at: url)
                    let unrelatedPatch = RawMetadataPatch(valuesToSet: ["TITLE": ["Other Title"]])
                    if useEditor {
                        try TagLibMetadataManager.applyMP4MetadataEditorPatch([:], raw: unrelatedPatch, to: url, expectedVersion: unrelatedVersion)
                    } else {
                        try TagLibMetadataManager.applyRawMetadataPatch(unrelatedPatch, to: url, expectedVersion: unrelatedVersion)
                    }
                    let afterUnrelated = try ContractMP4Oracle.read(url)
                    #expect(afterUnrelated.items[entry.nativeAtom] == nil)
                    #expect(try afterUnrelated.text(entry.freeformKey) == entry.initialFreeform)
                    #expect(afterUnrelated.audio == before.audio)

                    // Targeted edit updates only the existing freeform without creating the native atom.
                    let editVersion = try TagLibMetadataManager.fileVersion(at: url)
                    let setPatch = RawMetadataPatch(valuesToSet: [entry.rawKey: [entry.updated]])
                    if useEditor {
                        try TagLibMetadataManager.applyMP4MetadataEditorPatch([:], raw: setPatch, to: url, expectedVersion: editVersion)
                    } else {
                        try TagLibMetadataManager.applyRawMetadataPatch(setPatch, to: url, expectedVersion: editVersion)
                    }
                    let edited = try ContractMP4Oracle.read(url)
                    #expect(edited.items[entry.nativeAtom] == nil)
                    #expect(try edited.text(entry.freeformKey) == entry.updated)
                    #expect(edited.audio == before.audio)

                    // Targeted removal removes only the existing freeform.
                    let removeVersion = try TagLibMetadataManager.fileVersion(at: url)
                    let removePatch = RawMetadataPatch(removingKeys: [entry.rawKey])
                    if useEditor {
                        try TagLibMetadataManager.applyMP4MetadataEditorPatch([:], raw: removePatch, to: url, expectedVersion: removeVersion)
                    } else {
                        try TagLibMetadataManager.applyRawMetadataPatch(removePatch, to: url, expectedVersion: removeVersion)
                    }
                    let removed = try ContractMP4Oracle.read(url)
                    #expect(removed.items[entry.nativeAtom] == nil)
                    #expect(removed.items[entry.freeformKey] == nil)
                    #expect(removed.audio == before.audio)
                }
            }

            // 4. Both native atom and shadowed freeform present:
            //    raw edit updates native atom and preserves shadowed freeform;
            //    raw remove fails closed without deleting the shadowed freeform.
            for useEditor in [false, true] {
                try ContractFixture.withCopy("m4a") { url in
                    try ContractMP4Seed.seed([
                        .init(key: entry.nativeAtom, value: .text(entry.initialNative)),
                        .init(key: entry.freeformKey, value: .text(entry.initialFreeform)),
                    ], to: url)
                    let before = try ContractMP4Oracle.read(url)
                    let editVersion = try TagLibMetadataManager.fileVersion(at: url)
                    let setPatch = RawMetadataPatch(valuesToSet: [entry.rawKey: [entry.updated]])
                    if useEditor {
                        try TagLibMetadataManager.applyMP4MetadataEditorPatch([:], raw: setPatch, to: url, expectedVersion: editVersion)
                    } else {
                        try TagLibMetadataManager.applyRawMetadataPatch(setPatch, to: url, expectedVersion: editVersion)
                    }
                    let edited = try ContractMP4Oracle.read(url)
                    #expect(try edited.text(entry.nativeAtom) == entry.updated)
                    #expect(try edited.text(entry.freeformKey) == entry.initialFreeform)
                    #expect(edited.audio == before.audio)

                    let bytesBeforeRemove = try ContractFixture.bytes(url)
                    let removeVersion = try TagLibMetadataManager.fileVersion(at: url)
                    let removePatch = RawMetadataPatch(removingKeys: [entry.rawKey])
                    do {
                        if useEditor {
                            try TagLibMetadataManager.applyMP4MetadataEditorPatch([:], raw: removePatch, to: url, expectedVersion: removeVersion)
                        } else {
                            try TagLibMetadataManager.applyRawMetadataPatch(removePatch, to: url, expectedVersion: removeVersion)
                        }
                        Issue.record("Removing \(entry.rawKey) when a shadowed freeform exists must fail closed.")
                    } catch TagLibManagerError.verificationFailed(let mismatches) {
                        #expect(mismatches.contains { $0.contains(entry.rawKey) })
                    }
                    #expect(try ContractFixture.bytes(url) == bytesBeforeRemove)
                }
            }
        }
    }

    @Test func rawEditsAndDeletesPreserveShadowedFreeformsAcrossNativeMP4Atoms() throws {
        struct AtomCase {
            let rawKey: String
            let nativeAtom: String
            let seedNative: ContractMP4Item.Value
            let updated: String
            let verifyNative: (ContractMP4Oracle) throws -> Bool
            let allowFreeformOnly: Bool
        }
        let cases: [AtomCase] = [
            .init(rawKey: "TITLE", nativeAtom: "©nam", seedNative: .text("Native Title"), updated: "Edited Title",
                  verifyNative: { try $0.text("©nam") == "Edited Title" }, allowFreeformOnly: true),
            .init(rawKey: "OWNER", nativeAtom: "ownr", seedNative: .text("Native Owner"), updated: "Edited Owner",
                  verifyNative: { try $0.text("ownr") == "Edited Owner" }, allowFreeformOnly: true),
            .init(rawKey: "ALBUM", nativeAtom: "©alb", seedNative: .text("Native Album"), updated: "Edited Album",
                  verifyNative: { try $0.text("©alb") == "Edited Album" }, allowFreeformOnly: true),
            .init(rawKey: "ARTIST", nativeAtom: "©ART", seedNative: .text("Native Artist"), updated: "Edited Artist",
                  verifyNative: { try $0.text("©ART") == "Edited Artist" }, allowFreeformOnly: true),
            .init(rawKey: "ALBUMARTIST", nativeAtom: "aART", seedNative: .text("Native AA"), updated: "Edited AA",
                  verifyNative: { try $0.text("aART") == "Edited AA" }, allowFreeformOnly: true),
            .init(rawKey: "COMMENT", nativeAtom: "©cmt", seedNative: .text("Native Comment"), updated: "Edited Comment",
                  verifyNative: { try $0.text("©cmt") == "Edited Comment" }, allowFreeformOnly: true),
            .init(rawKey: "GENRE", nativeAtom: "©gen", seedNative: .text("Jazz"), updated: "Rock",
                  verifyNative: { try $0.text("©gen") == "Rock" }, allowFreeformOnly: true),
            .init(rawKey: "COMPOSER", nativeAtom: "©wrt", seedNative: .text("Bach"), updated: "Mozart",
                  verifyNative: { try $0.text("©wrt") == "Mozart" }, allowFreeformOnly: true),
            .init(rawKey: "ENCODEDBY", nativeAtom: "©enc", seedNative: .text("Enc1"), updated: "Enc2",
                  verifyNative: { try $0.text("©enc") == "Enc2" }, allowFreeformOnly: true),
            .init(rawKey: "ENCODING", nativeAtom: "©too", seedNative: .text("Tool1"), updated: "Tool2",
                  verifyNative: { try $0.text("©too") == "Tool2" }, allowFreeformOnly: true),
            .init(rawKey: "WORK", nativeAtom: "©wrk", seedNative: .text("Work1"), updated: "Work2",
                  verifyNative: { try $0.text("©wrk") == "Work2" }, allowFreeformOnly: true),
            .init(rawKey: "MOVEMENTNAME", nativeAtom: "©mvn", seedNative: .text("Allegro"), updated: "Adagio",
                  verifyNative: { try $0.text("©mvn") == "Adagio" }, allowFreeformOnly: true),
            .init(rawKey: "COPYRIGHT", nativeAtom: "cprt", seedNative: .text("2020"), updated: "2025",
                  verifyNative: { try $0.text("cprt") == "2025" }, allowFreeformOnly: true),
            .init(rawKey: "TITLESORT", nativeAtom: "sonm", seedNative: .text("Sort1"), updated: "Sort2",
                  verifyNative: { try $0.text("sonm") == "Sort2" }, allowFreeformOnly: true),
            .init(rawKey: "SHOWSORT", nativeAtom: "sosn", seedNative: .text("ShowSort1"), updated: "ShowSort2",
                  verifyNative: { try $0.text("sosn") == "ShowSort2" }, allowFreeformOnly: true),
            .init(rawKey: "TVSHOW", nativeAtom: "tvsh", seedNative: .text("Show1"), updated: "Show2",
                  verifyNative: { try $0.text("tvsh") == "Show2" }, allowFreeformOnly: true),
            .init(rawKey: "GAPLESSPLAYBACK", nativeAtom: "pgap", seedNative: .integer(0, byteCount: 1), updated: "1",
                  verifyNative: { try $0.integer("pgap") == 1 }, allowFreeformOnly: false),
            .init(rawKey: "SHOWWORKMOVEMENT", nativeAtom: "shwm", seedNative: .integer(0, byteCount: 1), updated: "1",
                  verifyNative: { try $0.integer("shwm") == 1 }, allowFreeformOnly: false),
            .init(rawKey: "COMPILATION", nativeAtom: "cpil", seedNative: .integer(0, byteCount: 1), updated: "1",
                  verifyNative: { try $0.integer("cpil") == 1 }, allowFreeformOnly: false),
            .init(rawKey: "BPM", nativeAtom: "tmpo", seedNative: .integer(100, byteCount: 2), updated: "128",
                  verifyNative: { try $0.integer("tmpo") == 128 }, allowFreeformOnly: false),
            .init(rawKey: "TRACKNUMBER", nativeAtom: "trkn", seedNative: .intPair(first: 1, second: 10), updated: "2/10",
                  verifyNative: { try $0.intPair("trkn") == (2, 10) }, allowFreeformOnly: false),
        ]

        for entry in cases {
            let freeformKey = "----:com.apple.iTunes:\(entry.rawKey)"
            let shadowedValue = "Shadowed-\(entry.rawKey)"

            // Coexistence: raw edit updates ONLY the native atom and preserves the shadowed freeform;
            // raw delete FAILS CLOSED and leaves the file byte-for-byte unchanged.
            for useEditor in [true, false] {
                try ContractFixture.withCopy("m4a") { url in
                    try ContractMP4Seed.seed([
                        .init(key: entry.nativeAtom, value: entry.seedNative),
                        .init(key: freeformKey, value: .text(shadowedValue)),
                    ], to: url)
                    let before = try ContractMP4Oracle.read(url)
                    let version = try TagLibMetadataManager.fileVersion(at: url)
                    let editPatch = RawMetadataPatch(valuesToSet: [entry.rawKey: [entry.updated]])
                    if useEditor {
                        try TagLibMetadataManager.applyMP4MetadataEditorPatch([:], raw: editPatch, to: url, expectedVersion: version)
                    } else {
                        try TagLibMetadataManager.applyRawMetadataPatch(editPatch, to: url, expectedVersion: version)
                    }
                    let edited = try ContractMP4Oracle.read(url)
                    #expect(try entry.verifyNative(edited), "Expected native \(entry.nativeAtom) to update for \(entry.rawKey)")
                    #expect(try edited.text(freeformKey) == shadowedValue, "Shadowed \(freeformKey) must remain unchanged on edit")
                    #expect(edited.audio == before.audio)

                    let bytesBeforeDelete = try ContractFixture.bytes(url)
                    let deleteVersion = try TagLibMetadataManager.fileVersion(at: url)
                    let deletePatch = RawMetadataPatch(removingKeys: [entry.rawKey])
                    do {
                        if useEditor {
                            try TagLibMetadataManager.applyMP4MetadataEditorPatch([:], raw: deletePatch, to: url, expectedVersion: deleteVersion)
                        } else {
                            try TagLibMetadataManager.applyRawMetadataPatch(deletePatch, to: url, expectedVersion: deleteVersion)
                        }
                        Issue.record("Deleting \(entry.rawKey) while shadowed \(freeformKey) coexists must fail closed.")
                    } catch TagLibManagerError.verificationFailed(let mismatches) {
                        #expect(mismatches.contains { $0.contains(entry.rawKey) })
                    }
                    #expect(try ContractFixture.bytes(url) == bytesBeforeDelete)
                }
            }

            // Freeform-only (native atom absent): unrelated edit, targeted edit, and delete never synthesize native atom.
            if entry.allowFreeformOnly {
                try ContractFixture.withCopy("m4a") { url in
                    try ContractMP4Seed.seed([
                        .init(key: "----:com.apple.iTunes:ANCHOR", value: .text("anchor")),
                        .init(key: freeformKey, value: .text(shadowedValue)),
                    ], to: url)
                    let before = try ContractMP4Oracle.read(url)

                    let v1 = try TagLibMetadataManager.fileVersion(at: url)
                    try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                        [:],
                        raw: RawMetadataPatch(valuesToSet: ["ANCHOR": ["changed"]]),
                        to: url,
                        expectedVersion: v1
                    )
                    let afterUnrelated = try ContractMP4Oracle.read(url)
                    #expect(afterUnrelated.items[entry.nativeAtom] == nil)
                    #expect(try afterUnrelated.text(freeformKey) == shadowedValue)

                    let v2 = try TagLibMetadataManager.fileVersion(at: url)
                    try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                        [:],
                        raw: RawMetadataPatch(valuesToSet: [entry.rawKey: [entry.updated]]),
                        to: url,
                        expectedVersion: v2
                    )
                    let afterEdit = try ContractMP4Oracle.read(url)
                    #expect(afterEdit.items[entry.nativeAtom] == nil)
                    #expect(try afterEdit.text(freeformKey) == entry.updated)

                    let v3 = try TagLibMetadataManager.fileVersion(at: url)
                    try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                        [:],
                        raw: RawMetadataPatch(removingKeys: [entry.rawKey]),
                        to: url,
                        expectedVersion: v3
                    )
                    let afterRemove = try ContractMP4Oracle.read(url)
                    #expect(afterRemove.items[entry.nativeAtom] == nil)
                    #expect(afterRemove.items[freeformKey] == nil)
                    #expect(afterRemove.audio == before.audio)
                }
            }
        }
    }

    @Test func rawNonCanonicalMP4AliasesRejectWithoutCreatingDuplicateFreeforms() throws {
        let aliasCases: [(alias: String, canonical: String, nativeAtom: String, value: String)] = [
            ("ITUNESGAPLESS", "GAPLESSPLAYBACK", "pgap", "1"),
            ("SHOWMOVEMENT", "SHOWWORKMOVEMENT", "shwm", "1"),
            ("ITUNESOWNER", "OWNER", "ownr", "Alice"),
            ("TVSHOWSORT", "SHOWSORT", "sosn", "Show Sort"),
            ("MOVEMENT", "MOVEMENTNAME", "©mvn", "Allegro"),
            ("ENCODERSETTINGS", "ENCODING", "©too", "AAC 256"),
            ("ALBUM ARTIST", "ALBUMARTIST", "aART", "Various"),
            ("CONTENTGROUP", "GROUPING", "©grp", "Baroque"),
            ("YEAR", "DATE", "©day", "2026"),
            ("TRACK", "TRACKNUMBER", "trkn", "3"),
            ("TRACKTOTAL", "TRACKNUMBER", "trkn", "12"),
            ("TOTALTRACKS", "TRACKNUMBER", "trkn", "12"),
            ("DISC", "DISCNUMBER", "disk", "2"),
            ("DISCTOTAL", "DISCNUMBER", "disk", "3"),
            ("TOTALDISCS", "DISCNUMBER", "disk", "3"),
        ]

        try ContractFixture.withCopy("m4a") { url in
            try ContractMP4Seed.seed([
                .init(key: "pgap", value: .integer(0, byteCount: 1)),
                .init(key: "shwm", value: .integer(0, byteCount: 1)),
                .init(key: "ownr", value: .text("Original Owner")),
                .init(key: "sosn", value: .text("Original Sort")),
                .init(key: "©mvn", value: .text("Original Movement")),
                .init(key: "©too", value: .text("Original Tool")),
                .init(key: "aART", value: .text("Original AA")),
                .init(key: "©grp", value: .text("Original Group")),
                .init(key: "©day", value: .text("2020")),
                .init(key: "trkn", value: .intPair(first: 1, second: 10)),
                .init(key: "disk", value: .intPair(first: 1, second: 2)),
            ], to: url)
            let beforeBytes = try ContractFixture.bytes(url)
            let version = try TagLibMetadataManager.fileVersion(at: url)

            // Every non-canonical alias must reject on set and remove across all raw write entrypoints,
            // leaving the file byte-for-byte unchanged and creating zero duplicate freeforms.
            for entry in aliasCases {
                do {
                    try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                        [:],
                        raw: RawMetadataPatch(valuesToSet: [entry.alias: [entry.value]]),
                        to: url,
                        expectedVersion: version
                    )
                    Issue.record("Raw editor set of non-canonical MP4 alias \(entry.alias) must reject.")
                } catch TagLibManagerError.unsupportedWritePolicy(let message) {
                    #expect(message.contains(entry.canonical))
                }
                #expect(try ContractFixture.bytes(url) == beforeBytes)

                do {
                    try TagLibMetadataManager.applyRawMetadataPatch(
                        RawMetadataPatch(valuesToSet: [entry.alias: [entry.value]]),
                        to: url,
                        expectedVersion: version
                    )
                    Issue.record("Raw patch set of non-canonical MP4 alias \(entry.alias) must reject.")
                } catch TagLibManagerError.unsupportedWritePolicy(let message) {
                    #expect(message.contains(entry.canonical))
                }
                #expect(try ContractFixture.bytes(url) == beforeBytes)

                do {
                    try TagLibMetadataManager.applyRawMetadataPatch(
                        RawMetadataPatch(removingKeys: [entry.alias]),
                        to: url,
                        expectedVersion: version
                    )
                    Issue.record("Raw patch remove of absent non-canonical MP4 alias \(entry.alias) must reject.")
                } catch TagLibManagerError.unsupportedWritePolicy {}
                #expect(try ContractFixture.bytes(url) == beforeBytes)
            }

            // Whole-map replace must also reject creating non-canonical alias freeforms.
            do {
                try TagLibMetadataManager.writeRawMetadataPropertyMapWithVerification(
                    ["ITUNESGAPLESS": "1", "SHOWMOVEMENT": "1"],
                    to: url,
                    mode: .replace,
                    expectedVersion: version
                )
                Issue.record("Whole-map replace with ITUNESGAPLESS/SHOWMOVEMENT must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            do {
                try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                    ["ITUNESGAPLESS": ["1"], "SHOWMOVEMENT": ["1"]],
                    to: url,
                    mode: .replace,
                    expectedVersion: version
                )
                Issue.record("Whole-map multi-value replace with ITUNESGAPLESS/SHOWMOVEMENT must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            // Using the canonical PropertyMap keys updates pgap and shwm in place with zero freeforms.
            try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                [:],
                raw: RawMetadataPatch(valuesToSet: [
                    "GAPLESSPLAYBACK": ["1"],
                    "SHOWWORKMOVEMENT": ["1"],
                ]),
                to: url,
                expectedVersion: version
            )
            let updated = try ContractMP4Oracle.read(url)
            #expect(try updated.integer("pgap") == 1)
            #expect(try updated.integer("shwm") == 1)
            #expect(updated.items["----:com.apple.iTunes:ITUNESGAPLESS"] == nil)
            #expect(updated.items["----:com.apple.iTunes:SHOWMOVEMENT"] == nil)
            #expect(updated.items["----:com.apple.iTunes:GAPLESSPLAYBACK"] == nil)
            #expect(updated.items["----:com.apple.iTunes:SHOWWORKMOVEMENT"] == nil)
        }

        // Pre-existing legacy alias freeforms can still be explicitly removed without touching the native atom.
        try ContractFixture.withCopy("m4a") { url in
            let legacyKey = "----:com.apple.iTunes:ITUNESGAPLESS"
            try ContractMP4Seed.seed([
                .init(key: "pgap", value: .integer(0, byteCount: 1)),
                .init(key: legacyKey, value: .text("1")),
            ], to: url)
            let version = try TagLibMetadataManager.fileVersion(at: url)
            try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                [:],
                raw: RawMetadataPatch(removingKeys: ["ITUNESGAPLESS"]),
                to: url,
                expectedVersion: version
            )
            let afterCleanup = try ContractMP4Oracle.read(url)
            #expect(try afterCleanup.integer("pgap") == 0)
            #expect(afterCleanup.items[legacyKey] == nil)
        }
    }

    @Test func untouchedMP4FreeformsPreserveExactLocaleAndDataBytes() throws {
        func be32(_ value: UInt32) -> Data {
            Data([
                UInt8((value >> 24) & 0xFF),
                UInt8((value >> 16) & 0xFF),
                UInt8((value >> 8) & 0xFF),
                UInt8(value & 0xFF),
            ])
        }
        func makeAtom(_ fourCC: String, _ payload: Data) -> Data {
            let typeBytes = fourCC.data(using: .isoLatin1)!
            return be32(UInt32(payload.count + 8)) + typeBytes + payload
        }
        func makeDataAtom(type: UInt32, locale: UInt32, payload: Data) -> Data {
            makeAtom("data", be32(type) + be32(locale) + payload)
        }
        func makeFreeform(mean: String, name: String, dataAtoms: Data) -> Data {
            let body = makeAtom("mean", be32(0) + Data(mean.utf8))
                + makeAtom("name", be32(0) + Data(name.utf8))
                + dataAtoms
            return makeAtom("----", body)
        }
        func readDataHeaders(for key: String, from oracle: ContractMP4Oracle) throws -> [(type: UInt32, locale: UInt32, payload: Data)] {
            guard let rawAtoms = oracle.items[key], !rawAtoms.isEmpty else { return [] }
            var results: [(UInt32, UInt32, Data)] = []
            for rawAtom in rawAtoms {
                let outer = try ContractMP4Oracle.atoms(rawAtom, 0..<rawAtom.count)
                guard outer.count == 1 else { continue }
                let children = try ContractMP4Oracle.atoms(rawAtom, outer[0].payload)
                for child in children where child.type == "data" {
                    let bytes = Data(rawAtom[child.payload])
                    guard bytes.count >= 8 else { continue }
                    let typeFlags = (UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16) | (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
                    let locale = (UInt32(bytes[4]) << 24) | (UInt32(bytes[5]) << 16) | (UInt32(bytes[6]) << 8) | UInt32(bytes[7])
                    results.append((typeFlags, locale, Data(bytes.dropFirst(8))))
                }
            }
            return results
        }

        let canadianFrench: UInt32 = 0x4341_1A41
        let titleFreeformKey = "----:com.apple.iTunes:TITLE"
        let baseILST =
            makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Native Title".utf8)))
            + makeFreeform(
                mean: "com.apple.iTunes",
                name: "TITLE",
                dataAtoms: makeDataAtom(type: 1, locale: canadianFrench, payload: Data("Titre Canadien".utf8))
            )

        // 1. Editing TITLE via applyRawMetadataPatch must preserve the untouched freeform's locale 0x43411A41.
        try ContractFixture.withCopy("m4a") { url in
            try ContractMP4Seed.seedRawILST(baseILST, to: url)
            let before = try ContractMP4Oracle.read(url)
            let beforeHeaders = try readDataHeaders(for: titleFreeformKey, from: before)
            try #require(beforeHeaders.count == 1)
            #expect(beforeHeaders[0].locale == canadianFrench)

            try TagLibMetadataManager.applyRawMetadataPatch(
                RawMetadataPatch(valuesToSet: ["TITLE": ["Updated Native Title"]]),
                to: url
            )
            let after = try ContractMP4Oracle.read(url)
            #expect(try after.text("©nam") == "Updated Native Title")
            #expect(after.items[titleFreeformKey] == before.items[titleFreeformKey])
            let afterHeaders = try readDataHeaders(for: titleFreeformKey, from: after)
            try #require(afterHeaders.count == 1)
            #expect(afterHeaders[0].type == 1)
            #expect(afterHeaders[0].locale == canadianFrench)
            #expect(afterHeaders[0].payload == Data("Titre Canadien".utf8))
            #expect(after.audio == before.audio)
        }

        // 2. Editing TITLE via applyMP4MetadataEditorPatch must preserve the untouched freeform's locale 0x43411A41.
        try ContractFixture.withCopy("m4a") { url in
            try ContractMP4Seed.seedRawILST(baseILST, to: url)
            let before = try ContractMP4Oracle.read(url)
            let version = try TagLibMetadataManager.fileVersion(at: url)

            try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                [:],
                raw: RawMetadataPatch(valuesToSet: ["TITLE": ["Editor Native Title"]]),
                to: url,
                expectedVersion: version
            )
            let after = try ContractMP4Oracle.read(url)
            #expect(try after.text("©nam") == "Editor Native Title")
            #expect(after.items[titleFreeformKey] == before.items[titleFreeformKey])
            #expect(try readDataHeaders(for: titleFreeformKey, from: after).first?.locale == canadianFrench)
            #expect(after.audio == before.audio)
        }

        // 3. Editing only unrelated plID via applyMP4MetadataEditorPatch must preserve locale 0x43411A41.
        try ContractFixture.withCopy("m4a") { url in
            try ContractMP4Seed.seedRawILST(baseILST, to: url)
            let before = try ContractMP4Oracle.read(url)
            let version = try TagLibMetadataManager.fileVersion(at: url)

            try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                [.itunesAlbumID: .integer(6_829_122_413)],
                to: url,
                expectedVersion: version
            )
            let after = try ContractMP4Oracle.read(url)
            #expect(try after.integer("plID") == 6_829_122_413)
            #expect(after.items["©nam"] == before.items["©nam"])
            #expect(after.items[titleFreeformKey] == before.items[titleFreeformKey])
            #expect(try readDataHeaders(for: titleFreeformKey, from: after).first?.locale == canadianFrench)
            #expect(after.audio == before.audio)
        }

        // 4. Broader scope: non-zero locales and non-UTF8 data flags across freeforms and 4-char atoms
        //    survive typed patch, structured write, Basic update, and track-number write.
        let utf16Payload = Data([0x00, 0x4F, 0x00, 0x4B]) // UTF-16BE "OK"
        let multiLocaleKey = "----:com.apple.iTunes:MULTILOC"
        let utf16Key = "----:com.apple.iTunes:UTF16TAG"
        let binaryKey = "----:com.apple.iTunes:BINTAG"
        let nonITunesKey = "----:com.example.custom:NOTE"
        let richILST = baseILST
            + makeFreeform(
                mean: "com.apple.iTunes",
                name: "MULTILOC",
                dataAtoms: makeDataAtom(type: 1, locale: 0, payload: Data("EN".utf8))
                    + makeDataAtom(type: 1, locale: canadianFrench, payload: Data("FR".utf8))
            )
            + makeFreeform(
                mean: "com.apple.iTunes",
                name: "UTF16TAG",
                dataAtoms: makeDataAtom(type: 2, locale: canadianFrench, payload: utf16Payload)
            )
            + makeFreeform(
                mean: "com.apple.iTunes",
                name: "BINTAG",
                dataAtoms: makeDataAtom(type: 0, locale: canadianFrench, payload: Data([0xDE, 0xAD, 0xBE, 0xEF]))
            )
            + makeFreeform(
                mean: "com.example.custom",
                name: "NOTE",
                dataAtoms: makeDataAtom(type: 1, locale: canadianFrench, payload: Data("Custom FR".utf8))
            )
            + makeAtom("©cmt", makeDataAtom(type: 1, locale: canadianFrench, payload: Data("Commentaire".utf8)))

        let preservedKeys = [titleFreeformKey, multiLocaleKey, utf16Key, binaryKey, nonITunesKey, "©cmt"]
        try ContractFixture.withCopy("m4a") { url in
            try ContractMP4Seed.seedRawILST(richILST, to: url)
            let before = try ContractMP4Oracle.read(url)

            try TagLibMetadataManager.applyMetadataPatch(
                MetadataPatch(fields: [.album: .text("Typed Album")]),
                to: url
            )
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                StructuredMetadata(mp4Atoms: [.init(key: "cnID", type: "longLong", value: "6829122414")]),
                to: url
            )
            try TagLibMetadataManager.updateBasicMetadata(at: url) { $0.artist = "Basic Artist" }
            try TagLibMetadataManager.writeTrackNumberText("3/10", discNumberText: nil, to: url)

            let after = try ContractMP4Oracle.read(url)
            #expect(try after.text("©alb") == "Typed Album")
            #expect(try after.integer("cnID") == 6_829_122_414)
            #expect(try after.text("©ART") == "Basic Artist")
            #expect(try after.intPair("trkn") == (3, 10))
            for key in preservedKeys {
                #expect(after.items[key] == before.items[key], "Untouched MP4 atom \(key) changed on disk")
            }
            let multiHeaders = try readDataHeaders(for: multiLocaleKey, from: after)
            #expect(multiHeaders.map(\.locale) == [0, canadianFrench])
            let utf16Headers = try readDataHeaders(for: utf16Key, from: after)
            #expect(utf16Headers.first?.type == 2)
            #expect(utf16Headers.first?.locale == canadianFrench)
            let binHeaders = try readDataHeaders(for: binaryKey, from: after)
            #expect(binHeaders.first?.type == 0)
            #expect(binHeaders.first?.locale == canadianFrench)
            #expect(try readDataHeaders(for: nonITunesKey, from: after).first?.locale == canadianFrench)
            #expect(try readDataHeaders(for: "©cmt", from: after).first?.locale == canadianFrench)
            #expect(after.audio == before.audio)
        }

        // 5. If preservation is impossible (an unparseable freeform with no data atom that TagLib would drop),
        //    every write surface must reject the save and leave the original file byte-for-byte intact.
        try ContractFixture.withCopy("m4a") { url in
            let unpreservableILST =
                makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Native Title".utf8)))
                + makeFreeform(mean: "com.apple.iTunes", name: "NODATA", dataAtoms: Data())
            try ContractMP4Seed.seedRawILST(unpreservableILST, to: url)
            let beforeBytes = try ContractFixture.bytes(url)
            let version = try TagLibMetadataManager.fileVersion(at: url)

            do {
                try TagLibMetadataManager.applyRawMetadataPatch(
                    RawMetadataPatch(valuesToSet: ["TITLE": ["New Title"]]),
                    to: url,
                    expectedVersion: version
                )
                Issue.record("Raw save must reject when an unpreservable MP4 freeform would be dropped.")
            } catch TagLibManagerError.unsupportedWritePolicy(let reason) {
                #expect(reason.contains("unpreservable atom (2d2d2d2d)"))
            }
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            do {
                try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                    [.itunesAlbumID: .integer(123)],
                    to: url,
                    expectedVersion: version
                )
                Issue.record("Editor save must reject when an unpreservable MP4 freeform would be dropped.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            do {
                try TagLibMetadataManager.applyMetadataPatch(
                    MetadataPatch(fields: [.album: .text("New Album")]),
                    to: url,
                    expectedVersion: version
                )
                Issue.record("Typed patch must reject when an unpreservable MP4 freeform would be dropped.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)
        }
    }

    @Test func duplicateFreeformsAndUTF16AtomsSurviveMP4Saves() throws {
        func be32(_ value: UInt32) -> Data {
            Data([
                UInt8((value >> 24) & 0xFF),
                UInt8((value >> 16) & 0xFF),
                UInt8((value >> 8) & 0xFF),
                UInt8(value & 0xFF),
            ])
        }
        func makeAtom(_ fourCC: String, _ payload: Data) -> Data {
            let typeBytes = fourCC.data(using: .isoLatin1)!
            return be32(UInt32(payload.count + 8)) + typeBytes + payload
        }
        func makeDataAtom(type: UInt32, locale: UInt32, payload: Data) -> Data {
            makeAtom("data", be32(type) + be32(locale) + payload)
        }
        func makeFreeform(mean: String, name: String, dataAtoms: Data) -> Data {
            let body = makeAtom("mean", be32(0) + Data(mean.utf8))
                + makeAtom("name", be32(0) + Data(name.utf8))
                + dataAtoms
            return makeAtom("----", body)
        }
        func readDataHeaders(for key: String, from oracle: ContractMP4Oracle) throws -> [(type: UInt32, locale: UInt32, payload: Data)] {
            guard let rawAtoms = oracle.items[key], !rawAtoms.isEmpty else { return [] }
            var results: [(UInt32, UInt32, Data)] = []
            for rawAtom in rawAtoms {
                let outer = try ContractMP4Oracle.atoms(rawAtom, 0..<rawAtom.count)
                guard outer.count == 1 else { continue }
                let children = try ContractMP4Oracle.atoms(rawAtom, outer[0].payload)
                for child in children where child.type == "data" {
                    let bytes = Data(rawAtom[child.payload])
                    guard bytes.count >= 8 else { continue }
                    let typeFlags = (UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16) | (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
                    let locale = (UInt32(bytes[4]) << 24) | (UInt32(bytes[5]) << 16) | (UInt32(bytes[6]) << 8) | UInt32(bytes[7])
                    results.append((typeFlags, locale, Data(bytes.dropFirst(8))))
                }
            }
            return results
        }

        let canadianFrench: UInt32 = 0x4341_1A41
        let titleFreeformKey = "----:com.apple.iTunes:TITLE"
        let utf16Comment = Data([0x00, 0x42, 0x00, 0x6F, 0x00, 0x6E, 0x00, 0x6A, 0x00, 0x6F, 0x00, 0x75, 0x00, 0x72]) // UTF-16BE "Bonjour"
        let utf16Artist = Data([0x00, 0x41, 0x00, 0x72, 0x00, 0x74]) // UTF-16BE "Art"

        enum EditRoute: CaseIterable {
            case editorPlID, rawTitle, editorTitle, typedAlbum
        }

        // 1. Duplicate ----:com.apple.iTunes:TITLE atoms (different values, first with locale 0x43411A41)
        //    plus duplicate 4-char ©grp atoms survive byte-for-byte across all 4 edit routes.
        let duplicateILST =
            makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Native Title".utf8)))
            + makeFreeform(
                mean: "com.apple.iTunes",
                name: "TITLE",
                dataAtoms: makeDataAtom(type: 1, locale: canadianFrench, payload: Data("Premier Titre".utf8))
            )
            + makeFreeform(
                mean: "com.apple.iTunes",
                name: "TITLE",
                dataAtoms: makeDataAtom(type: 1, locale: 0, payload: Data("Second Title".utf8))
            )
            + makeAtom("©grp", makeDataAtom(type: 1, locale: canadianFrench, payload: Data("Groupe Un".utf8)))
            + makeAtom("©grp", makeDataAtom(type: 1, locale: 0, payload: Data("Group Two".utf8)))

        for route in EditRoute.allCases {
            try ContractFixture.withCopy("m4a") { url in
                try ContractMP4Seed.seedRawILST(duplicateILST, to: url)
                let before = try ContractMP4Oracle.read(url)
                #expect(before.items[titleFreeformKey]?.count == 2)
                #expect(before.items["©grp"]?.count == 2)
                let version = try TagLibMetadataManager.fileVersion(at: url)

                switch route {
                case .editorPlID:
                    try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                        [.itunesAlbumID: .integer(6_829_122_413)],
                        to: url,
                        expectedVersion: version
                    )
                case .rawTitle:
                    try TagLibMetadataManager.applyRawMetadataPatch(
                        RawMetadataPatch(valuesToSet: ["TITLE": ["Raw Updated Title"]]),
                        to: url,
                        expectedVersion: version
                    )
                case .editorTitle:
                    try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                        [:],
                        raw: RawMetadataPatch(valuesToSet: ["TITLE": ["Editor Updated Title"]]),
                        to: url,
                        expectedVersion: version
                    )
                case .typedAlbum:
                    try TagLibMetadataManager.applyMetadataPatch(
                        MetadataPatch(fields: [.album: .text("Typed Album")]),
                        to: url,
                        expectedVersion: version
                    )
                }

                let after = try ContractMP4Oracle.read(url)
                #expect(after.items[titleFreeformKey] == before.items[titleFreeformKey])
                let titleHeaders = try readDataHeaders(for: titleFreeformKey, from: after)
                try #require(titleHeaders.count == 2)
                #expect(titleHeaders[0].locale == canadianFrench)
                #expect(titleHeaders[0].payload == Data("Premier Titre".utf8))
                #expect(titleHeaders[1].locale == 0)
                #expect(titleHeaders[1].payload == Data("Second Title".utf8))

                #expect(after.items["©grp"] == before.items["©grp"])
                let grpHeaders = try readDataHeaders(for: "©grp", from: after)
                try #require(grpHeaders.count == 2)
                #expect(grpHeaders[0].locale == canadianFrench)
                #expect(grpHeaders[1].payload == Data("Group Two".utf8))
                #expect(after.audio == before.audio)
            }
        }

        // 2. UTF-16BE ©cmt (data type 2), UTF-16BE ©ART (data type 2), and opaque binary 4-char XXXX
        //    survive byte-for-byte across all 4 edit routes.
        let utf16ILST =
            makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Native Title".utf8)))
            + makeAtom("©cmt", makeDataAtom(type: 2, locale: canadianFrench, payload: utf16Comment))
            + makeAtom("©ART", makeDataAtom(type: 2, locale: 0, payload: utf16Artist))
            + makeAtom("XXXX", makeDataAtom(type: 0, locale: canadianFrench, payload: Data([0xCA, 0xFE, 0xBA, 0xBE])))

        for route in EditRoute.allCases {
            try ContractFixture.withCopy("m4a") { url in
                try ContractMP4Seed.seedRawILST(utf16ILST, to: url)
                let before = try ContractMP4Oracle.read(url)
                let version = try TagLibMetadataManager.fileVersion(at: url)

                switch route {
                case .editorPlID:
                    try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                        [.itunesAlbumID: .integer(6_829_122_413)],
                        to: url,
                        expectedVersion: version
                    )
                case .rawTitle:
                    try TagLibMetadataManager.applyRawMetadataPatch(
                        RawMetadataPatch(valuesToSet: ["TITLE": ["Raw Updated Title"]]),
                        to: url,
                        expectedVersion: version
                    )
                case .editorTitle:
                    try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                        [:],
                        raw: RawMetadataPatch(valuesToSet: ["TITLE": ["Editor Updated Title"]]),
                        to: url,
                        expectedVersion: version
                    )
                case .typedAlbum:
                    try TagLibMetadataManager.applyMetadataPatch(
                        MetadataPatch(fields: [.album: .text("Typed Album")]),
                        to: url,
                        expectedVersion: version
                    )
                }

                let after = try ContractMP4Oracle.read(url)
                #expect(after.items["©cmt"] == before.items["©cmt"])
                let cmtHeaders = try readDataHeaders(for: "©cmt", from: after)
                try #require(cmtHeaders.count == 1)
                #expect(cmtHeaders[0].type == 2)
                #expect(cmtHeaders[0].locale == canadianFrench)
                #expect(cmtHeaders[0].payload == utf16Comment)
                #expect(after.items["©ART"] == before.items["©ART"])
                #expect(after.items["XXXX"] == before.items["XXXX"])
                #expect(after.audio == before.audio)
            }
        }

        // 3. Conflicting writes/deletes targeting an unparsed UTF-16BE ©cmt, or removing the last parsed atom
        //    so unparsed atoms cannot be preserved, must reject and leave the file byte-for-byte intact.
        try ContractFixture.withCopy("m4a") { url in
            let singleParsedPlusUTF16 =
                makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Only Parsed".utf8)))
                + makeAtom("©cmt", makeDataAtom(type: 2, locale: 0, payload: utf16Comment))
            try ContractMP4Seed.seedRawILST(singleParsedPlusUTF16, to: url)
            let beforeBytes = try ContractFixture.bytes(url)
            let version = try TagLibMetadataManager.fileVersion(at: url)

            do {
                try TagLibMetadataManager.applyRawMetadataPatch(
                    RawMetadataPatch(valuesToSet: ["COMMENT": ["Conflicting UTF-8"]]),
                    to: url,
                    expectedVersion: version
                )
                Issue.record("Writing COMMENT when an unparsed UTF-16BE ©cmt exists must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            do {
                try TagLibMetadataManager.applyRawMetadataPatch(
                    RawMetadataPatch(removingKeys: ["COMMENT"]),
                    to: url,
                    expectedVersion: version
                )
                Issue.record("Removing COMMENT when an unparsed UTF-16BE ©cmt exists must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            do {
                try TagLibMetadataManager.applyMetadataPatch(
                    MetadataPatch(fields: [.comment: .text("Conflicting Typed")]),
                    to: url,
                    expectedVersion: version
                )
                Issue.record("Typed comment edit when an unparsed UTF-16BE ©cmt exists must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            do {
                try TagLibMetadataManager.applyRawMetadataPatch(
                    RawMetadataPatch(removingKeys: ["TITLE"]),
                    to: url,
                    expectedVersion: version
                )
                Issue.record("Removing the last parsed atom when an unparsed UTF-16BE ©cmt exists must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)
        }
    }

    @Test func explicitDeletionOfUnparsedMP4AtomsRejectsAtomicallyAcrossAPIs() throws {
        func be32(_ value: UInt32) -> Data {
            Data([
                UInt8((value >> 24) & 0xFF),
                UInt8((value >> 16) & 0xFF),
                UInt8((value >> 8) & 0xFF),
                UInt8(value & 0xFF),
            ])
        }
        func makeAtom(_ fourCC: String, _ payload: Data) -> Data {
            let typeBytes = fourCC.data(using: .isoLatin1)!
            return be32(UInt32(payload.count + 8)) + typeBytes + payload
        }
        func makeDataAtom(type: UInt32, locale: UInt32, payload: Data) -> Data {
            makeAtom("data", be32(type) + be32(locale) + payload)
        }
        func makeFreeform(mean: String, name: String, dataAtoms: Data) -> Data {
            let body = makeAtom("mean", be32(0) + Data(mean.utf8))
                + makeAtom("name", be32(0) + Data(name.utf8))
                + dataAtoms
            return makeAtom("----", body)
        }

        let canadianFrench: UInt32 = 0x4341_1A41
        let utf16Bonjour = Data([0x00, 0x42, 0x00, 0x6F, 0x00, 0x6E, 0x00, 0x6A, 0x00, 0x6F, 0x00, 0x75, 0x00, 0x72])
        let utf16Label = Data([0x00, 0x4C, 0x00, 0x61, 0x00, 0x62, 0x00, 0x65, 0x00, 0x6C])

        // 1. UTF-16BE ©cmt: typed, structured (mp4Atoms & properties), raw replace, and low-level Basic writes
        //    must reject explicit deletion/replacement atomically without committing companion edits.
        try ContractFixture.withCopy("m4a") { url in
            let ilst =
                makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Original Title".utf8)))
                + makeAtom("©alb", makeDataAtom(type: 1, locale: 0, payload: Data("Original Album".utf8)))
                + makeAtom("©cmt", makeDataAtom(type: 2, locale: canadianFrench, payload: utf16Bonjour))
            try ContractMP4Seed.seedRawILST(ilst, to: url)
            let beforeBytes = try ContractFixture.bytes(url)
            let version = try TagLibMetadataManager.fileVersion(at: url)

            // Typed delete alone and combined with an album edit.
            do {
                try TagLibMetadataManager.applyMetadataPatch(
                    MetadataPatch(fields: [.comment: .remove]),
                    to: url,
                    expectedVersion: version
                )
                Issue.record("Typed deletion of UTF-16BE ©cmt must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            do {
                try TagLibMetadataManager.applyMetadataPatch(
                    MetadataPatch(fields: [.comment: .remove, .album: .text("Must Not Commit")]),
                    to: url,
                    expectedVersion: version
                )
                Issue.record("Combined typed deletion of UTF-16BE ©cmt + album edit must reject atomically.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            // Structured mp4Atoms delete (both remove: true and empty values) combined with album edit.
            do {
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(mp4Atoms: [
                        StructuredMP4Atom(key: "©cmt", type: "stringList", remove: true),
                        StructuredMP4Atom(key: "©alb", type: "stringList", values: ["Must Not Commit"]),
                    ]),
                    to: url,
                    expectedVersion: version
                )
                Issue.record("Structured mp4Atoms deletion of UTF-16BE ©cmt must reject atomically.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            do {
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(mp4Atoms: [
                        StructuredMP4Atom(key: "©cmt", type: "stringList", values: []),
                        StructuredMP4Atom(key: "©alb", type: "stringList", values: ["Must Not Commit"]),
                    ]),
                    to: url,
                    expectedVersion: version
                )
                Issue.record("Structured empty-values removal of UTF-16BE ©cmt must reject atomically.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            // Structured properties delete with includeProperties: true combined with album edit.
            do {
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(properties: [
                        StructuredPropertyEntry(key: "COMMENT", values: []),
                        StructuredPropertyEntry(key: "ALBUM", values: ["Must Not Commit"]),
                    ]),
                    to: url,
                    includeProperties: true,
                    expectedVersion: version
                )
                Issue.record("Structured properties deletion of UTF-16BE ©cmt must reject atomically.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            // Raw PropertyMap full replacement (.replace) implicitly deletes COMMENT and must reject.
            do {
                try TagLibMetadataManager.writeRawMetadataPropertyMapWithVerification(
                    ["TITLE": "Must Not Commit"],
                    to: url,
                    mode: .replace,
                    expectedVersion: version
                )
                Issue.record("Raw scalar .replace over UTF-16BE ©cmt must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            do {
                try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                    ["TITLE": ["Must Not Commit"]],
                    to: url,
                    mode: .replace,
                    expectedVersion: version
                )
                Issue.record("Raw multi-value .replace over UTF-16BE ©cmt must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            // Low-level Basic replacement clears comment and must reject without modifying the file.
            let model = try TagLibMetadataExtractor.extractMetadata(from: url)
            model.album = "Must Not Commit"
            do {
                _ = try TagLibMetadataManager.writeTagMetadata(model, to: url, expectedVersion: version)
                Issue.record("Low-level Basic write over UTF-16BE ©cmt must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            // Direct exported bridge raw replace & structured delete over UTF-16BE ©cmt must also reject without mutating bytes.
            do {
                try TagLibMetadataExtractor.writeRawPropertyMap(["TITLE": "Must Not Commit"], to: url)
                Issue.record("Direct bridge writeRawPropertyMap over UTF-16BE ©cmt must reject.")
            } catch let error as NSError {
                #expect(error.domain == "TagLibMetadataExtractor")
                #expect(error.code == 9286)
            }
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            // Full container erase strips ilst completely, removing UTF-16BE ©cmt as well as parsed atoms.
            try TagLibMetadataManager.eraseAllMetadataWithVerification(from: url, expectedVersion: version)
            let erased = try ContractMP4Oracle.read(url, allowingAbsentMetadata: true)
            #expect(erased.items["©cmt"] == nil)
            #expect(erased.items["©nam"] == nil)
            #expect(erased.items["©alb"] == nil)
        }

        // 2. UTF-16BE ©pub: MP4 editor deletion alone and combined with catalog ID / title edits must reject atomically.
        try ContractFixture.withCopy("m4a") { url in
            let ilst =
                makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Original Title".utf8)))
                + makeAtom("©pub", makeDataAtom(type: 2, locale: canadianFrench, payload: utf16Label))
            try ContractMP4Seed.seedRawILST(ilst, to: url)
            let beforeBytes = try ContractFixture.bytes(url)
            let version = try TagLibMetadataManager.fileVersion(at: url)

            do {
                try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                    [.publisher: .remove],
                    to: url,
                    expectedVersion: version
                )
                Issue.record("MP4 editor deletion of UTF-16BE ©pub must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            do {
                try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                    [
                        .publisher: .remove,
                        .itunesCatalogID: .integer(6_829_122_414),
                    ],
                    raw: RawMetadataPatch(valuesToSet: ["TITLE": ["Must Not Commit"]]),
                    to: url,
                    expectedVersion: version
                )
                Issue.record("Combined MP4 editor deletion of UTF-16BE ©pub + catalog ID + title must reject atomically.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            do {
                try TagLibMetadataManager.applyMetadataPatch(
                    MetadataPatch(fields: [.publisher: .remove, .album: .text("Must Not Commit")]),
                    to: url,
                    expectedVersion: version
                )
                Issue.record("Combined typed deletion of UTF-16BE ©pub + album edit must reject atomically.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)
        }

        // 3. Mixed UTF-8 + UTF-16BE ©cmt: targeting comment (even with the same UTF-8 value or delete) must reject,
        //    leaving both atoms untouched.
        try ContractFixture.withCopy("m4a") { url in
            let ilst =
                makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Track".utf8)))
                + makeAtom("©cmt", makeDataAtom(type: 1, locale: 0, payload: Data("English".utf8)))
                + makeAtom("©cmt", makeDataAtom(type: 2, locale: 0, payload: utf16Bonjour))
            try ContractMP4Seed.seedRawILST(ilst, to: url)
            let beforeBytes = try ContractFixture.bytes(url)
            let version = try TagLibMetadataManager.fileVersion(at: url)

            do {
                try TagLibMetadataManager.applyMetadataPatch(
                    MetadataPatch(fields: [.comment: .text("English"), .album: .text("Must Not Commit")]),
                    to: url,
                    expectedVersion: version
                )
                Issue.record("Same-value typed write targeting mixed UTF-8/UTF-16BE ©cmt must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            do {
                try TagLibMetadataManager.applyRawMetadataPatch(
                    RawMetadataPatch(valuesToSet: ["COMMENT": ["English"], "ALBUM": ["Must Not Commit"]]),
                    to: url,
                    expectedVersion: version
                )
                Issue.record("Same-value raw write targeting mixed UTF-8/UTF-16BE ©cmt must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            do {
                try TagLibMetadataManager.updateBasicMetadata(at: url) {
                    $0.comment = ""
                    $0.album = "Must Not Commit"
                }
                Issue.record("Basic update clearing mixed UTF-8/UTF-16BE ©cmt must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)
        }

        // 4. Structured includeProperties: true editing TITLE must preserve a coexisting shadowed TITLE freeform.
        try ContractFixture.withCopy("m4a") { url in
            let titleFreeformKey = "----:com.apple.iTunes:TITLE"
            let ilst =
                makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Native Title".utf8)))
                + makeFreeform(
                    mean: "com.apple.iTunes",
                    name: "TITLE",
                    dataAtoms: makeDataAtom(type: 1, locale: canadianFrench, payload: Data("Titre Libre".utf8))
                )
            try ContractMP4Seed.seedRawILST(ilst, to: url)
            let before = try ContractMP4Oracle.read(url)
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                StructuredMetadata(properties: [
                    StructuredPropertyEntry(key: "TITLE", values: ["Structured Native Title"]),
                ]),
                to: url,
                includeProperties: true
            )
            let after = try ContractMP4Oracle.read(url)
            #expect(try after.text("©nam") == "Structured Native Title")
            #expect(after.items[titleFreeformKey] == before.items[titleFreeformKey])
            #expect(after.audio == before.audio)
        }
    }

    @Test func unrelatedEditsPreserveDuplicateMixedCommentOrderAndBytes() async throws {
        func be32(_ value: UInt32) -> Data {
            Data([
                UInt8((value >> 24) & 0xFF),
                UInt8((value >> 16) & 0xFF),
                UInt8((value >> 8) & 0xFF),
                UInt8(value & 0xFF),
            ])
        }
        func makeAtom(_ fourCC: String, _ payload: Data) -> Data {
            let typeBytes = fourCC.data(using: .isoLatin1)!
            return be32(UInt32(payload.count + 8)) + typeBytes + payload
        }
        func makeDataAtom(type: UInt32, locale: UInt32, payload: Data) -> Data {
            makeAtom("data", be32(type) + be32(locale) + payload)
        }
        func readDataHeaders(for key: String, from oracle: ContractMP4Oracle) throws -> [(type: UInt32, locale: UInt32, payload: Data)] {
            guard let rawAtoms = oracle.items[key], !rawAtoms.isEmpty else { return [] }
            var results: [(UInt32, UInt32, Data)] = []
            for rawAtom in rawAtoms {
                let outer = try ContractMP4Oracle.atoms(rawAtom, 0..<rawAtom.count)
                guard outer.count == 1 else { continue }
                let children = try ContractMP4Oracle.atoms(rawAtom, outer[0].payload)
                for child in children where child.type == "data" {
                    let bytes = Data(rawAtom[child.payload])
                    guard bytes.count >= 8 else { continue }
                    let typeFlags = (UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16) | (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
                    let locale = (UInt32(bytes[4]) << 24) | (UInt32(bytes[5]) << 16) | (UInt32(bytes[6]) << 8) | UInt32(bytes[7])
                    results.append((typeFlags, locale, Data(bytes.dropFirst(8))))
                }
            }
            return results
        }
        #if canImport(AVFoundation)
        func loadAVFoundationComments(at url: URL) async throws -> [String] {
            let asset = AVURLAsset(url: url)
            let items = try await asset.loadMetadata(for: .iTunesMetadata)
            let comments = AVMetadataItem.metadataItems(from: items, filteredByIdentifier: .iTunesMetadataUserComment)
            var values: [String] = []
            for item in comments {
                if let text = try await item.load(.stringValue) {
                    values.append(text)
                }
            }
            return values
        }
        #endif

        let canadianFrench: UInt32 = 0x4341_1A41
        let usEnglish: UInt32 = 0x5553_0000
        let utf8English = Data("English".utf8)
        let utf16Bonjour = Data([0x00, 0x42, 0x00, 0x6F, 0x00, 0x6E, 0x00, 0x6A, 0x00, 0x6F, 0x00, 0x75, 0x00, 0x72])
        let utf8Third = Data("Third".utf8)

        enum UnrelatedEditRoute: CaseIterable {
            case editorPlID, rawTitle, typedAlbum, basicAlbum, structuredPublisher
        }

        func withAsyncM4ACopy(_ body: (URL) async throws -> Void) async throws {
            let source = try ContractFixture.url("m4a")
            let directory = FileManager.default.temporaryDirectory
                .appendingPathComponent("mp4-order-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let copy = directory.appendingPathComponent("fixture.m4a")
            try FileManager.default.copyItem(at: source, to: copy)
            try await body(copy)
        }

        // 1. UTF-8 ©cmt("English") followed by UTF-16BE ©cmt("Bonjour") must keep exact bytes and order
        //    (and AVFoundation must continue returning "English" first) across unrelated edits.
        let englishThenBonjour =
            makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Track".utf8)))
            + makeAtom("©cmt", makeDataAtom(type: 1, locale: usEnglish, payload: utf8English))
            + makeAtom("©cmt", makeDataAtom(type: 2, locale: canadianFrench, payload: utf16Bonjour))

        for route in UnrelatedEditRoute.allCases {
            try await withAsyncM4ACopy { url in
                try ContractMP4Seed.seedRawILST(englishThenBonjour, to: url)
                let before = try ContractMP4Oracle.read(url)
                #if canImport(AVFoundation)
                let beforeAV = try await loadAVFoundationComments(at: url)
                #expect(beforeAV == ["English", "Bonjour"])
                #endif
                let version = try TagLibMetadataManager.fileVersion(at: url)

                switch route {
                case .editorPlID:
                    try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                        [.itunesAlbumID: .integer(6_829_122_413)],
                        to: url,
                        expectedVersion: version
                    )
                case .rawTitle:
                    try TagLibMetadataManager.applyRawMetadataPatch(
                        RawMetadataPatch(valuesToSet: ["TITLE": ["Raw Updated Title"]]),
                        to: url,
                        expectedVersion: version
                    )
                case .typedAlbum:
                    try TagLibMetadataManager.applyMetadataPatch(
                        MetadataPatch(fields: [.album: .text("Typed Album")]),
                        to: url,
                        expectedVersion: version
                    )
                case .basicAlbum:
                    try TagLibMetadataManager.updateBasicMetadata(at: url) {
                        $0.album = "Basic Album"
                    }
                case .structuredPublisher:
                    try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                        StructuredMetadata(mp4Atoms: [
                            StructuredMP4Atom(key: "©pub", type: "stringList", values: ["Structured Label"]),
                        ]),
                        to: url,
                        expectedVersion: version
                    )
                }

                let after = try ContractMP4Oracle.read(url)
                #expect(after.items["©cmt"] == before.items["©cmt"])
                let headers = try readDataHeaders(for: "©cmt", from: after)
                try #require(headers.count == 2)
                #expect(headers[0].type == 1)
                #expect(headers[0].locale == usEnglish)
                #expect(headers[0].payload == utf8English)
                #expect(headers[1].type == 2)
                #expect(headers[1].locale == canadianFrench)
                #expect(headers[1].payload == utf16Bonjour)
                #expect(after.audio == before.audio)
                #if canImport(AVFoundation)
                let afterAV = try await loadAVFoundationComments(at: url)
                #expect(afterAV == ["English", "Bonjour"])
                #endif
            }
        }

        // 2. Reverse order: UTF-16BE ©cmt("Bonjour") followed by UTF-8 ©cmt("English") must stay reversed.
        let bonjourThenEnglish =
            makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Track".utf8)))
            + makeAtom("©cmt", makeDataAtom(type: 2, locale: canadianFrench, payload: utf16Bonjour))
            + makeAtom("©cmt", makeDataAtom(type: 1, locale: usEnglish, payload: utf8English))

        try await withAsyncM4ACopy { url in
            try ContractMP4Seed.seedRawILST(bonjourThenEnglish, to: url)
            let before = try ContractMP4Oracle.read(url)
            let version = try TagLibMetadataManager.fileVersion(at: url)
            try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                [.itunesAlbumID: .integer(6_829_122_413)],
                to: url,
                expectedVersion: version
            )
            let after = try ContractMP4Oracle.read(url)
            #expect(after.items["©cmt"] == before.items["©cmt"])
            let headers = try readDataHeaders(for: "©cmt", from: after)
            try #require(headers.count == 2)
            #expect(headers[0].type == 2)
            #expect(headers[0].payload == utf16Bonjour)
            #expect(headers[1].type == 1)
            #expect(headers[1].payload == utf8English)
            #expect(after.audio == before.audio)
            #if canImport(AVFoundation)
            let afterAV = try await loadAVFoundationComments(at: url)
            #expect(afterAV == ["Bonjour", "English"])
            #endif
        }

        // 3. Interleaved triple: UTF-8, UTF-16BE, UTF-8 must preserve all three in exact relative order.
        let interleaved =
            makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Track".utf8)))
            + makeAtom("©cmt", makeDataAtom(type: 1, locale: usEnglish, payload: utf8English))
            + makeAtom("©cmt", makeDataAtom(type: 2, locale: canadianFrench, payload: utf16Bonjour))
            + makeAtom("©cmt", makeDataAtom(type: 1, locale: 0, payload: utf8Third))

        try await withAsyncM4ACopy { url in
            try ContractMP4Seed.seedRawILST(interleaved, to: url)
            let before = try ContractMP4Oracle.read(url)
            let version = try TagLibMetadataManager.fileVersion(at: url)
            try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                [.itunesAlbumID: .integer(6_829_122_413)],
                to: url,
                expectedVersion: version
            )
            let after = try ContractMP4Oracle.read(url)
            #expect(after.items["©cmt"] == before.items["©cmt"])
            let headers = try readDataHeaders(for: "©cmt", from: after)
            try #require(headers.count == 3)
            #expect(headers[0].payload == utf8English)
            #expect(headers[1].payload == utf16Bonjour)
            #expect(headers[2].payload == utf8Third)
            #expect(after.audio == before.audio)
            #if canImport(AVFoundation)
            let afterAV = try await loadAVFoundationComments(at: url)
            #expect(afterAV == ["English", "Bonjour", "Third"])
            #endif
        }
    }

    @Test func structuredPropertiesAndReplaceHonorMP4FreeformsAliasesAndRollback() throws {
        func be32(_ value: UInt32) -> Data {
            Data([
                UInt8((value >> 24) & 0xFF),
                UInt8((value >> 16) & 0xFF),
                UInt8((value >> 8) & 0xFF),
                UInt8(value & 0xFF),
            ])
        }
        func makeAtom(_ fourCC: String, _ payload: Data) -> Data {
            let typeBytes = fourCC.data(using: .isoLatin1)!
            return be32(UInt32(payload.count + 8)) + typeBytes + payload
        }
        func makeDataAtom(type: UInt32, locale: UInt32, payload: Data) -> Data {
            makeAtom("data", be32(type) + be32(locale) + payload)
        }
        func makeFreeform(mean: String, name: String, dataAtoms: Data) -> Data {
            let body = makeAtom("mean", be32(0) + Data(mean.utf8))
                + makeAtom("name", be32(0) + Data(name.utf8))
                + dataAtoms
            return makeAtom("----", body)
        }
        func readDataHeaders(for key: String, from oracle: ContractMP4Oracle) throws -> [(type: UInt32, locale: UInt32, payload: Data)] {
            guard let rawAtoms = oracle.items[key], !rawAtoms.isEmpty else { return [] }
            var results: [(UInt32, UInt32, Data)] = []
            for rawAtom in rawAtoms {
                let outer = try ContractMP4Oracle.atoms(rawAtom, 0..<rawAtom.count)
                guard outer.count == 1 else { continue }
                let children = try ContractMP4Oracle.atoms(rawAtom, outer[0].payload)
                for child in children where child.type == "data" {
                    let bytes = Data(rawAtom[child.payload])
                    guard bytes.count >= 8 else { continue }
                    let typeFlags = (UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16) | (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
                    let locale = (UInt32(bytes[4]) << 24) | (UInt32(bytes[5]) << 16) | (UInt32(bytes[6]) << 8) | UInt32(bytes[7])
                    results.append((typeFlags, locale, Data(bytes.dropFirst(8))))
                }
            }
            return results
        }

        let canadianFrench: UInt32 = 0x4341_1A41
        let mbTypeKey = "----:com.apple.iTunes:MusicBrainz Album Type"
        let provenanceKey = "----:com.apple.iTunes:ProvenanceNote"
        let provenanceUpperKey = "----:com.apple.iTunes:PROVENANCENOTE"
        let customNamespaceKey = "----:com.example.custom:CustomNote"
        let utf16Bonjour = Data([0x00, 0x42, 0x00, 0x6F, 0x00, 0x6E, 0x00, 0x6A, 0x00, 0x6F, 0x00, 0x75, 0x00, 0x72])

        // 1. An ALBUM-only edit across every public MP4 write surface must preserve
        //    MusicBrainz Album Type and ProvenanceNote (locale 0x43411A41), avoid
        //    synthesizing uppercase PROVENANCENOTE, and keep mixed ©cmt order/bytes.
        let seededILST =
            makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Original Title".utf8)))
            + makeAtom("©alb", makeDataAtom(type: 1, locale: 0, payload: Data("Original Album".utf8)))
            + makeFreeform(
                mean: "com.apple.iTunes",
                name: "MusicBrainz Album Type",
                dataAtoms: makeDataAtom(type: 1, locale: canadianFrench, payload: Data("album".utf8))
            )
            + makeFreeform(
                mean: "com.apple.iTunes",
                name: "ProvenanceNote",
                dataAtoms: makeDataAtom(type: 1, locale: canadianFrench, payload: Data("Keep Note".utf8))
            )
            + makeFreeform(
                mean: "com.example.custom",
                name: "CustomNote",
                dataAtoms: makeDataAtom(type: 1, locale: canadianFrench, payload: Data("Keep Custom".utf8))
            )
            + makeAtom("©cmt", makeDataAtom(type: 1, locale: 0, payload: Data("English".utf8)))
            + makeAtom("©cmt", makeDataAtom(type: 2, locale: canadianFrench, payload: utf16Bonjour))

        enum AlbumWriteSurface: CaseIterable {
            case structuredProperties
            case structuredCombined
            case rawDelta
            case rawMerge
            case editorRawAndNative
            case typedPatch
            case basicUpdate
        }

        for surface in AlbumWriteSurface.allCases {
            try ContractFixture.withCopy("m4a") { url in
                try ContractMP4Seed.seedRawILST(seededILST, to: url)
                let before = try ContractMP4Oracle.read(url)
                let version = try TagLibMetadataManager.fileVersion(at: url)
                let expectedAlbum = "Updated \(surface)"

                switch surface {
                case .structuredProperties:
                    try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                        StructuredMetadata(properties: [
                            StructuredPropertyEntry(key: "ALBUM", values: [expectedAlbum]),
                        ]),
                        to: url,
                        includeProperties: true,
                        expectedVersion: version
                    )
                case .structuredCombined:
                    try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                        StructuredMetadata(
                            properties: [StructuredPropertyEntry(key: "ALBUM", values: [expectedAlbum])],
                            mp4Atoms: [StructuredMP4Atom(key: "plID", type: "longLong", value: "6829122413")]
                        ),
                        to: url,
                        includeProperties: true,
                        expectedVersion: version
                    )
                case .rawDelta:
                    try TagLibMetadataManager.applyRawMetadataPatch(
                        RawMetadataPatch(valuesToSet: ["ALBUM": [expectedAlbum]]),
                        to: url,
                        expectedVersion: version
                    )
                case .rawMerge:
                    try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                        ["ALBUM": [expectedAlbum]],
                        to: url,
                        mode: .merge,
                        expectedVersion: version
                    )
                case .editorRawAndNative:
                    try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                        [.itunesAlbumID: .integer(6_829_122_413)],
                        raw: RawMetadataPatch(valuesToSet: ["ALBUM": [expectedAlbum]]),
                        to: url,
                        expectedVersion: version
                    )
                case .typedPatch:
                    try TagLibMetadataManager.applyMetadataPatch(
                        MetadataPatch(fields: [.album: .text(expectedAlbum)]),
                        to: url,
                        expectedVersion: version
                    )
                case .basicUpdate:
                    try TagLibMetadataManager.updateBasicMetadata(at: url) {
                        $0.album = expectedAlbum
                    }
                }

                let after = try ContractMP4Oracle.read(url)
                #expect(try after.text("©alb") == expectedAlbum)
                #expect(after.items[mbTypeKey] == before.items[mbTypeKey])
                let mbHeaders = try readDataHeaders(for: mbTypeKey, from: after)
                try #require(mbHeaders.count == 1)
                #expect(mbHeaders[0].locale == canadianFrench)
                #expect(mbHeaders[0].payload == Data("album".utf8))

                #expect(after.items[provenanceKey] == before.items[provenanceKey])
                let provHeaders = try readDataHeaders(for: provenanceKey, from: after)
                try #require(provHeaders.count == 1)
                #expect(provHeaders[0].locale == canadianFrench)
                #expect(provHeaders[0].payload == Data("Keep Note".utf8))

                #expect(after.items[provenanceUpperKey] == nil)
                #expect(after.items[customNamespaceKey] == before.items[customNamespaceKey])
                #expect(after.items["©cmt"] == before.items["©cmt"])
                #expect(after.audio == before.audio)
            }
        }

        // Also check whole-map .replace (both multi-value and scalar) and low-level Basic write
        // when replaying snapshot data with only ALBUM changed.
        try ContractFixture.withCopy("m4a") { url in
            let parsedOnlyILST =
                makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Original Title".utf8)))
                + makeAtom("©alb", makeDataAtom(type: 1, locale: 0, payload: Data("Original Album".utf8)))
                + makeFreeform(
                    mean: "com.apple.iTunes",
                    name: "MusicBrainz Album Type",
                    dataAtoms: makeDataAtom(type: 1, locale: canadianFrench, payload: Data("album".utf8))
                )
                + makeFreeform(
                    mean: "com.apple.iTunes",
                    name: "ProvenanceNote",
                    dataAtoms: makeDataAtom(type: 1, locale: canadianFrench, payload: Data("Keep Note".utf8))
                )
            try ContractMP4Seed.seedRawILST(parsedOnlyILST, to: url)
            let before = try ContractMP4Oracle.read(url)
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            var replaced = Dictionary(uniqueKeysWithValues: snapshot.raw.properties.map { ($0.key, $0.values) })
            replaced["ALBUM"] = ["Replaced Album"]
            try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                replaced,
                to: url,
                mode: .replace,
                expectedVersion: snapshot.fileVersion
            )
            let after = try ContractMP4Oracle.read(url)
            #expect(try after.text("©alb") == "Replaced Album")
            #expect(after.items[mbTypeKey] == before.items[mbTypeKey])
            #expect(after.items[provenanceKey] == before.items[provenanceKey])
            #expect(after.items[provenanceUpperKey] == nil)
            #expect(after.audio == before.audio)

            // Scalar .replace must preserve the exact same freeform case and locale bytes.
            let v2 = try TagLibMetadataManager.fileVersion(at: url)
            var scalarReplaced = Dictionary(uniqueKeysWithValues: replaced.compactMap { k, v in v.first.map { (k, $0) } })
            scalarReplaced["ALBUM"] = "Scalar Replaced Album"
            try TagLibMetadataManager.writeRawMetadataPropertyMapWithVerification(
                scalarReplaced,
                to: url,
                mode: .replace,
                expectedVersion: v2
            )
            let afterScalar = try ContractMP4Oracle.read(url)
            #expect(try afterScalar.text("©alb") == "Scalar Replaced Album")
            #expect(afterScalar.items[mbTypeKey] == before.items[mbTypeKey])
            #expect(afterScalar.items[provenanceKey] == before.items[provenanceKey])
            #expect(afterScalar.items[provenanceUpperKey] == nil)
            #expect(afterScalar.audio == before.audio)

            // Low-level Basic read/modify/write must also preserve untouched freeform locale and case.
            let v3 = try TagLibMetadataManager.fileVersion(at: url)
            let model = try TagLibMetadataExtractor.extractMetadata(from: url)
            model.album = "LowLevel Album"
            _ = try TagLibMetadataManager.writeTagMetadata(model, to: url, expectedVersion: v3)
            let afterLowLevel = try ContractMP4Oracle.read(url)
            #expect(try afterLowLevel.text("©alb") == "LowLevel Album")
            #expect(afterLowLevel.items[mbTypeKey] == before.items[mbTypeKey])
            #expect(afterLowLevel.items[provenanceKey] == before.items[provenanceKey])
            #expect(afterLowLevel.items[provenanceUpperKey] == nil)
            #expect(afterLowLevel.audio == before.audio)
        }

        // Whole-map .replace on a freeform-only TITLE (no ©nam) must not synthesize ©nam.
        try ContractFixture.withCopy("m4a") { url in
            let titleFreeformKey = "----:com.apple.iTunes:TITLE"
            let freeformOnlyILST =
                makeFreeform(
                    mean: "com.apple.iTunes",
                    name: "TITLE",
                    dataAtoms: makeDataAtom(type: 1, locale: canadianFrench, payload: Data("Freeform Only".utf8))
                )
                + makeAtom("©alb", makeDataAtom(type: 1, locale: 0, payload: Data("Old Album".utf8)))
            try ContractMP4Seed.seedRawILST(freeformOnlyILST, to: url)
            let before = try ContractMP4Oracle.read(url)
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            var replaced = Dictionary(uniqueKeysWithValues: snapshot.raw.properties.map { ($0.key, $0.values) })
            replaced["ALBUM"] = ["New Album"]
            try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                replaced,
                to: url,
                mode: .replace,
                expectedVersion: snapshot.fileVersion
            )
            let after = try ContractMP4Oracle.read(url)
            #expect(after.items["©nam"] == nil)
            #expect(after.items[titleFreeformKey] == before.items[titleFreeformKey])
            #expect(try after.text("©alb") == "New Album")
            #expect(after.audio == before.audio)
        }

        // 2. Structured includeProperties: true must enforce MP4 non-canonical alias rejection
        //    (matching Raw APIs) and roll back combined transactions cleanly without partial writes.
        try ContractFixture.withCopy("m4a") { url in
            try ContractMP4Seed.seed([
                .init(key: "©nam", value: .text("Title")),
                .init(key: "pgap", value: .integer(0, byteCount: 1)),
                .init(key: "shwm", value: .integer(0, byteCount: 1)),
                .init(key: "ownr", value: .text("Original Owner")),
                .init(key: "©grp", value: .text("Original Group")),
            ], to: url)
            let beforeBytes = try ContractFixture.bytes(url)
            let version = try TagLibMetadataManager.fileVersion(at: url)

            for alias in ["ITUNESGAPLESS", "SHOWMOVEMENT", "ITUNESOWNER", "CONTENTGROUP", "----:com.apple.iTunes:FOO"] {
                do {
                    try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                        StructuredMetadata(
                            properties: [
                                StructuredPropertyEntry(key: alias, values: ["1"]),
                                StructuredPropertyEntry(key: "ALBUM", values: ["Must Not Commit"]),
                            ],
                            mp4Atoms: [
                                StructuredMP4Atom(key: "plID", type: "longLong", value: "6829122413"),
                            ]
                        ),
                        to: url,
                        includeProperties: true,
                        expectedVersion: version
                    )
                    Issue.record("Structured write with non-canonical MP4 alias \(alias) must reject.")
                } catch TagLibManagerError.unsupportedWritePolicy {}
                #expect(try ContractFixture.bytes(url) == beforeBytes)
            }

            // Direct bridge writeStructuredMetadata must reject the same alias with code 9285.
            do {
                try TagLibMetadataExtractor.writeStructuredMetadata(
                    ["properties": [["key": "ITUNESGAPLESS", "values": ["1"]] as NSDictionary] as NSArray],
                    to: url
                )
                Issue.record("Direct bridge writeStructuredMetadata with ITUNESGAPLESS must reject.")
            } catch let error as NSError {
                #expect(error.domain == "TagLibMetadataExtractor")
                #expect(error.code == 9285)
            }
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            // Canonical PropertyMap keys update pgap and shwm directly without creating freeforms.
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                StructuredMetadata(properties: [
                    StructuredPropertyEntry(key: "GAPLESSPLAYBACK", values: ["1"]),
                    StructuredPropertyEntry(key: "SHOWWORKMOVEMENT", values: ["1"]),
                ]),
                to: url,
                includeProperties: true,
                expectedVersion: version
            )
            let updated = try ContractMP4Oracle.read(url)
            #expect(try updated.integer("pgap") == 1)
            #expect(try updated.integer("shwm") == 1)
            #expect(updated.items["----:com.apple.iTunes:ITUNESGAPLESS"] == nil)
            #expect(updated.items["----:com.apple.iTunes:SHOWMOVEMENT"] == nil)
            #expect(updated.items["----:com.apple.iTunes:GAPLESSPLAYBACK"] == nil)
            #expect(updated.items["----:com.apple.iTunes:SHOWWORKMOVEMENT"] == nil)
        }

        // 3. Structured property edits/deletes of mixed-case freeforms, canonical mapped freeforms,
        //    and shadowed native atoms must preserve single owners and roll back on shadowed delete.
        try ContractFixture.withCopy("m4a") { url in
            let titleFreeformKey = "----:com.apple.iTunes:TITLE"
            let ilst =
                makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Native Title".utf8)))
                + makeFreeform(
                    mean: "com.apple.iTunes",
                    name: "TITLE",
                    dataAtoms: makeDataAtom(type: 1, locale: canadianFrench, payload: Data("Titre Libre".utf8))
                )
                + makeFreeform(
                    mean: "com.apple.iTunes",
                    name: "MusicBrainz Album Type",
                    dataAtoms: makeDataAtom(type: 1, locale: canadianFrench, payload: Data("album".utf8))
                )
                + makeFreeform(
                    mean: "com.apple.iTunes",
                    name: "ProvenanceNote",
                    dataAtoms: makeDataAtom(type: 1, locale: canadianFrench, payload: Data("Keep Note".utf8))
                )
            try ContractMP4Seed.seedRawILST(ilst, to: url)
            let beforeBytes = try ContractFixture.bytes(url)
            let version = try TagLibMetadataManager.fileVersion(at: url)

            // Deleting TITLE while shadowed freeform exists must fail closed and roll back companion plID.
            do {
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(
                        properties: [StructuredPropertyEntry(key: "TITLE", values: [])],
                        mp4Atoms: [StructuredMP4Atom(key: "plID", type: "longLong", value: "6829122413")]
                    ),
                    to: url,
                    includeProperties: true,
                    expectedVersion: version
                )
                Issue.record("Structured property deletion of shadowed TITLE must fail closed without committing plID.")
            } catch TagLibManagerError.verificationFailed {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)

            // Editing ProvenanceNote via uppercase PROVENANCENOTE and RELEASETYPE via canonical key
            // updates existing freeforms in place without creating duplicates.
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                StructuredMetadata(properties: [
                    StructuredPropertyEntry(key: "PROVENANCENOTE", values: ["Edited Note"]),
                    StructuredPropertyEntry(key: "RELEASETYPE", values: ["single"]),
                ]),
                to: url,
                includeProperties: true,
                expectedVersion: version
            )
            let edited = try ContractMP4Oracle.read(url)
            #expect(try edited.text(provenanceKey) == "Edited Note")
            #expect(edited.items[provenanceUpperKey] == nil)
            #expect(try edited.text(mbTypeKey) == "single")
            #expect(edited.items["----:com.apple.iTunes:RELEASETYPE"] == nil)
            let titleHeaders = try readDataHeaders(for: titleFreeformKey, from: edited)
            try #require(titleHeaders.count == 1)
            #expect(titleHeaders[0].locale == canadianFrench)

            // Combined properties + mp4Atoms: edit native TITLE and shadowed freeform independently,
            // and remove ProvenanceNote + RELEASETYPE cleanly.
            let v2 = try TagLibMetadataManager.fileVersion(at: url)
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                StructuredMetadata(
                    properties: [
                        StructuredPropertyEntry(key: "TITLE", values: ["Updated Native"]),
                        StructuredPropertyEntry(key: "PROVENANCENOTE", values: []),
                        StructuredPropertyEntry(key: "RELEASETYPE", values: []),
                    ],
                    mp4Atoms: [
                        StructuredMP4Atom(key: titleFreeformKey, type: "stringList", values: ["Updated Freeform"]),
                    ]
                ),
                to: url,
                includeProperties: true,
                expectedVersion: v2
            )
            let combined = try ContractMP4Oracle.read(url)
            #expect(try combined.text("©nam") == "Updated Native")
            #expect(try combined.text(titleFreeformKey) == "Updated Freeform")
            #expect(combined.items[provenanceKey] == nil)
            #expect(combined.items[provenanceUpperKey] == nil)
            #expect(combined.items[mbTypeKey] == nil)
        }
    }

    @Test func rawReplaceAndMP4WritesPreserveCaseCollisionsAndBinaryFreeforms() throws {
        func be32(_ value: UInt32) -> Data {
            Data([
                UInt8((value >> 24) & 0xFF),
                UInt8((value >> 16) & 0xFF),
                UInt8((value >> 8) & 0xFF),
                UInt8(value & 0xFF),
            ])
        }
        func makeAtom(_ fourCC: String, _ payload: Data) -> Data {
            let typeBytes = fourCC.data(using: .isoLatin1)!
            return be32(UInt32(payload.count + 8)) + typeBytes + payload
        }
        func makeDataAtom(type: UInt32, locale: UInt32, payload: Data) -> Data {
            makeAtom("data", be32(type) + be32(locale) + payload)
        }
        func makeFreeform(mean: String, name: String, dataAtoms: Data) -> Data {
            let body = makeAtom("mean", be32(0) + Data(mean.utf8))
                + makeAtom("name", be32(0) + Data(name.utf8))
                + dataAtoms
            return makeAtom("----", body)
        }
        func readILSTOrder(at url: URL) throws -> [String] {
            let data = try ContractFixture.bytes(url)
            let top = try ContractMP4Oracle.atoms(data, 0..<data.count)
            guard let moov = top.first(where: { $0.type == "moov" }),
                  let udta = try ContractMP4Oracle.atoms(data, moov.payload).first(where: { $0.type == "udta" }),
                  let meta = try ContractMP4Oracle.atoms(data, udta.payload).first(where: { $0.type == "meta" }),
                  let ilst = try ContractMP4Oracle.atoms(data, (meta.payload.lowerBound + 4)..<meta.payload.upperBound).first(where: { $0.type == "ilst" }) else {
                return []
            }
            var keys: [String] = []
            for item in try ContractMP4Oracle.atoms(data, ilst.payload) {
                var key = item.type
                if key == "----" {
                    let fields = try ContractMP4Oracle.atoms(data, item.payload)
                    guard let meanField = fields.first(where: { $0.type == "mean" }),
                          let nameField = fields.first(where: { $0.type == "name" }) else {
                        continue
                    }
                    let mean = String(data: data[(meanField.payload.lowerBound + 4)..<meanField.payload.upperBound], encoding: .utf8) ?? ""
                    let name = String(data: data[(nameField.payload.lowerBound + 4)..<nameField.payload.upperBound], encoding: .utf8) ?? ""
                    key += ":\(mean):\(name)"
                }
                keys.append(key)
            }
            return keys
        }
        func readDataHeaders(for key: String, from oracle: ContractMP4Oracle) throws -> [(type: UInt32, locale: UInt32, payload: Data)] {
            guard let rawAtoms = oracle.items[key], !rawAtoms.isEmpty else { return [] }
            var results: [(UInt32, UInt32, Data)] = []
            for rawAtom in rawAtoms {
                let outer = try ContractMP4Oracle.atoms(rawAtom, 0..<rawAtom.count)
                guard outer.count == 1 else { continue }
                let children = try ContractMP4Oracle.atoms(rawAtom, outer[0].payload)
                for child in children where child.type == "data" {
                    let bytes = Data(rawAtom[child.payload])
                    guard bytes.count >= 8 else { continue }
                    let typeFlags = (UInt32(bytes[0]) << 24) | (UInt32(bytes[1]) << 16) | (UInt32(bytes[2]) << 8) | UInt32(bytes[3])
                    let locale = (UInt32(bytes[4]) << 24) | (UInt32(bytes[5]) << 16) | (UInt32(bytes[6]) << 8) | UInt32(bytes[7])
                    results.append((typeFlags, locale, Data(bytes.dropFirst(8))))
                }
            }
            return results
        }

        let canadianFrench: UInt32 = 0x4341_1A41
        let usEnglish: UInt32 = 0x5553_0000
        let upperKey = "----:com.apple.iTunes:PROVENANCENOTE"
        let mixedKey = "----:com.apple.iTunes:ProvenanceNote"
        let binKey = "----:com.apple.iTunes:BINTAG"
        let binPayload = Data([0xDE, 0xAD, 0xBE, 0xEF])

        // 1. Case-colliding PROVENANCENOTE + ProvenanceNote with distinct text:
        //    unchanged replay and ALBUM-only edits through both multi-value and scalar .replace
        //    must preserve both atoms byte-for-byte and in original relative order.
        try ContractFixture.withCopy("m4a") { url in
            let ilst =
                makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Track".utf8)))
                + makeAtom("©alb", makeDataAtom(type: 1, locale: 0, payload: Data("Original Album".utf8)))
                + makeFreeform(
                    mean: "com.apple.iTunes",
                    name: "PROVENANCENOTE",
                    dataAtoms: makeDataAtom(type: 1, locale: canadianFrench, payload: Data("Upper Note".utf8))
                )
                + makeFreeform(
                    mean: "com.apple.iTunes",
                    name: "ProvenanceNote",
                    dataAtoms: makeDataAtom(type: 1, locale: usEnglish, payload: Data("Mixed Note".utf8))
                )
            try ContractMP4Seed.seedRawILST(ilst, to: url)
            let before = try ContractMP4Oracle.read(url)
            let beforeOrder = try readILSTOrder(at: url)
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            let replayed = Dictionary(uniqueKeysWithValues: snapshot.raw.properties.map { ($0.key, $0.values) })

            // Unchanged multi-value .replace replay.
            try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                replayed,
                to: url,
                mode: .replace,
                expectedVersion: snapshot.fileVersion
            )
            let afterReplay = try ContractMP4Oracle.read(url)
            #expect(afterReplay.items[upperKey] == before.items[upperKey])
            #expect(afterReplay.items[mixedKey] == before.items[mixedKey])
            #expect(try readILSTOrder(at: url) == beforeOrder)
            #expect(afterReplay.audio == before.audio)

            // ALBUM-only multi-value .replace.
            var albumMulti = replayed
            albumMulti["ALBUM"] = ["Multi Replace Album"]
            try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                albumMulti,
                to: url,
                mode: .replace
            )
            let afterMulti = try ContractMP4Oracle.read(url)
            #expect(try afterMulti.text("©alb") == "Multi Replace Album")
            #expect(afterMulti.items[upperKey] == before.items[upperKey])
            #expect(afterMulti.items[mixedKey] == before.items[mixedKey])
            #expect(try readILSTOrder(at: url) == beforeOrder)
            #expect(afterMulti.audio == before.audio)

            // ALBUM-only scalar .replace.
            var albumScalar = Dictionary(uniqueKeysWithValues: snapshot.raw.properties.map { ($0.key, $0.value) })
            albumScalar["ALBUM"] = "Scalar Replace Album"
            try TagLibMetadataManager.writeRawMetadataPropertyMapWithVerification(
                albumScalar,
                to: url,
                mode: .replace
            )
            let afterScalar = try ContractMP4Oracle.read(url)
            #expect(try afterScalar.text("©alb") == "Scalar Replace Album")
            #expect(afterScalar.items[upperKey] == before.items[upperKey])
            #expect(afterScalar.items[mixedKey] == before.items[mixedKey])
            #expect(try readILSTOrder(at: url) == beforeOrder)
            #expect(afterScalar.audio == before.audio)

            // Unrelated ALBUM edits across delta, structured, editor, typed, Basic, and low-level APIs.
            try TagLibMetadataManager.applyRawMetadataPatch(
                RawMetadataPatch(valuesToSet: ["ALBUM": ["Raw Delta Album"]]),
                to: url
            )
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                StructuredMetadata(properties: [StructuredPropertyEntry(key: "ALBUM", values: ["Structured Album"])]),
                to: url,
                includeProperties: true
            )
            let vEditor = try TagLibMetadataManager.fileVersion(at: url)
            try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                [.itunesAlbumID: .integer(6_829_122_413)],
                raw: RawMetadataPatch(valuesToSet: ["ALBUM": ["Editor Album"]]),
                to: url,
                expectedVersion: vEditor
            )
            try TagLibMetadataManager.updateBasicMetadata(at: url) { $0.album = "Basic Album" }
            let model = try TagLibMetadataExtractor.extractMetadata(from: url)
            model.album = "LowLevel Album"
            _ = try TagLibMetadataManager.writeTagMetadata(model, to: url)
            let afterUnrelated = try ContractMP4Oracle.read(url)
            #expect(try afterUnrelated.text("©alb") == "LowLevel Album")
            #expect(afterUnrelated.items[upperKey] == before.items[upperKey])
            #expect(afterUnrelated.items[mixedKey] == before.items[mixedKey])
            #expect(afterUnrelated.audio == before.audio)

            // Ambiguous PropertyMap replacements or removals targeting the case-colliding key
            // must reject atomically without mutating the file.
            let guardedBytes = try ContractFixture.bytes(url)
            let guardedVersion = try TagLibMetadataManager.fileVersion(at: url)
            do {
                try TagLibMetadataManager.applyRawMetadataPatch(
                    RawMetadataPatch(valuesToSet: ["PROVENANCENOTE": ["Ambiguous"], "ALBUM": ["No"]]),
                    to: url,
                    expectedVersion: guardedVersion
                )
                Issue.record("Ambiguous raw set on case-colliding PROVENANCENOTE must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == guardedBytes)

            do {
                try TagLibMetadataManager.applyRawMetadataPatch(
                    RawMetadataPatch(removingKeys: ["PROVENANCENOTE"]),
                    to: url,
                    expectedVersion: guardedVersion
                )
                Issue.record("Ambiguous raw removal on case-colliding PROVENANCENOTE must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == guardedBytes)

            do {
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(properties: [StructuredPropertyEntry(key: "PROVENANCENOTE", values: ["Ambiguous"])]),
                    to: url,
                    includeProperties: true,
                    expectedVersion: guardedVersion
                )
                Issue.record("Ambiguous structured property set on case-colliding PROVENANCENOTE must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == guardedBytes)

            var changedReplace = replayed
            changedReplace["PROVENANCENOTE"] = ["Ambiguous"]
            do {
                try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                    changedReplace,
                    to: url,
                    mode: .replace,
                    expectedVersion: guardedVersion
                )
                Issue.record("Ambiguous .replace change on case-colliding PROVENANCENOTE must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == guardedBytes)

            var omittedReplace = replayed
            omittedReplace.removeValue(forKey: "PROVENANCENOTE")
            do {
                try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                    omittedReplace,
                    to: url,
                    mode: .replace,
                    expectedVersion: guardedVersion
                )
                Issue.record("Ambiguous .replace omission on case-colliding PROVENANCENOTE must reject.")
            } catch TagLibManagerError.unsupportedWritePolicy {}
            #expect(try ContractFixture.bytes(url) == guardedBytes)

            // Explicit structured mp4Atoms removal addresses one exact case-sensitive atom
            // while preserving its case-sibling byte-for-byte.
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                StructuredMetadata(mp4Atoms: [
                    StructuredMP4Atom(key: upperKey, type: "stringList", remove: true),
                ]),
                to: url,
                expectedVersion: guardedVersion
            )
            let afterTargetedDelete = try ContractMP4Oracle.read(url)
            #expect(afterTargetedDelete.items[upperKey] == nil)
            #expect(afterTargetedDelete.items[mixedKey] == before.items[mixedKey])
        }

        // 2. Binary type-0 BINTAG freeform (locale 0x43411A41, payload DE AD BE EF):
        //    unchanged replay and ALBUM-only edits must preserve the data atom byte-for-byte
        //    and leave the file writable for subsequent ordinary edits; deliberate replacement
        //    and explicit removal must succeed cleanly without leaving empty freeform shells.
        try ContractFixture.withCopy("m4a") { url in
            let ilst =
                makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Track".utf8)))
                + makeAtom("©alb", makeDataAtom(type: 1, locale: 0, payload: Data("Original Album".utf8)))
                + makeFreeform(
                    mean: "com.apple.iTunes",
                    name: "BINTAG",
                    dataAtoms: makeDataAtom(type: 0, locale: canadianFrench, payload: binPayload)
                )
            try ContractMP4Seed.seedRawILST(ilst, to: url)
            let before = try ContractMP4Oracle.read(url)
            let beforeOrder = try readILSTOrder(at: url)
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            let binEntry = try #require(snapshot.raw.properties.first { $0.key.uppercased() == "BINTAG" })
            #expect(binEntry.values.isEmpty)
            let replayed = Dictionary(uniqueKeysWithValues: snapshot.raw.properties.map { ($0.key, $0.values) })

            try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                replayed,
                to: url,
                mode: .replace,
                expectedVersion: snapshot.fileVersion
            )
            let afterReplay = try ContractMP4Oracle.read(url)
            #expect(afterReplay.items[binKey] == before.items[binKey])
            let headers = try readDataHeaders(for: binKey, from: afterReplay)
            try #require(headers.count == 1)
            #expect(headers[0].type == 0)
            #expect(headers[0].locale == canadianFrench)
            #expect(headers[0].payload == binPayload)
            #expect(try readILSTOrder(at: url) == beforeOrder)
            #expect(afterReplay.audio == before.audio)

            // ALBUM-only multi-value .replace, scalar .replace (replaying BINTAG: ""),
            // RawMetadataPatch, structured properties, Basic, and typed follow-up edits
            // must all succeed and preserve BINTAG byte-for-byte.
            var multiAlbum = replayed
            multiAlbum["ALBUM"] = ["Multi Binary Album"]
            try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                multiAlbum,
                to: url,
                mode: .replace
            )
            var scalarAlbum = Dictionary(uniqueKeysWithValues: snapshot.raw.properties.map { ($0.key, $0.value) })
            scalarAlbum["ALBUM"] = "Scalar Binary Album"
            try TagLibMetadataManager.writeRawMetadataPropertyMapWithVerification(
                scalarAlbum,
                to: url,
                mode: .replace
            )
            try TagLibMetadataManager.applyRawMetadataPatch(
                RawMetadataPatch(valuesToSet: ["ALBUM": ["Raw Binary Album"]]),
                to: url
            )
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                StructuredMetadata(properties: [StructuredPropertyEntry(key: "ALBUM", values: ["Structured Binary Album"])]),
                to: url,
                includeProperties: true
            )
            try TagLibMetadataManager.applyMetadataPatch(
                MetadataPatch(fields: [.album: .text("Follow-Up Album")]),
                to: url
            )
            let afterFollowUp = try ContractMP4Oracle.read(url)
            #expect(try afterFollowUp.text("©alb") == "Follow-Up Album")
            #expect(afterFollowUp.items[binKey] == before.items[binKey])
            #expect(try readILSTOrder(at: url) == beforeOrder)
            #expect(afterFollowUp.audio == before.audio)

            // Deliberate explicit removal via RawMetadataPatch removes BINTAG completely (no empty shell).
            try TagLibMetadataManager.applyRawMetadataPatch(
                RawMetadataPatch(removingKeys: ["BINTAG"]),
                to: url
            )
            let afterRawRemove = try ContractMP4Oracle.read(url)
            #expect(afterRawRemove.items[binKey] == nil)
            #expect(afterRawRemove.audio == before.audio)

            // Re-seed BINTAG and verify deliberate .replace omission and deliberate text replacement.
            try ContractMP4Seed.seedRawILST(ilst, to: url)
            try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                ["TITLE": ["Track"], "ALBUM": ["Replaced Without Bin"]],
                to: url,
                mode: .replace
            )
            let afterReplaceOmit = try ContractMP4Oracle.read(url)
            #expect(afterReplaceOmit.items[binKey] == nil)
            #expect(try afterReplaceOmit.text("©alb") == "Replaced Without Bin")

            try ContractMP4Seed.seedRawILST(ilst, to: url)
            var replaceWithText = replayed
            replaceWithText["BINTAG"] = ["Now UTF-8 Text"]
            try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                replaceWithText,
                to: url,
                mode: .replace
            )
            let afterReplaceText = try ContractMP4Oracle.read(url)
            let textHeaders = try readDataHeaders(for: binKey, from: afterReplaceText)
            try #require(textHeaders.count == 1)
            #expect(textHeaders[0].type == 1)
            #expect(textHeaders[0].payload == Data("Now UTF-8 Text".utf8))
        }
    }

    @Test func emptyEditorPatchEnforcesVersionAudioAndFileGuards() throws {
        try ContractFixture.withCopy("m4a") { url in
            let originalVersion = try TagLibMetadataManager.fileVersion(at: url)
            let originalBytes = try ContractFixture.bytes(url)

            // Valid empty patch succeeds without modifying bytes or file version.
            let result = try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                [:],
                to: url,
                expectedVersion: originalVersion
            )
            #expect(result.warnings.isEmpty)
            #expect(try ContractFixture.bytes(url) == originalBytes)
            #expect(try TagLibMetadataManager.fileVersion(at: url) == originalVersion)

            // Empty patch must still enforce expectedAudioContent.
            try ContractFixture.withCopy("flac") { flacURL in
                let baseline = try TagLibMetadataManager.readSnapshot(from: flacURL, includingAudioContent: true)
                let audioIdentity = try #require(baseline.audioContentIdentity)
                #expect(throws: MetadataAudioContentError.changed) {
                    try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                        [:],
                        to: url,
                        expectedVersion: originalVersion,
                        expectedAudioContent: audioIdentity
                    )
                }
            }

            // Empty patch must still reject a stale expectedVersion.
            try TagLibMetadataManager.applyMetadataPatch(MetadataPatch(fields: [.title: .text("Updated")]), to: url)
            let updatedBytes = try ContractFixture.bytes(url)
            do {
                try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                    [:],
                    to: url,
                    expectedVersion: originalVersion
                )
                Issue.record("An empty editor patch with a stale expectedVersion must be rejected.")
            } catch TagLibManagerError.fileChanged {}
            #expect(try ContractFixture.bytes(url) == updatedBytes)

            // Empty patch must reject a missing MP4 file.
            let missing = url.deletingLastPathComponent().appendingPathComponent("missing-editor-target.m4a")
            do {
                try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                    [:],
                    to: missing,
                    expectedVersion: originalVersion
                )
                Issue.record("An empty editor patch for a missing file must be rejected.")
            } catch TagLibManagerError.invalidFile {}
        }
    }

    @Test func preservesLegacyAdvisoryUntilAnExactNativeEdit() throws {
        try ContractFixture.withCopy("m4a") { url in
            let legacy = "----:com.apple.iTunes:ITUNESADVISORY"
            try ContractMP4Seed.seed([
                .init(key: "rtng", value: .integer(4, byteCount: 1)),
                .init(key: legacy, value: .text("1")),
            ], to: url)
            let before = try ContractMP4Oracle.read(url)
            #expect(try before.integer("rtng") == 4)
            #expect(try before.text(legacy) == "1")
            var snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(snapshot.editableMP4Fields.first { $0.field == .explicitContent }?.atom?.value == "4")
            try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                [:], raw: RawMetadataPatch(valuesToSet: ["ITUNESADVISORY": ["2"]]),
                to: url, expectedVersion: try #require(snapshot.fileVersion)
            )
            let rawOnly = try ContractMP4Oracle.read(url)
            #expect(rawOnly.items["rtng"] == before.items["rtng"])
            #expect(try rawOnly.text(legacy) == "2")
            snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                [.explicitContent: .integer(0)],
                raw: RawMetadataPatch(removingKeys: ["ITUNESADVISORY"]),
                to: url, expectedVersion: try #require(snapshot.fileVersion)
            )
            let edited = try ContractMP4Oracle.read(url)
            #expect(try edited.integer("rtng") == 0)
            #expect(edited.values["rtng"]?.first?.count == 1)
            #expect(edited.items[legacy] == nil)
        }
    }

    @Test(arguments: [false, true])
    func audioGuardRejectsUnsupportedMP4Layout(empty: Bool) throws {
        try ContractFixture.withCopy("m4a") { url in
            let baseline = try TagLibMetadataManager.readSnapshot(from: url, includingAudioContent: true)
            let identity = try #require(baseline.audioContentIdentity)
            // TagLib can read a file with a second, empty mdat. This layout
            // falls outside the single-media-box identity contract.
            let unsupported = try ContractFixture.bytes(url) + Data([0, 0, 0, 8]) + Data("mdat".utf8)
            try unsupported.write(to: url)
            let current = try TagLibMetadataManager.readSnapshot(from: url, includingAudioContent: true)
            let version = try #require(current.fileVersion)
            #expect(current.audioContentIdentity == nil)
            let fields: [MetadataFieldKey: MetadataPatchValue] = empty ? [:] : [.itunesAlbumID: .integer(1)]
            #expect(throws: MetadataAudioContentError.unavailable) {
                try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                    fields, to: url, expectedVersion: version, expectedAudioContent: identity
                )
            }
            #expect(try ContractFixture.bytes(url) == unsupported)
            #expect(try TagLibMetadataManager.fileVersion(at: url) == version)
        }
    }

    @Test func rejectsInvalidAndStaleChangesWithoutPartialWrites() throws {
        try ContractFixture.withCopy("m4a") { url in
            let version = try TagLibMetadataManager.fileVersion(at: url)
            let before = try ContractFixture.bytes(url)
            let raw = RawMetadataPatch(valuesToSet: ["TITLE": ["Must not save"]])
            let invalidEdits: [(MetadataFieldKey, Int, Int)] = [
                (.itunesAlbumID, -1, Int.max),
                (.itunesArtistID, Int(Int32.max) + 1, Int(Int32.max)),
                (.itunesGenreID, Int(Int32.max) + 1, Int(Int32.max)),
                (.itunesMediaType, 256, 255),
                (.itunesComposerID, -1, Int(Int32.max)),
                (.itunesCountryID, Int(Int32.max) + 1, Int(Int32.max)),
                (.explicitContent, -1, 2),
                (.explicitContent, 4, 2),
            ]
            for (field, value, maximum) in invalidEdits {
                #expect(throws: MetadataPatchValidationError.integerOutOfRange(
                    field: field, minimum: 0, maximum: maximum, actual: value
                )) {
                    try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                        [field: .integer(value)], raw: raw, to: url, expectedVersion: version
                    )
                }
                #expect(try ContractFixture.bytes(url) == before)
            }

            // Incompatible value kinds, unsupported fields, and empty text/values reject before staging.
            #expect(throws: MetadataPatchValidationError.incompatibleValue(
                field: .itunesAlbumID, expected: [.integer], actual: .text
            )) {
                try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                    [.itunesAlbumID: .text("123")], raw: raw, to: url, expectedVersion: version
                )
            }
            #expect(throws: MetadataPatchValidationError.incompatibleValue(
                field: .itunesHDVideo, expected: [.boolean], actual: .integer
            )) {
                try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                    [.itunesHDVideo: .integer(1)], raw: raw, to: url, expectedVersion: version
                )
            }
            #expect(throws: MetadataPatchValidationError.incompatibleValue(
                field: .publisher, expected: [.text], actual: .values
            )) {
                try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                    [.publisher: .values(["A", "B"])], raw: raw, to: url, expectedVersion: version
                )
            }
            #expect(throws: MetadataPatchValidationError.emptyText(location: MetadataFieldKey.publisher.rawValue)) {
                try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                    [.publisher: .text("   ")], raw: raw, to: url, expectedVersion: version
                )
            }
            #expect(throws: MetadataPatchValidationError.emptyValueList(location: MetadataFieldKey.director.rawValue)) {
                try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                    [.director: .values([])], raw: raw, to: url, expectedVersion: version
                )
            }
            for unsupportedField in [MetadataFieldKey.title, .rate] {
                #expect(throws: MetadataPatchValidationError.unsupportedFieldForFormat(
                    field: unsupportedField, format: "MP4 metadata editor"
                )) {
                    try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                        [unsupportedField: .text("No")], raw: raw, to: url, expectedVersion: version
                    )
                }
            }
            #expect(try ContractFixture.bytes(url) == before)

            do {
                try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                    [.itunesAlbumID: .integer(6_829_122_413)],
                    raw: RawMetadataPatch(valuesToSet: ["TRACKNUMBER": ["01/02"]]),
                    to: url, expectedVersion: version
                )
                Issue.record("A normalized raw value must fail exact verification.")
            } catch TagLibManagerError.verificationFailed(let mismatches) {
                #expect(mismatches.contains { $0.contains("TRACKNUMBER") })
            }
            #expect(try ContractFixture.bytes(url) == before)

            try ContractFixture.withCopy("flac") { flacURL in
                let baseline = try TagLibMetadataManager.readSnapshot(from: flacURL, includingAudioContent: true)
                let audioIdentity = try #require(baseline.audioContentIdentity)
                #expect(throws: MetadataAudioContentError.changed) {
                    try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                        [.itunesAlbumID: .integer(1)], raw: raw, to: url,
                        expectedVersion: version, expectedAudioContent: audioIdentity
                    )
                }
            }
            #expect(try ContractFixture.bytes(url) == before)

            try TagLibMetadataManager.applyMetadataPatch(MetadataPatch(fields: [.title: .text("New revision")]), to: url)
            let after = try ContractFixture.bytes(url)
            do {
                try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                    [.itunesAlbumID: .integer(1)], raw: raw, to: url, expectedVersion: version
                )
                Issue.record("A stale editor version must be rejected.")
            } catch TagLibManagerError.fileChanged {}
            #expect(try ContractFixture.bytes(url) == after)
        }
    }

    @Test func manualMP4SnapshotAndEditorFieldInitializer() throws {
        try ContractFixture.withCopy("m4a") { url in
            let basic = try TagLibMetadataManager.readMetadataResult(from: url)
            let albumAtom = StructuredMP4Atom(key: "plID", type: "longLong", value: "6829122413")
            let publisherAtom = StructuredMP4Atom(key: "©pub", type: "stringList", value: "Label", values: ["Label"])
            let row = MP4MetadataEditorField(field: .itunesAlbumID, atomKey: "plID", atom: albumAtom)
            #expect(row.field == .itunesAlbumID)
            #expect(row.atomKey == "plID")
            #expect(row.atom == albumAtom)

            let mp4Snapshot = MetadataSnapshot(
                basic: basic,
                raw: .empty,
                structured: StructuredMetadata(mp4Atoms: [albumAtom, publisherAtom])
            )
            let rows = Dictionary(uniqueKeysWithValues: mp4Snapshot.editableMP4Fields.map { ($0.field, $0) })
            #expect(rows.count == 15)
            #expect(rows[.itunesAlbumID] == row)
            #expect(rows[.publisher]?.atom == publisherAtom)
            #expect(rows[.itunesGenreID]?.atomKey == "geID")
            #expect(rows[.itunesGenreID]?.atom == nil)

            let emptySnapshot = MetadataSnapshot(
                basic: basic,
                raw: .empty,
                structured: StructuredMetadata()
            )
            #expect(emptySnapshot.editableMP4Fields.isEmpty)
        }
    }

    @Test func mp4FreeformMappingFamiliesPreserveSeparateKeysAndRejectCollisions() throws {
        func be32(_ value: UInt32) -> Data {
            Data([
                UInt8((value >> 24) & 0xFF),
                UInt8((value >> 16) & 0xFF),
                UInt8((value >> 8) & 0xFF),
                UInt8(value & 0xFF),
            ])
        }
        func makeAtom(_ fourCC: String, _ payload: Data) -> Data {
            let typeBytes = fourCC.data(using: .isoLatin1)!
            return be32(UInt32(payload.count + 8)) + typeBytes + payload
        }
        func makeDataAtom(type: UInt32, locale: UInt32, payload: Data) -> Data {
            makeAtom("data", be32(type) + be32(locale) + payload)
        }
        func makeFreeform(mean: String, name: String, dataAtoms: Data) -> Data {
            let body = makeAtom("mean", be32(0) + Data(mean.utf8))
                + makeAtom("name", be32(0) + Data(name.utf8))
                + dataAtoms
            return makeAtom("----", body)
        }
        func readILSTOrder(at url: URL) throws -> [String] {
            let data = try ContractFixture.bytes(url)
            let top = try ContractMP4Oracle.atoms(data, 0..<data.count)
            guard let moov = top.first(where: { $0.type == "moov" }),
                  let udta = try ContractMP4Oracle.atoms(data, moov.payload).first(where: { $0.type == "udta" }),
                  let meta = try ContractMP4Oracle.atoms(data, udta.payload).first(where: { $0.type == "meta" }),
                  let ilst = try ContractMP4Oracle.atoms(data, (meta.payload.lowerBound + 4)..<meta.payload.upperBound).first(where: { $0.type == "ilst" }) else {
                return []
            }
            var keys: [String] = []
            for item in try ContractMP4Oracle.atoms(data, ilst.payload) {
                var key = item.type
                if key == "----" {
                    let fields = try ContractMP4Oracle.atoms(data, item.payload)
                    guard let meanField = fields.first(where: { $0.type == "mean" }),
                          let nameField = fields.first(where: { $0.type == "name" }) else {
                        continue
                    }
                    let mean = String(data: data[(meanField.payload.lowerBound + 4)..<meanField.payload.upperBound], encoding: .utf8) ?? ""
                    let name = String(data: data[(nameField.payload.lowerBound + 4)..<nameField.payload.upperBound], encoding: .utf8) ?? ""
                    key += ":\(mean):\(name)"
                }
                keys.append(key)
            }
            return keys
        }
        func propMap(_ snapshot: MetadataSnapshot) -> [String: [String]] {
            Dictionary(uniqueKeysWithValues: snapshot.raw.properties.map { ($0.key.uppercased(), $0.values) })
        }

        let canadianFrench: UInt32 = 0x4341_1A41
        let usEnglish: UInt32 = 0x5553_0000

        // 1. Separate visible PropertyMap keys across TagLib MusicBrainz and
        //    semantic-alias freeform families: removing or editing one visible
        //    key (alone or alongside plID) must affect ONLY that exact freeform
        //    and preserve the untouched sibling byte-for-byte in original order.
        struct SeparatePair {
            let nameA: String
            let propA: String
            let valueA: String
            let updatedA: String
            let nameB: String
            let propB: String
            let valueB: String
            let exerciseAllSurfaces: Bool
        }
        let separatePairs: [SeparatePair] = [
            .init(nameA: "MusicBrainz Album Type", propA: "RELEASETYPE", valueA: "album", updatedA: "single",
                  nameB: "MUSICBRAINZ ALBUM TYPE", propB: "MUSICBRAINZ ALBUM TYPE", valueB: "custom-type", exerciseAllSurfaces: true),
            .init(nameA: "MusicBrainz Artist Id", propA: "MUSICBRAINZ_ARTISTID", valueA: "artist-1", updatedA: "artist-2",
                  nameB: "MUSICBRAINZ ARTIST ID", propB: "MUSICBRAINZ ARTIST ID", valueB: "custom-artist", exerciseAllSurfaces: true),
            .init(nameA: "MusicBrainz Album Id", propA: "MUSICBRAINZ_ALBUMID", valueA: "album-1", updatedA: "album-2",
                  nameB: "MUSICBRAINZ ALBUM ID", propB: "MUSICBRAINZ ALBUM ID", valueB: "custom-album", exerciseAllSurfaces: true),
            .init(nameA: "MusicBrainz Track Id", propA: "MUSICBRAINZ_TRACKID", valueA: "track-1", updatedA: "track-2",
                  nameB: "MUSICBRAINZ TRACK ID", propB: "MUSICBRAINZ TRACK ID", valueB: "custom-track", exerciseAllSurfaces: false),
            .init(nameA: "MusicBrainz Album Artist Id", propA: "MUSICBRAINZ_ALBUMARTISTID", valueA: "aa-1", updatedA: "aa-2",
                  nameB: "MUSICBRAINZ ALBUM ARTIST ID", propB: "MUSICBRAINZ ALBUM ARTIST ID", valueB: "custom-aa", exerciseAllSurfaces: false),
            .init(nameA: "MusicBrainz Album Status", propA: "RELEASESTATUS", valueA: "official", updatedA: "promotion",
                  nameB: "MUSICBRAINZ ALBUM STATUS", propB: "MUSICBRAINZ ALBUM STATUS", valueB: "custom-status", exerciseAllSurfaces: false),
            .init(nameA: "MusicBrainz Album Release Country", propA: "RELEASECOUNTRY", valueA: "US", updatedA: "CA",
                  nameB: "MUSICBRAINZ ALBUM RELEASE COUNTRY", propB: "MUSICBRAINZ ALBUM RELEASE COUNTRY", valueB: "custom-country", exerciseAllSurfaces: false),
            .init(nameA: "MusicBrainz Release Group Id", propA: "MUSICBRAINZ_RELEASEGROUPID", valueA: "rg-1", updatedA: "rg-2",
                  nameB: "MUSICBRAINZ RELEASE GROUP ID", propB: "MUSICBRAINZ RELEASE GROUP ID", valueB: "custom-rg", exerciseAllSurfaces: false),
            .init(nameA: "MusicBrainz Release Track Id", propA: "MUSICBRAINZ_RELEASETRACKID", valueA: "rt-1", updatedA: "rt-2",
                  nameB: "MUSICBRAINZ RELEASE TRACK ID", propB: "MUSICBRAINZ RELEASE TRACK ID", valueB: "custom-rt", exerciseAllSurfaces: false),
            .init(nameA: "MusicBrainz Work Id", propA: "MUSICBRAINZ_WORKID", valueA: "work-1", updatedA: "work-2",
                  nameB: "MUSICBRAINZ WORK ID", propB: "MUSICBRAINZ WORK ID", valueB: "custom-work", exerciseAllSurfaces: false),
            .init(nameA: "BARCODE", propA: "BARCODE", valueA: "012345678905", updatedA: "999999999999",
                  nameB: "UPC", propB: "UPC", valueB: "legacy-upc", exerciseAllSurfaces: true),
            .init(nameA: "CATALOGNUMBER", propA: "CATALOGNUMBER", valueA: "CAT-01", updatedA: "CAT-02",
                  nameB: "CATALOG", propB: "CATALOG", valueB: "legacy-cat", exerciseAllSurfaces: false),
            .init(nameA: "MEDIA", propA: "MEDIA", valueA: "CD", updatedA: "Digital",
                  nameB: "MEDIATYPE", propB: "MEDIATYPE", valueB: "legacy-media", exerciseAllSurfaces: false),
            .init(nameA: "INITIALKEY", propA: "INITIALKEY", valueA: "Am", updatedA: "Cm",
                  nameB: "KEY", propB: "KEY", valueB: "legacy-key", exerciseAllSurfaces: false),
            .init(nameA: "ORIGINALDATE", propA: "ORIGINALDATE", valueA: "1999", updatedA: "2000",
                  nameB: "ORIGINAL YEAR", propB: "ORIGINAL YEAR", valueB: "1998", exerciseAllSurfaces: false),
            .init(nameA: "Acoustid Id", propA: "ACOUSTID ID", valueA: "ac-1", updatedA: "ac-2",
                  nameB: "ACOUSTID_ID", propB: "ACOUSTID_ID", valueB: "legacy-ac", exerciseAllSurfaces: false),
        ]

        for pair in separatePairs {
            let keyA = "----:com.apple.iTunes:\(pair.nameA)"
            let keyB = "----:com.apple.iTunes:\(pair.nameB)"
            let seededILST =
                makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Separate Keys".utf8)))
                + makeFreeform(mean: "com.apple.iTunes", name: pair.nameA, dataAtoms: makeDataAtom(type: 1, locale: canadianFrench, payload: Data(pair.valueA.utf8)))
                + makeAtom("©alb", makeDataAtom(type: 1, locale: 0, payload: Data("Original Album".utf8)))
                + makeFreeform(mean: "com.apple.iTunes", name: pair.nameB, dataAtoms: makeDataAtom(type: 1, locale: usEnglish, payload: Data(pair.valueB.utf8)))

            // 1a. Structured includeProperties: true removing ONLY propA + setting plID.
            try ContractFixture.withCopy("m4a") { url in
                try ContractMP4Seed.seedRawILST(seededILST, to: url)
                let beforeOracle = try ContractMP4Oracle.read(url)
                let beforeSnap = try TagLibMetadataManager.readSnapshot(from: url)
                let beforeProps = propMap(beforeSnap)
                #expect(beforeProps[pair.propA] == [pair.valueA])
                #expect(beforeProps[pair.propB] == [pair.valueB])

                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(
                        properties: [StructuredPropertyEntry(key: pair.propA, values: [])],
                        mp4Atoms: [StructuredMP4Atom(key: "plID", type: "longLong", value: "6829122413")]
                    ),
                    to: url,
                    includeProperties: true,
                    expectedVersion: beforeSnap.fileVersion
                )
                let afterOracle = try ContractMP4Oracle.read(url)
                let afterProps = propMap(try TagLibMetadataManager.readSnapshot(from: url))
                #expect(afterOracle.items[keyA] == nil)
                #expect(afterOracle.items[keyB] == beforeOracle.items[keyB])
                #expect(try afterOracle.integer("plID") == 6_829_122_413)
                #expect(afterOracle.audio == beforeOracle.audio)
                #expect(afterProps[pair.propA] == nil)
                #expect(afterProps[pair.propB] == [pair.valueB])
                #expect(try readILSTOrder(at: url) == ["©nam", "©alb", keyB, "plID"])
            }

            guard pair.exerciseAllSurfaces else { continue }

            // 1b. Structured includeProperties: true setting ONLY propA + plID,
            //     and removing ONLY propB.
            try ContractFixture.withCopy("m4a") { url in
                try ContractMP4Seed.seedRawILST(seededILST, to: url)
                let beforeOracle = try ContractMP4Oracle.read(url)
                let v1 = try TagLibMetadataManager.fileVersion(at: url)

                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(
                        properties: [StructuredPropertyEntry(key: pair.propA, values: [pair.updatedA])],
                        mp4Atoms: [StructuredMP4Atom(key: "plID", type: "longLong", value: "6829122413")]
                    ),
                    to: url,
                    includeProperties: true,
                    expectedVersion: v1
                )
                let afterSet = try ContractMP4Oracle.read(url)
                #expect(try afterSet.text(keyA) == pair.updatedA)
                #expect(afterSet.items[keyB] == beforeOracle.items[keyB])
                #expect(try afterSet.integer("plID") == 6_829_122_413)
                #expect(try readILSTOrder(at: url) == ["©nam", keyA, "©alb", keyB, "plID"])

                let v2 = try TagLibMetadataManager.fileVersion(at: url)
                let oracleBeforeRemoveB = try ContractMP4Oracle.read(url)
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(properties: [StructuredPropertyEntry(key: pair.propB, values: [])]),
                    to: url,
                    includeProperties: true,
                    expectedVersion: v2
                )
                let afterRemoveB = try ContractMP4Oracle.read(url)
                #expect(afterRemoveB.items[keyA] == oracleBeforeRemoveB.items[keyA])
                #expect(afterRemoveB.items[keyB] == nil)
                #expect(afterRemoveB.audio == beforeOracle.audio)
            }

            // 1c. RawMetadataPatch, raw .merge, MP4 editor raw, and whole-map .replace.
            for surface in ["rawDelta", "rawMerge", "editor", "rawReplace"] {
                try ContractFixture.withCopy("m4a") { url in
                    try ContractMP4Seed.seedRawILST(seededILST, to: url)
                    let beforeOracle = try ContractMP4Oracle.read(url)
                    let snap = try TagLibMetadataManager.readSnapshot(from: url)
                    let version = try #require(snap.fileVersion)

                    switch surface {
                    case "rawDelta":
                        try TagLibMetadataManager.applyRawMetadataPatch(
                            RawMetadataPatch(removingKeys: [pair.propA]),
                            to: url,
                            expectedVersion: version
                        )
                    case "rawMerge":
                        try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                            [pair.propA: []],
                            to: url,
                            mode: .merge,
                            expectedVersion: version
                        )
                    case "editor":
                        try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                            [.itunesAlbumID: .integer(6_829_122_413)],
                            raw: RawMetadataPatch(removingKeys: [pair.propA]),
                            to: url,
                            expectedVersion: version
                        )
                    default:
                        var full = Dictionary(uniqueKeysWithValues: snap.raw.properties.map { ($0.key, $0.values) })
                        // Unchanged replay first (must succeed deterministically without alias folding).
                        try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                            full,
                            to: url,
                            mode: .replace,
                            expectedVersion: version
                        )
                        let replayedOracle = try ContractMP4Oracle.read(url)
                        #expect(replayedOracle.items[keyA] == beforeOracle.items[keyA])
                        #expect(replayedOracle.items[keyB] == beforeOracle.items[keyB])
                        #expect(try readILSTOrder(at: url) == ["©nam", keyA, "©alb", keyB])

                        full.removeValue(forKey: pair.propA)
                        try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                            full,
                            to: url,
                            mode: .replace,
                            expectedVersion: try TagLibMetadataManager.fileVersion(at: url)
                        )
                    }
                    let afterOracle = try ContractMP4Oracle.read(url)
                    let afterProps = propMap(try TagLibMetadataManager.readSnapshot(from: url))
                    #expect(afterOracle.items[keyA] == nil)
                    #expect(afterOracle.items[keyB] == beforeOracle.items[keyB])
                    #expect(afterOracle.audio == beforeOracle.audio)
                    #expect(afterProps[pair.propA] == nil)
                    #expect(afterProps[pair.propB] == [pair.valueB])
                }
            }
        }

        // 2. Physical aliases projecting to ONE visible PropertyMap key
        //    (e.g. MusicBrainz Album Type + RELEASETYPE -> RELEASETYPE):
        //    - Unrelated edits & unchanged replay preserve both byte-for-byte in order.
        //    - Any PropertyMap set/remove (alone or with plID) rejects atomically.
        //    - Explicit StructuredMetadata.mp4Atoms removes only the named atom.
        let sharedProjectionPairs: [(canonicalName: String, aliasName: String, propKey: String)] = [
            ("MusicBrainz Album Type", "RELEASETYPE", "RELEASETYPE"),
            ("MusicBrainz Artist Id", "MUSICBRAINZ_ARTISTID", "MUSICBRAINZ_ARTISTID"),
            ("MusicBrainz Album Id", "MUSICBRAINZ_ALBUMID", "MUSICBRAINZ_ALBUMID"),
        ]
        for pair in sharedProjectionPairs {
            let canonKey = "----:com.apple.iTunes:\(pair.canonicalName)"
            let aliasKey = "----:com.apple.iTunes:\(pair.aliasName)"
            let collisionILST =
                makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Shared Projection".utf8)))
                + makeFreeform(mean: "com.apple.iTunes", name: pair.canonicalName, dataAtoms: makeDataAtom(type: 1, locale: canadianFrench, payload: Data("Primary".utf8)))
                + makeAtom("©alb", makeDataAtom(type: 1, locale: 0, payload: Data("Album Before".utf8)))
                + makeFreeform(mean: "com.apple.iTunes", name: pair.aliasName, dataAtoms: makeDataAtom(type: 1, locale: usEnglish, payload: Data("Secondary".utf8)))

            try ContractFixture.withCopy("m4a") { url in
                try ContractMP4Seed.seedRawILST(collisionILST, to: url)
                let beforeOracle = try ContractMP4Oracle.read(url)
                let snap = try TagLibMetadataManager.readSnapshot(from: url)

                // Unrelated edit via structured (ALBUM + plID) preserves both byte-for-byte in order.
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(
                        properties: [StructuredPropertyEntry(key: "ALBUM", values: ["Album After"])],
                        mp4Atoms: [StructuredMP4Atom(key: "plID", type: "longLong", value: "6829122413")]
                    ),
                    to: url,
                    includeProperties: true,
                    expectedVersion: snap.fileVersion
                )
                let afterUnrelated = try ContractMP4Oracle.read(url)
                #expect(afterUnrelated.items[canonKey] == beforeOracle.items[canonKey])
                #expect(afterUnrelated.items[aliasKey] == beforeOracle.items[aliasKey])
                #expect(try readILSTOrder(at: url) == ["©nam", canonKey, "©alb", aliasKey, "plID"])

                // Unrelated edit via whole-map .replace preserves both byte-for-byte in order.
                let snap2 = try TagLibMetadataManager.readSnapshot(from: url)
                var replaceProps = Dictionary(uniqueKeysWithValues: snap2.raw.properties.map { ($0.key, $0.values) })
                replaceProps["ALBUM"] = ["Album Replace"]
                try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                    replaceProps,
                    to: url,
                    mode: .replace,
                    expectedVersion: snap2.fileVersion
                )
                let afterReplaceUnrelated = try ContractMP4Oracle.read(url)
                #expect(afterReplaceUnrelated.items[canonKey] == beforeOracle.items[canonKey])
                #expect(afterReplaceUnrelated.items[aliasKey] == beforeOracle.items[aliasKey])
                #expect(try readILSTOrder(at: url) == ["©nam", canonKey, "©alb", aliasKey, "plID"])

                // Ambiguous PropertyMap set AND remove MUST reject across all surfaces without committing plID.
                let guardedBytes = try ContractFixture.bytes(url)
                let guardedVersion = try TagLibMetadataManager.fileVersion(at: url)

                do {
                    try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                        StructuredMetadata(
                            properties: [StructuredPropertyEntry(key: pair.propKey, values: [])],
                            mp4Atoms: [StructuredMP4Atom(key: "plID", type: "longLong", value: "999")]
                        ),
                        to: url,
                        includeProperties: true,
                        expectedVersion: guardedVersion
                    )
                    Issue.record("Ambiguous structured removal on \(pair.propKey) must reject.")
                } catch TagLibManagerError.unsupportedWritePolicy {}
                #expect(try ContractFixture.bytes(url) == guardedBytes)

                do {
                    try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                        StructuredMetadata(
                            properties: [StructuredPropertyEntry(key: pair.propKey, values: ["Ambiguous"])],
                            mp4Atoms: [StructuredMP4Atom(key: "plID", type: "longLong", value: "999")]
                        ),
                        to: url,
                        includeProperties: true,
                        expectedVersion: guardedVersion
                    )
                    Issue.record("Ambiguous structured set on \(pair.propKey) must reject.")
                } catch TagLibManagerError.unsupportedWritePolicy {}
                #expect(try ContractFixture.bytes(url) == guardedBytes)

                do {
                    try TagLibMetadataManager.applyRawMetadataPatch(
                        RawMetadataPatch(removingKeys: [pair.propKey]),
                        to: url,
                        expectedVersion: guardedVersion
                    )
                    Issue.record("Ambiguous raw removal on \(pair.propKey) must reject.")
                } catch TagLibManagerError.unsupportedWritePolicy {}
                #expect(try ContractFixture.bytes(url) == guardedBytes)

                do {
                    try TagLibMetadataManager.applyRawMetadataPatch(
                        RawMetadataPatch(valuesToSet: [pair.propKey: ["Ambiguous"]]),
                        to: url,
                        expectedVersion: guardedVersion
                    )
                    Issue.record("Ambiguous raw set on \(pair.propKey) must reject.")
                } catch TagLibManagerError.unsupportedWritePolicy {}
                #expect(try ContractFixture.bytes(url) == guardedBytes)

                do {
                    try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                        [.itunesAlbumID: .integer(999)],
                        raw: RawMetadataPatch(removingKeys: [pair.propKey]),
                        to: url,
                        expectedVersion: guardedVersion
                    )
                    Issue.record("Ambiguous editor raw removal on \(pair.propKey) must reject.")
                } catch TagLibManagerError.unsupportedWritePolicy {}
                #expect(try ContractFixture.bytes(url) == guardedBytes)

                var removedReplace = replaceProps
                removedReplace.removeValue(forKey: pair.propKey)
                do {
                    try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                        removedReplace,
                        to: url,
                        mode: .replace,
                        expectedVersion: guardedVersion
                    )
                    Issue.record("Ambiguous replace removal on \(pair.propKey) must reject.")
                } catch TagLibManagerError.unsupportedWritePolicy {}
                #expect(try ContractFixture.bytes(url) == guardedBytes)

                // Explicit structured mp4Atoms removal deletes ONLY aliasKey and preserves canonKey verbatim.
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(mp4Atoms: [StructuredMP4Atom(key: aliasKey, type: "stringList", remove: true)]),
                    to: url,
                    expectedVersion: guardedVersion
                )
                let afterExplicit = try ContractMP4Oracle.read(url)
                #expect(afterExplicit.items[canonKey] == beforeOracle.items[canonKey])
                #expect(afterExplicit.items[aliasKey] == nil)
                #expect(afterExplicit.audio == beforeOracle.audio)
            }
        }

        // 3. Standalone legacy alias freeform (----:com.apple.iTunes:RELEASETYPE alone,
        //    without MusicBrainz Album Type): whole-map .replace and delta must preserve
        //    or update it in place without synthesizing a duplicate MusicBrainz Album Type.
        try ContractFixture.withCopy("m4a") { url in
            let legacyKey = "----:com.apple.iTunes:RELEASETYPE"
            let canonicalKey = "----:com.apple.iTunes:MusicBrainz Album Type"
            let legacyILST =
                makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Legacy Only".utf8)))
                + makeFreeform(mean: "com.apple.iTunes", name: "RELEASETYPE", dataAtoms: makeDataAtom(type: 1, locale: canadianFrench, payload: Data("legacy-ep".utf8)))
            try ContractMP4Seed.seedRawILST(legacyILST, to: url)
            let beforeOracle = try ContractMP4Oracle.read(url)
            let snap = try TagLibMetadataManager.readSnapshot(from: url)
            var props = Dictionary(uniqueKeysWithValues: snap.raw.properties.map { ($0.key, $0.values) })
            props["TITLE"] = ["Updated Title"]

            try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                props,
                to: url,
                mode: .replace,
                expectedVersion: snap.fileVersion
            )
            let afterUnrelatedReplace = try ContractMP4Oracle.read(url)
            #expect(afterUnrelatedReplace.items[legacyKey] == beforeOracle.items[legacyKey])
            #expect(afterUnrelatedReplace.items[canonicalKey] == nil)

            props["RELEASETYPE"] = ["updated-ep"]
            try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                props,
                to: url,
                mode: .replace,
                expectedVersion: try TagLibMetadataManager.fileVersion(at: url)
            )
            let afterEditedReplace = try ContractMP4Oracle.read(url)
            #expect(try afterEditedReplace.text(legacyKey) == "updated-ep")
            #expect(afterEditedReplace.items[canonicalKey] == nil)
        }

        // 4. Whole-map .replace omitting TITLE when ©nam and shadowed ----:com.apple.iTunes:TITLE
        //    coexist must fail closed and leave both atoms byte-for-byte intact.
        try ContractFixture.withCopy("m4a") { url in
            let shadowedILST =
                makeAtom("©nam", makeDataAtom(type: 1, locale: 0, payload: Data("Native Title".utf8)))
                + makeAtom("©alb", makeDataAtom(type: 1, locale: 0, payload: Data("Album".utf8)))
                + makeFreeform(mean: "com.apple.iTunes", name: "TITLE", dataAtoms: makeDataAtom(type: 1, locale: canadianFrench, payload: Data("Shadowed Title".utf8)))
            try ContractMP4Seed.seedRawILST(shadowedILST, to: url)
            let beforeBytes = try ContractFixture.bytes(url)
            let snap = try TagLibMetadataManager.readSnapshot(from: url)
            var withoutTitle = Dictionary(uniqueKeysWithValues: snap.raw.properties.map { ($0.key, $0.values) })
            withoutTitle.removeValue(forKey: "TITLE")

            do {
                try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                    withoutTitle,
                    to: url,
                    mode: .replace,
                    expectedVersion: snap.fileVersion
                )
                Issue.record("Whole-map .replace removing TITLE when a shadowed TITLE freeform exists must fail closed.")
            } catch TagLibManagerError.verificationFailed {}
            #expect(try ContractFixture.bytes(url) == beforeBytes)
        }
    }

    @Test func offersNativeRowsOnlyForMP4Files() throws {
        try ContractFixture.withCopy("flac") { url in
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(snapshot.editableMP4Fields.isEmpty)
            do {
                try TagLibMetadataManager.applyMP4MetadataEditorPatch(
                    [.itunesAlbumID: .integer(1)], to: url, expectedVersion: try #require(snapshot.fileVersion)
                )
                Issue.record("The MP4 editor operation requires an MP4 file.")
            } catch TagLibManagerError.unsupportedFormat {}
        }
    }
}
