import Foundation
import Testing
@testable import TagLibAudioMetadata
import CTagLibBridge

struct MPEGSecondaryAPEv2Tests {
    private static func stripAllTags(_ data: Data) throws -> Data {
        var bytes = data
        if bytes.prefix(3) == Data("ID3".utf8), bytes.count >= 10 {
            let size = bytes[6..<10].reduce(0) { ($0 << 7) | Int($1) }
            bytes = Data(bytes.dropFirst(10 + size))
        }
        if bytes.count >= 128, bytes.suffix(128).prefix(3) == Data("TAG".utf8) {
            bytes = Data(bytes.dropLast(128))
        }
        let ape = try HardeningFixture.apeState(bytes)
        return ape.audio
    }

    private static func apeTagBytes(_ items: [String: String]) throws -> Data {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("APEBuild-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let temp = directory.appendingPathComponent("tmp.bin")
        let encoded = items.mapValues {
            HardeningFixture.APEItem(flags: 0, value: Data($0.utf8))
        }
        try HardeningFixture.writeAPE(audio: Data(), items: encoded, to: temp)
        return try Data(contentsOf: temp)
    }

    private static func id3TextFrame(_ id: String, _ text: String) -> Data {
        HardeningFixture.frame(id, Data([3]) + Data(text.utf8))
    }

    private static func decodedTextFrame(_ frames: [String: [Data]], _ id: String) -> String? {
        guard let payload = frames[id]?.first, !payload.isEmpty else { return nil }
        return String(decoding: payload.dropFirst(), as: UTF8.self)
    }

    private static func withMPEGCopy(_ ext: String, _ body: (URL, Data) throws -> Void) throws {
        let name = ext == "mp2" ? "erase-layer2" : "testAudioFile"
        try HardeningFixture.withCopy(ext, name: name) { url in
            let rawAudio = try stripAllTags(try Data(contentsOf: url))
            try body(url, rawAudio)
        }
    }

    @Test(arguments: ["mp3", "mp2", "aac"], [false, true])
    func firstEditMigratesIndependentAPEDates(ext: String, withYear: Bool) throws {
        try Self.withMPEGCopy(ext) { url, audio in
            var fields = ["Title": "Legacy", "DATE": "2001-02-03"]
            if withYear { fields["YEAR"] = "1997" }
            let secondary = try Self.apeTagBytes(fields)
            try (audio + secondary).write(to: url)
            func checkDates() throws {
                let low = try TagLibMetadataExtractor.extractMetadata(from: url)
                let facade = try TagLibMetadataManager.readMetadataResult(from: url)
                #expect(low.year == fields["YEAR"])
                #expect(low.standaloneDate == fields["DATE"])
                #expect(facade.year == (fields["YEAR"] ?? ""))
                #expect(facade.date == fields["DATE"])
            }
            try checkDates()
            if ext == "mp2" {
                try TagLibMetadataManager.applyRawMetadataPatch(.init(valuesToSet: ["TITLE": ["Edited"]]), to: url)
            } else {
                try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.title: .text("Edited")]), to: url)
            }
            try checkDates()
            let bytes = try Data(contentsOf: url)
            let frames = try HardeningFixture.frames(bytes)
            #expect(Self.decodedTextFrame(frames, "TIT2") == "Edited")
            #expect(Self.decodedTextFrame(frames, "TDRC") == fields["YEAR"])
            #expect(Self.decodedTextFrame(frames, "TXXX") == "DATE\0" + fields["DATE"]!)
            #expect(bytes.suffix(audio.count + secondary.count) == audio + secondary)
        }
    }

    @Test(arguments: ["mp3", "mp2"])
    func canonicalID3v2WinsOverSecondaryAPEv2AndPreservesAPEBytes(ext: String) throws {
        try Self.withMPEGCopy(ext) { url, audio in
            let id3 = HardeningFixture.id3(
                Self.id3TextFrame("TIT2", "ID3 Title")
                    + Self.id3TextFrame("TPE2", "ID3 Album Artist")
                    + Self.id3TextFrame("TRCK", "2/10")
                    + Self.id3TextFrame("TBPM", "120")
                    + Self.id3TextFrame("TPUB", "ID3 Publisher")
                    + Self.id3TextFrame("TSRC", "USID30000001")
            )
            let ape = try Self.apeTagBytes([
                "Title": "APE Title",
                "Album Artist": "APE Album Artist",
                "Track": "09/99",
                "BPM": "180",
                "Label": "APE Label",
                "ISRC": "GBAPE9999999",
                "Barcode": "0123456789012",
                "Copyright": "APE Copyright",
            ])
            try (id3 + audio + ape).write(to: url)

            // Low-Level read must report canonical ID3v2 values and not bleed APE-only fields.
            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(bridge.title == "ID3 Title")
            #expect(bridge.albumArtist == "ID3 Album Artist")
            #expect(bridge.trackNumber == 2)
            #expect(bridge.totalTracks == 10)
            #expect(bridge.trackNumberText == "2/10")
            #expect(bridge.bpm == 120)
            #expect(bridge.label == "ID3 Publisher")
            #expect(bridge.isrc == "USID30000001")
            #expect(bridge.barcode == nil)
            #expect(bridge.copyright == nil)

            // Swift read must agree with canonical ID3v2 values.
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(snapshot.basic.title == "ID3 Title")
            #expect(snapshot.basic.albumArtist == "ID3 Album Artist")
            #expect(snapshot.basic.track == 2)
            #expect(snapshot.basic.trackTotal == 10)
            #expect(snapshot.basic.trackNumberText == "2/10")
            #expect(snapshot.basic.bpm == 120)
            #expect(snapshot.basic.publisher == "ID3 Publisher")
            #expect(snapshot.basic.isrc == "USID30000001")
            #expect(snapshot.basic.barcode == "")
            #expect(snapshot.basic.copyright == "")

            // Typed patch edits must pass verification and preserve secondary APEv2 bytes verbatim.
            try TagLibMetadataManager.applyMetadataPatch(
                MetadataPatch(fields: [
                    .albumArtist: .text("Updated ID3 AA"),
                    .track: .integer(4),
                    .trackTotal: .integer(12),
                    .bpm: .integer(128),
                    .publisher: .text("Updated ID3 Pub"),
                    .isrc: .text("USID30000002"),
                ]),
                to: url
            )
            let afterTypedData = try Data(contentsOf: url)
            #expect(afterTypedData.suffix(ape.count) == ape)
            #expect(try Self.stripAllTags(afterTypedData) == audio)
            let typedFrames = try HardeningFixture.frames(afterTypedData)
            #expect(Self.decodedTextFrame(typedFrames, "TPE2") == "Updated ID3 AA")
            #expect(Self.decodedTextFrame(typedFrames, "TRCK") == "4/12")
            #expect(Self.decodedTextFrame(typedFrames, "TBPM") == "128")
            #expect(Self.decodedTextFrame(typedFrames, "TPUB") == "Updated ID3 Pub")
            #expect(Self.decodedTextFrame(typedFrames, "TSRC") == "USID30000002")

            // Low-Level read-modify-write of an unrelated field must not write APEv2 values into ID3v2.
            let rmw = try TagLibMetadataExtractor.extractMetadata(from: url)
            rmw.title = "Edited Title"
            try TagLibMetadataExtractor.writeMetadata(rmw, to: url)

            let afterRMWData = try Data(contentsOf: url)
            #expect(afterRMWData.suffix(ape.count) == ape)
            #expect(try Self.stripAllTags(afterRMWData) == audio)
            let rmwFrames = try HardeningFixture.frames(afterRMWData)
            #expect(Self.decodedTextFrame(rmwFrames, "TIT2") == "Edited Title")
            #expect(Self.decodedTextFrame(rmwFrames, "TPE2") == "Updated ID3 AA")
            #expect(Self.decodedTextFrame(rmwFrames, "TRCK") == "4/12")
            #expect(Self.decodedTextFrame(rmwFrames, "TBPM") == "128")
            #expect(Self.decodedTextFrame(rmwFrames, "TPUB") == "Updated ID3 Pub")
            #expect(Self.decodedTextFrame(rmwFrames, "TSRC") == "USID30000002")
            #expect(rmwFrames["TCOP"] == nil)
            let afterRMWBasic = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(afterRMWBasic.title == "Edited Title")
            #expect(afterRMWBasic.albumArtist == "Updated ID3 AA")
            #expect(afterRMWBasic.track == 4)
            #expect(afterRMWBasic.trackTotal == 12)
            #expect(afterRMWBasic.trackNumberText == "4/12")
            #expect(afterRMWBasic.bpm == 128)
            #expect(afterRMWBasic.publisher == "Updated ID3 Pub")
            #expect(afterRMWBasic.isrc == "USID30000002")
        }
    }

    @Test(arguments: ["mp3", "mp2", "aac"])
    func firstAPEEditKeepsDistinctID3Owners(ext: String) throws {
        try Self.withMPEGCopy(ext) { url, audio in
            let secondary = try Self.apeTagBytes([
                "TITLE": "Original", "RELEASEDATE": "2000-01-02", "ORIGINALDATE": "1987-01-02",
                "ENCODEDBY": "Engineer", "ENCODING": "Encoder settings", "GROUPING": "Grouping",
                "WORK": "Work", "CONTENTGROUP": "Content group",
            ])
            func checkProjection(_ title: String) throws {
                let basic = try TagLibMetadataManager.readMetadataResult(from: url)
                #expect(basic.title == title)
                #expect(basic.releaseDate == "2000-01-02")
                #expect(basic.originalReleaseDate == "1987-01-02")
                #expect(basic.encodedBy == "Engineer")
                #expect(basic.encoderSettings == "Encoder settings")
                #expect(basic.grouping == "Grouping")
                #expect(basic.contentGroup == "Content group")
                #expect(basic.work == "Work")
            }
            try (audio + secondary).write(to: url)
            try checkProjection("Original")
            if ext == "mp2" {
                try TagLibMetadataManager.applyRawMetadataPatch(.init(valuesToSet: ["TITLE": ["Edited"]]), to: url)
            } else {
                try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.title: .text("Edited")]), to: url)
            }
            try checkProjection("Edited")
            let bytes = try Data(contentsOf: url)
            let frames = try HardeningFixture.frames(bytes)
            for (id, value) in [
                ("TDRL", "2000-01-02"), ("TDOR", "1987-01-02"), ("TENC", "Engineer"),
                ("TSSE", "Encoder settings"), ("GRP1", "Grouping"), ("TIT1", "Content group"),
                ("TXXX", "WORK\0Work"),
            ] {
                #expect(Self.decodedTextFrame(frames, id) == value)
            }
            #expect(bytes.suffix(audio.count + secondary.count) == audio + secondary)
        }
    }

    @Test(arguments: ["mp3", "mp2"])
    func numberingComponentsComeFromSameAuthoritativeID3v2Source(ext: String) throws {
        try Self.withMPEGCopy(ext) { url, audio in
            // ID3v2 TRCK has no leading zero and no total; APEv2 has "09/99" (higher preference score).
            let id3 = HardeningFixture.id3(
                Self.id3TextFrame("TIT2", "ID3 Title")
                    + Self.id3TextFrame("TRCK", "2")
                    + Self.id3TextFrame("TPOS", "1")
            )
            let ape = try Self.apeTagBytes([
                "Track": "09/99",
                "Disc": "03/08",
            ])
            try (id3 + audio + ape).write(to: url)

            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(bridge.trackNumber == 2)
            #expect(bridge.totalTracks == 0)
            #expect(bridge.trackNumberText == "2")
            #expect(bridge.discNumber == 1)
            #expect(bridge.totalDiscs == 0)
            #expect(bridge.discNumberText == "1")

            let basic = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(basic.track == 2)
            #expect(basic.trackTotal == 0)
            #expect(basic.trackNumberText == "2")
            #expect(basic.disc == 1)
            #expect(basic.discTotal == 0)
            #expect(basic.discNumberText == "1")
        }
    }

    @Test(arguments: ["mp3", "mp2"])
    func explicitDeletionKeepsAPEv2WhenID3RemainsAndRejectsEmptyingLastID3Frame(ext: String) throws {
        try Self.withMPEGCopy(ext) { url, audio in
            let id3 = HardeningFixture.id3(
                Self.id3TextFrame("TIT2", "Keep Title")
                    + Self.id3TextFrame("TPE2", "ID3 AA")
            )
            let ape = try Self.apeTagBytes([
                "Title": "APE Title",
                "Album Artist": "APE AA",
            ])
            try (id3 + audio + ape).write(to: url)

            // Deleting TPE2 while TIT2 remains in ID3v2 succeeds and preserves APEv2.
            try TagLibMetadataManager.applyMetadataPatch(
                MetadataPatch(fields: [.albumArtist: .remove]),
                to: url
            )
            let afterPartialDelete = try Data(contentsOf: url)
            #expect(afterPartialDelete.suffix(ape.count) == ape)
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).albumArtist == "")
            #expect(try TagLibMetadataExtractor.extractMetadata(from: url).albumArtist == nil)

            // Deleting the last remaining ID3v2 frame (TIT2) would expose APEv2; must reject before staging.
            let beforeLastDelete = try Data(contentsOf: url)
            final class StageFlag: @unchecked Sendable { var staged = false }
            let stageFlag = StageFlag()
            MetadataFileTransaction.$willStageForTesting.withValue({ _ in stageFlag.staged = true }) {
                #expect(throws: TagLibManagerError.self) {
                    try TagLibMetadataManager.applyMetadataPatch(
                        MetadataPatch(fields: [.title: .remove]),
                        to: url
                    )
                }
            }
            #expect(stageFlag.staged == false)
            #expect(try Data(contentsOf: url) == beforeLastDelete)

            // Verification-disabled structured removal of the last ID3v2 frame must also reject.
            #expect(throws: (any Error).self) {
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(id3v2Frames: [
                        .init(frameID: "TIT2", type: "text", values: []),
                    ]),
                    to: url,
                    verifyAfterWrite: false
                )
            }
            #expect(try Data(contentsOf: url) == beforeLastDelete)
        }
    }

    @Test(arguments: ["mp3", "mp2"])
    func apeOnlyMPEGReadsConsistentlyAndPromotesOnFirstWrite(ext: String) throws {
        try Self.withMPEGCopy(ext) { url, audio in
            let ape = try Self.apeTagBytes([
                "Title": "APE Only Title",
                "Album Artist": "APE Only AA",
                "Track": "03/12",
                "BPM": "124",
                "Label": "APE Only Label",
                "ISRC": "USAPE0000003",
            ])
            try (audio + ape).write(to: url)

            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(bridge.title == "APE Only Title")
            #expect(bridge.albumArtist == "APE Only AA")
            #expect(bridge.trackNumber == 3)
            #expect(bridge.totalTracks == 12)
            #expect(bridge.trackNumberText == "03/12")
            #expect(bridge.bpm == 124)
            #expect(bridge.label == "APE Only Label")
            #expect(bridge.isrc == "USAPE0000003")

            let basic = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(basic.title == "APE Only Title")
            #expect(basic.albumArtist == "APE Only AA")
            #expect(basic.track == 3)
            #expect(basic.trackTotal == 12)
            #expect(basic.trackNumberText == "03/12")
            #expect(basic.bpm == 124)
            #expect(basic.publisher == "APE Only Label")
            #expect(basic.isrc == "USAPE0000003")

            try TagLibMetadataManager.applyMetadataPatch(
                MetadataPatch(fields: [.title: .text("Promoted Title")]),
                to: url
            )
            let afterData = try Data(contentsOf: url)
            #expect(afterData.suffix(ape.count) == ape)
            #expect(try Self.stripAllTags(afterData) == audio)
            let frames = try HardeningFixture.frames(afterData)
            #expect(Self.decodedTextFrame(frames, "TIT2") == "Promoted Title")
            #expect(Self.decodedTextFrame(frames, "TPE2") == "APE Only AA")
            #expect(Self.decodedTextFrame(frames, "TPUB") == "APE Only Label")
            #expect(Self.decodedTextFrame(frames, "TSRC") == "USAPE0000003")
        }
    }
}
