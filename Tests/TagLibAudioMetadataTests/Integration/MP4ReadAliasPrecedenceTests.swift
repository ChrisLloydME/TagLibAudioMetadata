import Foundation
import Testing
import CTagLibBridge
import TagLibAudioMetadata

/// Regression coverage for F-01 native/freeform read precedence and the F-14
/// case-variant freeform reads. The bridge model and the Swift projection are
/// asserted separately so a defect in either layer stays attributable.
struct MP4ReadAliasPrecedenceTests {
    private static let freeformPrefix = "----:com.apple.iTunes:"

    @Test func emptyAliasListDoesNotHideAnAlternativeDate() throws {
        try withM4A { url in
            try seed([
                .init(key: Self.freeformPrefix + "ORIGINALDATE", type: "stringList", values: ["", ""]),
                .init(key: Self.freeformPrefix + "ORIGINAL YEAR", type: "stringList", values: ["1986"]),
            ], at: url)
            let before = try Data(contentsOf: url)
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(snapshot.basic.originalReleaseDate == "1986")
            #expect(snapshot.structured.mp4Atoms.first { $0.key == Self.freeformPrefix + "ORIGINALDATE" }?.values == ["", ""])
            #expect(try Data(contentsOf: url) == before)
        }
    }

    private func withM4A(_ body: (URL) throws -> Void) throws {
        try HardeningFixture.withCopy("m4a", name: "testAudioFile", body)
    }

    private func seed(_ atoms: [StructuredMP4Atom], at url: URL) throws {
        try TagLibMetadataManager.writeStructuredMetadataWithVerification(
            StructuredMetadata(mp4Atoms: atoms),
            to: url
        )
    }

    @Test func bridgeUsesCanonicalYearConductorAndStoreAtoms() throws {
        try withM4A { url in
            let cases: [(StructuredMP4Atom, String, String, KeyPath<TagLibAudioMetadata, String?>)] = [
                (.init(key: "©day", type: "stringList", values: ["2001"]), "YEAR", "2001", \.year),
                (.init(key: "©con", type: "stringList", values: ["Native conductor"]), "CONDUCTOR", "Native conductor", \.conductor),
                (.init(key: "atID", type: "uint", value: "1111"), "ITUNESARTISTID", "1111", \.itunesArtistId),
                (.init(key: "cnID", type: "longLong", value: "5222123456"), "ITUNESCATALOGID", "5222123456", \.itunesCatalogId),
                (.init(key: "geID", type: "uint", value: "3333"), "ITUNESGENREID", "3333", \.itunesGenreId),
                (.init(key: "stik", type: "byte", value: "1"), "ITUNESMEDIATYPE", "1", \.itunesMediaType),
                (.init(key: "purd", type: "stringList", values: ["2020-01-01"]), "ITUNESPURCHASEDATE", "2020-01-01", \.itunesPurchaseDate),
            ]
            let aliases = cases.map {
                StructuredMP4Atom(key: Self.freeformPrefix + $0.1, type: "stringList", values: ["999"])
            }
            try seed(cases.map(\.0) + aliases, at: url)
            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            for (_, _, expected, key) in cases {
                #expect(bridge[keyPath: key] == expected)
            }
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(aliases.allSatisfy { alias in
                snapshot.structured.mp4Atoms.contains { $0.key == alias.key && $0.values == ["999"] }
            })
        }
    }

    private func conflictingAtoms() -> [StructuredMP4Atom] {
        [
            .init(key: "rtng", type: "byte", value: "1"),
            .init(key: "\u{00A9}pub", type: "stringList", values: ["NativePub"]),
            .init(key: "plID", type: "longLong", value: "12345"),
            .init(key: "\u{00A9}grp", type: "stringList", values: ["NativeCG"]),
            .init(key: "\u{00A9}wrk", type: "stringList", values: ["NativeWork"]),
            .init(key: "\u{00A9}enc", type: "stringList", values: ["NativeEncoder"]),
            .init(key: "\u{00A9}too", type: "stringList", values: ["NativeSettings"]),
            .init(key: Self.freeformPrefix + "ITUNESADVISORY", type: "stringList", values: ["2"]),
            .init(key: Self.freeformPrefix + "LABEL", type: "stringList", values: ["FreeformPub"]),
            .init(key: Self.freeformPrefix + "ITUNESALBUMID", type: "stringList", values: ["99999"]),
            .init(key: Self.freeformPrefix + "CONTENTGROUP", type: "stringList", values: ["FreeformCG"]),
            .init(key: Self.freeformPrefix + "WORK", type: "stringList", values: ["FreeformWork"]),
            .init(key: Self.freeformPrefix + "ENCODEDBY", type: "stringList", values: ["FreeformEncoder"]),
            .init(key: Self.freeformPrefix + "ENCODERSETTINGS", type: "stringList", values: ["FreeformSettings"]),
            .init(key: Self.freeformPrefix + "UNRELATED", type: "stringList", values: ["Keep"]),
        ]
    }

    @Test func nativeValuesPrecedeConflictingAliasesInBridgeAndSwift() throws {
        try withM4A { url in
            try seed(conflictingAtoms(), at: url)

            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(bridge.explicitAdvisory == .explicit)
            #expect(bridge.explicitAdvisoryRawValue == nil)
            #expect(bridge.label == "NativePub")
            #expect(bridge.itunesAlbumId == "12345")
            #expect(bridge.contentGroup == "NativeCG")
            #expect(bridge.work == "NativeWork")
            #expect(bridge.encodedBy == "NativeEncoder")
            #expect(bridge.encoderSettings == "NativeSettings")

            let swift = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(swift.explicitAdvisory == .explicit)
            #expect(swift.explicitAdvisoryRawValue == nil)
            #expect(swift.publisher == "NativePub")
            #expect(swift.itunesAlbumID == "12345")
            #expect(swift.contentGroup == "NativeCG")
            #expect(swift.work == "NativeWork")
            #expect(swift.encodedBy == "NativeEncoder")
            #expect(swift.encoderSettings == "NativeSettings")

            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(snapshot.basic.explicitAdvisory == .explicit)
            #expect(snapshot.basic.publisher == "NativePub")
            #expect(snapshot.basic.itunesAlbumID == "12345")
            #expect(snapshot.basic.contentGroup == "NativeCG")

            let atoms = try TagLibMetadataManager.readStructuredMetadataResult(from: url).mp4Atoms
            #expect(atoms.first { $0.key == "rtng" }?.value == "1")
            #expect(atoms.first { $0.key == "\u{00A9}pub" }?.value == "NativePub")
            #expect(atoms.first { $0.key == "plID" }?.value == "12345")
            #expect(atoms.first { $0.key == "\u{00A9}grp" }?.value == "NativeCG")
            for alias in [
                "ITUNESADVISORY", "LABEL", "ITUNESALBUMID", "CONTENTGROUP",
                "WORK", "ENCODEDBY", "ENCODERSETTINGS", "UNRELATED",
            ] {
                #expect(atoms.contains { $0.key == Self.freeformPrefix + alias },
                        "The conflicting alias \(alias) must remain an exact untouched atom")
            }
        }
    }

    @Test func aliasOnlyCaseVariantsProjectFromBridgeAndSwift() throws {
        try withM4A { url in
            try seed([
                .init(key: Self.freeformPrefix + "itunesadvisory", type: "stringList", values: ["2"]),
                .init(key: Self.freeformPrefix + "Label", type: "stringList", values: ["AliasPub"]),
                .init(key: Self.freeformPrefix + "ItunesAlbumId", type: "stringList", values: ["777"]),
                .init(key: Self.freeformPrefix + "ContentGroup", type: "stringList", values: ["AliasCG"]),
            ], at: url)

            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(bridge.explicitAdvisory == .clean)
            #expect(bridge.label == "AliasPub")
            #expect(bridge.itunesAlbumId == "777")
            #expect(bridge.contentGroup == "AliasCG")

            let swift = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(swift.explicitAdvisory == .clean)
            #expect(swift.publisher == "AliasPub")
            #expect(swift.itunesAlbumID == "777")
            #expect(swift.contentGroup == "AliasCG")

            let atoms = try TagLibMetadataManager.readStructuredMetadataResult(from: url).mp4Atoms
            for exactKey in [
                "itunesadvisory", "Label", "ItunesAlbumId", "ContentGroup",
            ] {
                #expect(atoms.contains { $0.key == Self.freeformPrefix + exactKey },
                        "Structured reads must retain the exact alias key \(exactKey)")
                #expect(!atoms.contains { $0.key == Self.freeformPrefix + exactKey.uppercased() },
                        "Alias reads must not synthesize the canonical spelling \(exactKey.uppercased())")
            }
        }
    }

    @Test func unknownNativeAdvisoryStaysRawAndSuppressesKnownAlias() throws {
        try withM4A { url in
            try seed([
                .init(key: "rtng", type: "byte", value: "9"),
                .init(key: Self.freeformPrefix + "ITUNESADVISORY", type: "stringList", values: ["2"]),
            ], at: url)

            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(bridge.explicitAdvisory == .unspecified)
            #expect(bridge.explicitAdvisoryRawValue == "9")

            let swift = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(swift.explicitAdvisory == .unspecified)
            #expect(swift.explicitAdvisoryRawValue == "9")

            let atoms = try TagLibMetadataManager.readStructuredMetadataResult(from: url).mp4Atoms
            #expect(atoms.first { $0.key == "rtng" }?.value == "9")
            #expect(atoms.contains { $0.key == Self.freeformPrefix + "ITUNESADVISORY" })
        }
    }

    @Test func registeredAliasCaseConflictsResolveToTheExactRegisteredSpelling() throws {
        try withM4A { url in
            try seed([
                .init(key: Self.freeformPrefix + "LABEL", type: "stringList", values: ["CanonicalLabel"]),
                .init(key: Self.freeformPrefix + "Label", type: "stringList", values: ["VariantLabel"]),
                .init(key: Self.freeformPrefix + "PUBLISHER", type: "stringList", values: ["PublisherAlias"]),
                .init(key: Self.freeformPrefix + "ITUNESADVISORY", type: "stringList", values: ["1"]),
                .init(key: Self.freeformPrefix + "itunesadvisory", type: "stringList", values: ["2"]),
                .init(key: Self.freeformPrefix + "ITUNESALBUMID", type: "stringList", values: ["111"]),
                .init(key: Self.freeformPrefix + "ItunesAlbumId", type: "stringList", values: ["222"]),
                .init(key: Self.freeformPrefix + "CONTENTGROUP", type: "stringList", values: ["CanonicalCG"]),
                .init(key: Self.freeformPrefix + "ContentGroup", type: "stringList", values: ["VariantCG"]),
            ], at: url)

            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(bridge.explicitAdvisory == .explicit)
            #expect(bridge.label == "CanonicalLabel")
            #expect(bridge.itunesAlbumId == "111")
            #expect(bridge.contentGroup == "CanonicalCG")

            let swift = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(swift.explicitAdvisory == .explicit)
            #expect(swift.publisher == "CanonicalLabel")
            #expect(swift.itunesAlbumID == "111")
            #expect(swift.contentGroup == "CanonicalCG")

            let atoms = try TagLibMetadataManager.readStructuredMetadataResult(from: url).mp4Atoms
            #expect(atoms.filter { $0.freeformDescription?.caseInsensitiveCompare("LABEL") == .orderedSame }.count == 2)
        }
    }

    @Test func caseVariantFreeformReadsMatchInBridgeAndSwift() throws {
        try withM4A { url in
            try seed([
                .init(key: "\u{00A9}too", type: "stringList", remove: true),
                .init(key: Self.freeformPrefix + "Grouping", type: "stringList", values: ["CaseGroup"]),
                .init(key: Self.freeformPrefix + "Work", type: "stringList", values: ["CaseWork"]),
                .init(key: Self.freeformPrefix + "EncodedBy", type: "stringList", values: ["CaseEncoder"]),
                .init(key: Self.freeformPrefix + "EncoderSettings", type: "stringList", values: ["CaseSettings"]),
                .init(key: Self.freeformPrefix + "Media", type: "stringList", values: ["CaseMedia"]),
            ], at: url)

            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(bridge.grouping == "CaseGroup")
            #expect(bridge.work == "CaseWork")
            #expect(bridge.encodedBy == "CaseEncoder")
            #expect(bridge.encoderSettings == "CaseSettings")
            #expect(bridge.mediaType == "CaseMedia")

            let swift = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(swift.grouping == "CaseGroup")
            #expect(swift.work == "CaseWork")
            #expect(swift.encodedBy == "CaseEncoder")
            #expect(swift.encoderSettings == "CaseSettings")
            #expect(swift.mediaType == "CaseMedia")

            let structured = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            for exactKey in ["Grouping", "Work", "EncodedBy", "EncoderSettings", "Media"] {
                #expect(structured.mp4Atoms.contains { $0.key == Self.freeformPrefix + exactKey })
                #expect(!structured.mp4Atoms.contains { $0.key == Self.freeformPrefix + exactKey.uppercased() })
            }
        }
    }

    @Test func secondaryRegisteredAliasesFallBackWhenNativeOwnersAreAbsent() throws {
        try withM4A { url in
            try seed([
                .init(key: "\u{00A9}pub", type: "stringList", remove: true),
                .init(key: Self.freeformPrefix + "PUBLISHER", type: "stringList", values: ["PublisherOnly"]),
            ], at: url)
            #expect(try TagLibMetadataExtractor.extractMetadata(from: url).label == "PublisherOnly")
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).publisher == "PublisherOnly")
        }

        try withM4A { url in
            try seed([
                .init(key: "rtng", type: "byte", remove: true),
                .init(key: Self.freeformPrefix + "ADVISORY", type: "stringList", values: ["1"]),
            ], at: url)
            #expect(try TagLibMetadataExtractor.extractMetadata(from: url).explicitAdvisory == .explicit)
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).explicitAdvisory == .explicit)
        }

        try withM4A { url in
            try seed([
                .init(key: "\u{00A9}wrk", type: "stringList", remove: true),
                .init(key: Self.freeformPrefix + "WORK", type: "stringList", values: ["WorkOnly"]),
                .init(key: "\u{00A9}enc", type: "stringList", remove: true),
                .init(key: Self.freeformPrefix + "ENCODEDBY", type: "stringList", values: ["EncoderOnly"]),
                .init(key: "\u{00A9}too", type: "stringList", remove: true),
                .init(key: Self.freeformPrefix + "ENCODING", type: "stringList", values: ["SettingsOnly"]),
                .init(key: Self.freeformPrefix + "MEDIA", type: "stringList", values: ["MediaOnly"]),
            ], at: url)
            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(bridge.work == "WorkOnly")
            #expect(bridge.encodedBy == "EncoderOnly")
            #expect(bridge.encoderSettings == "SettingsOnly")
            #expect(bridge.mediaType == "MediaOnly")
            let swift = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(swift.work == "WorkOnly")
            #expect(swift.encodedBy == "EncoderOnly")
            #expect(swift.encoderSettings == "SettingsOnly")
            #expect(swift.mediaType == "MediaOnly")
        }
    }

    @Test func multiValueEncoderAliasKeepsEveryValue() throws {
        try withM4A { url in
            try seed([
                .init(key: "\u{00A9}too", type: "stringList", remove: true),
                .init(key: Self.freeformPrefix + "ENCODING", type: "stringList",
                      values: ["Settings", "second"]),
            ], at: url)

            #expect(try TagLibMetadataManager.readMetadataResult(from: url).encoderSettings
                == "Settings; second")
        }
    }

    @Test func nativeEncoderSettingsPrecedesMultiValueAlias() throws {
        try withM4A { url in
            try seed([
                .init(key: "\u{00A9}too", type: "stringList", values: ["NativeSettings"]),
                .init(key: Self.freeformPrefix + "ENCODING", type: "stringList",
                      values: ["AliasSettings", "second"]),
            ], at: url)

            #expect(try TagLibMetadataExtractor.extractMetadata(from: url).encoderSettings
                == "NativeSettings")
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).encoderSettings
                == "NativeSettings")
        }
    }

    @Test func nativeLyricsPrecedesFreeformLyricsAndPreservesBothAtoms() throws {
        try withM4A { url in
            try seed([
                .init(key: "\u{00A9}lyr", type: "stringList", values: ["Native verse"]),
                .init(key: Self.freeformPrefix + "LYRICS", type: "stringList", values: ["Freeform verse"]),
            ], at: url)

            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(bridge.lyrics == "Native verse")

            let swift = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(swift.lyrics == "Native verse")

            let atoms = try TagLibMetadataManager.readStructuredMetadataResult(from: url).mp4Atoms
            #expect(atoms.first { $0.key == "\u{00A9}lyr" }?.values == ["Native verse"])
            #expect(atoms.first { $0.key == Self.freeformPrefix + "LYRICS" }?.values == ["Freeform verse"])

            // An unrelated Basic edit must keep both the native ©lyr atom and the coexisting freeform.
            try TagLibMetadataManager.updateBasicMetadata(at: url) { $0.title = "Lyrics Coexistence" }
            let afterAtoms = try TagLibMetadataManager.readStructuredMetadataResult(from: url).mp4Atoms
            #expect(afterAtoms.first { $0.key == "\u{00A9}lyr" }?.values == ["Native verse"])
            #expect(afterAtoms.first { $0.key == Self.freeformPrefix + "LYRICS" }?.values == ["Freeform verse"])
            #expect(try TagLibMetadataExtractor.extractMetadata(from: url).lyrics == "Native verse")
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).lyrics == "Native verse")
        }
    }

    @Test func unrelatedBasicEditPreservesConflictingAtomsAndReads() throws {
        try withM4A { url in
            try seed(conflictingAtoms(), at: url)
            let before = try IndependentMP4Probe.read(url)

            try TagLibMetadataManager.updateBasicMetadata(at: url) {
                $0.title = "Unrelated Title"
            }

            let after = try IndependentMP4Probe.read(url)
            #expect(after.items.filter { $0.key != "\u{00A9}nam" }
                == before.items.filter { $0.key != "\u{00A9}nam" },
                "An unrelated Basic edit must not rewrite native owners or compatibility aliases")
            #expect(after.values.filter { $0.key != "\u{00A9}nam" }
                == before.values.filter { $0.key != "\u{00A9}nam" })
            #expect(after.audio == before.audio)

            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(bridge.explicitAdvisory == .explicit)
            #expect(bridge.label == "NativePub")
            #expect(bridge.itunesAlbumId == "12345")
            #expect(bridge.contentGroup == "NativeCG")

            let swift = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(swift.title == "Unrelated Title")
            #expect(swift.explicitAdvisory == .explicit)
            #expect(swift.publisher == "NativePub")
            #expect(swift.itunesAlbumID == "12345")
            #expect(swift.contentGroup == "NativeCG")
        }
    }
}
