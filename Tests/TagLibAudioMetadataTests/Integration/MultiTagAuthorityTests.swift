import Foundation
import Testing
import CTagLibBridge
@testable import TagLibAudioMetadata

struct MultiTagAuthorityTests {
    enum Layout: String, CaseIterable, Sendable {
        case flac, wv, mpc, ape, aac

        var fixtureName: String { self == .mpc || self == .ape ? "hardening" : "testAudioFile" }
    }

    private final class StageFlag: @unchecked Sendable {
        var staged = false
    }

    private static func frame(_ id: String, _ value: String) -> Data {
        HardeningFixture.frame(id, Data([3]) + Data(value.utf8))
    }

    private static func splitID3(_ bytes: Data) throws -> (tag: Data, body: Data) {
        let length = bytes.prefix(3) == Data("ID3".utf8) ? 10 + (try ContractFixture.readSynchsafe(bytes, 6)) : 0
        return (Data(bytes.prefix(length)), Data(bytes.dropFirst(length)))
    }

    private static func legacyFooter(year: String = "") -> Data {
        func field(_ text: String, _ width: Int) -> Data {
            // Space padding detects a save that re-renders the footer.
            Data(text.utf8) + Data(repeating: 32, count: width - text.utf8.count)
        }
        return Data("TAG".utf8) + field("Old title", 30) + field("", 30) + field("Old album", 30)
            + field(year, 4) + field("", 30) + Data([255])
    }

    private static func rewriteFlacComments(_ bytes: Data, fields: [String: String]) throws -> Data {
        var blocks: [(type: UInt8, payload: Data)] = []
        var offset = 4
        while offset + 4 <= bytes.count {
            let header = bytes[offset]
            let length = try ContractFixture.integer(bytes, offset + 1, 3)
            let start = offset + 4
            offset = start + length
            if header & 127 != 4 { blocks.append((header & 127, Data(bytes[start..<offset]))) }
            if header & 128 != 0 { break }
        }
        func le(_ number: Int) -> Data { ContractFixture.number(UInt64(number), bytes: 4, little: true) }
        if !fields.isEmpty {
            let vendor = Data("Fixture".utf8)
            var payload = le(vendor.count) + vendor + le(fields.count)
            for (key, value) in fields.sorted(by: { $0.key < $1.key }) {
                let entry = Data("\(key)=\(value)".utf8)
                payload += le(entry.count) + entry
            }
            blocks.append((4, payload))
        }
        var container = Data("fLaC".utf8)
        for (index, block) in blocks.enumerated() {
            container += Data([block.type | (index == blocks.count - 1 ? 128 : 0)])
                + ContractFixture.number(UInt64(block.payload.count), bytes: 3) + block.payload
        }
        return container + bytes.dropFirst(offset)
    }

    private static func apeItems(_ fields: [String: String]) -> [String: HardeningFixture.APEItem] {
        fields.mapValues { .init(flags: 0, value: Data($0.utf8)) }
    }

    private struct Sample {
        let layout: Layout
        let source: Data
        let footer: Data
        let secondary: Data

        static func make(_ layout: Layout, at url: URL) throws -> Self {
            let body = try splitID3(Data(contentsOf: url)).body
            let withoutFooter = body.suffix(128).prefix(3) == Data("TAG".utf8) ? Data(body.dropLast(128)) : body
            let source = layout == .flac ? withoutFooter : try HardeningFixture.apeState(withoutFooter).audio
            let secondary: Data
            switch layout {
            case .flac:
                secondary = HardeningFixture.id3(frame("TIT2", "Old title") + frame("TALB", "Old album"))
            case .aac:
                try HardeningFixture.writeAPE(audio: Data(), items: apeItems([
                    "TITLE": "Old title", "ALBUM": "Old album",
                ]), to: url)
                secondary = try Data(contentsOf: url)
            default:
                secondary = Data()
            }
            return .init(layout: layout, source: source, footer: legacyFooter(), secondary: secondary)
        }

        func seed(_ fields: [String: String], at url: URL) throws {
            switch layout {
            case .flac:
                try (secondary + rewriteFlacComments(source, fields: fields) + footer).write(to: url)
            case .aac:
                var frames = Data()
                if let title = fields["TITLE"] { frames += frame("TIT2", title) }
                if let artist = fields["ARTIST"] { frames += frame("TPE1", artist) }
                let tag = frames.isEmpty ? Data() : HardeningFixture.id3(frames)
                try (tag + source + secondary + footer).write(to: url)
            default:
                if fields.isEmpty {
                    try (source + footer).write(to: url)
                } else {
                    try HardeningFixture.writeAPE(audio: source, items: apeItems(fields), to: url)
                    try (Data(contentsOf: url) + footer).write(to: url)
                }
            }
        }

        func checkNative(_ url: URL, title: String?, artist: String?, composer: String? = nil) throws {
            let bytes = try Data(contentsOf: url)
            #expect(bytes.suffix(128) == footer)
            let parts = try splitID3(Data(bytes.dropLast(128)))
            switch layout {
            case .flac:
                #expect(parts.tag == secondary)
                let flac = try IndependentFLACProbe.read(parts.body)
                #expect(flac.audio == (try IndependentFLACProbe.read(source)).audio)
                #expect(flac.comments["TITLE"]?.first == title)
                #expect(flac.comments["ARTIST"]?.first == artist)
                #expect(flac.comments["ALBUM"] == nil)
                #expect(flac.comments["COMPOSER"]?.first == composer)
            case .aac:
                #expect(parts.body.suffix(secondary.count) == secondary)
                #expect(parts.body.dropLast(secondary.count) == source)
                let id3 = try ContractID3Oracle.read(url)
                func text(_ id: String) -> String? {
                    id3.frame(id).map { String(decoding: $0.payload.dropFirst(), as: UTF8.self) }
                }
                #expect(text("TIT2") == title)
                #expect(text("TPE1") == artist)
                #expect(text("TALB") == nil)
                #expect(text("TCOM") == composer)
            default:
                let ape = try HardeningFixture.apeState(parts.body)
                #expect(ape.audio == source)
                #expect(ape.items["TITLE"]?.value == title.map { Data($0.utf8) })
                #expect(ape.items["ARTIST"]?.value == artist.map { Data($0.utf8) })
                #expect(ape.items["ALBUM"] == nil)
                #expect(ape.items["COMPOSER"]?.value == composer.map { Data($0.utf8) })
            }
        }
    }

    @Test(arguments: Layout.allCases)
    func primaryReadsDeletionsAndBridgeReplayShareOwnership(_ layout: Layout) throws {
        try ContractFixture.withCopy(layout.rawValue, name: layout.fixtureName) { url in
            let sample = try Sample.make(layout, at: url)
            try sample.seed(["TITLE": "Primary title", "ARTIST": "Primary artist"], at: url)
            try sample.checkNative(url, title: "Primary title", artist: "Primary artist")

            let before = try TagLibMetadataManager.readSnapshot(from: url)
            let bridgeBefore = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(before.basic.album.isEmpty)
            #expect(bridgeBefore.album == nil)
            #expect(before.raw.properties.allSatisfy { $0.key != "ALBUM" })

            bridgeBefore.composer = "First bridge edit"
            try TagLibMetadataExtractor.writeMetadata(bridgeBefore, to: url)
            try sample.checkNative(url, title: "Primary title", artist: "Primary artist", composer: "First bridge edit")

            try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.title: .remove]), to: url)
            try sample.checkNative(url, title: nil, artist: "Primary artist", composer: "First bridge edit")
            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(bridge.title == nil)
            #expect(bridge.album == nil)
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).title.isEmpty)

            bridge.composer = "Bridge composer"
            try TagLibMetadataExtractor.writeMetadata(bridge, to: url)
            try sample.checkNative(url, title: nil, artist: "Primary artist", composer: "Bridge composer")
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).album.isEmpty)
        }
    }

    @Test(arguments: Layout.allCases)
    func lastPrimaryRemovalRejectsAndLegacyOnlyReads(_ layout: Layout) throws {
        try ContractFixture.withCopy(layout.rawValue, name: layout.fixtureName) { url in
            let sample = try Sample.make(layout, at: url)
            try sample.seed(["TITLE": "Primary title"], at: url)
            let original = try Data(contentsOf: url)
            let stage = StageFlag()
            try MetadataFileTransaction.$willStageForTesting.withValue({ _ in stage.staged = true }) {
                do {
                    try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.title: .remove]), to: url)
                    Issue.record("Last primary field deletion exposed the secondary tag")
                } catch TagLibManagerError.unsupportedWritePolicy {}
            }
            #expect(!stage.staged)
            #expect(try Data(contentsOf: url) == original)
            #expect(throws: (any Error).self) {
                try TagLibMetadataExtractor.writeRawPropertyMapValues([:], to: url)
            }
            #expect(try Data(contentsOf: url) == original)

            try sample.seed([:], at: url)
            let legacy = try Data(contentsOf: url)
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(snapshot.basic.title == "Old title")
            #expect(snapshot.basic.album == "Old album")
            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(bridge.title == "Old title")
            #expect(bridge.album == "Old album")
            #expect(try Data(contentsOf: url) == legacy)

            if layout == .aac || layout == .flac {
                let v1Only = Sample(layout: layout, source: sample.source, footer: sample.footer, secondary: Data())
                try v1Only.seed([:], at: url)
                #expect(try TagLibMetadataExtractor.extractMetadata(from: url).album == "Old album")
                #expect(try TagLibMetadataManager.readMetadataResult(from: url).album == "Old album")
            }
        }
    }

    @Test(arguments: ["wv", "mpc", "ape", "flac", "mp3", "tta"])
    func id3v1YearFollowsTheAuthoritativeTag(_ ext: String) throws {
        let name = ext == "mpc" || ext == "ape" ? "hardening" : "testAudioFile"
        try ContractFixture.withCopy(ext, name: name) { url in
            let layout = Layout(rawValue: ext)
            let bytes = try Self.splitID3(Data(contentsOf: url)).body
            let body = bytes.suffix(128).prefix(3) == Data("TAG".utf8)
                ? Data(bytes.dropLast(128)) : bytes
            let footer = Self.legacyFooter(year: "1987")
            let nativeText = layout != nil
            let audio: Data
            if layout == .flac {
                audio = try Self.rewriteFlacComments(body, fields: [:])
            } else if nativeText {
                audio = try HardeningFixture.apeState(body).audio
            } else {
                audio = body
            }
            try (audio + footer).write(to: url)
            #expect(try Data(contentsOf: url).suffix(128) == footer)

            func checkYears(_ year: String, _ date: String) throws {
                let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
                #expect(bridge.year ?? "" == year)
                #expect(bridge.standaloneDate ?? "" == date)
                let swift = try TagLibMetadataManager.readMetadataResult(from: url)
                #expect(swift.year == year)
                #expect(swift.date == date)
            }
            try checkYears("1987", "")
            guard nativeText else { return }
            try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.composer: .text("New composer")]), to: url)
            func native(_ fields: [String: String]) throws {
                let result = try Data(contentsOf: url)
                #expect(result.suffix(128) == footer)
                let primary = Data(result.dropLast(128))
                if layout == .flac {
                    let flac = try IndependentFLACProbe.read(primary)
                    #expect(flac.audio == (try IndependentFLACProbe.read(audio)).audio)
                    for key in ["YEAR", "DATE", "COMPOSER"] {
                        #expect(flac.comments[key] == fields[key].map { [$0] })
                    }
                } else {
                    let ape = try HardeningFixture.apeState(primary)
                    #expect(ape.audio == audio)
                    for key in ["YEAR", "DATE", "COMPOSER"] {
                        #expect(ape.items[key]?.value == fields[key].map { Data($0.utf8) })
                    }
                }
            }
            try native(["YEAR": "1987", "COMPOSER": "New composer"])
            try checkYears("1987", "")

            let sample = try #require(layout)
            try Sample(layout: sample, source: audio, footer: footer, secondary: Data())
                .seed(["DATE": "2001-02-03"], at: url)
            try checkYears("", "2001-02-03")
            try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.composer: .text("New composer")]), to: url)
            try native(["DATE": "2001-02-03", "COMPOSER": "New composer"])
            try checkYears("", "2001-02-03")
        }
    }

    @Test(arguments: [3, 4])
    func scalarCreditsKeepTheirTXXXOwners(version: Int) throws {
        try ContractFixture.withCopy("mp3") { url in
            let roleID = version == 3 ? "IPLS" : "TIPL"
            let roles = Data([0]) + Data("producer\0Role producer\0engineer\0Role engineer".utf8)
            let producer = Data([0]) + Data("PRODUCER\0Scalar producer".utf8)
            let engineer = Data([0]) + Data("ENGINEER\0Scalar engineer".utf8)
            func encoded(_ id: String, _ payload: Data) throws -> Data {
                if version == 3 { return ContractID3Seed.frame(id, payload) }
                return try ContractID3Seed.v24Frame(id, payload)
            }
            let frames = try encoded(roleID, roles) + encoded("TXXX", producer) + encoded("TXXX", engineer)
            try ContractID3Seed.seedMP3(url, tag: ContractID3Seed.tag(frames, version: version))

            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(bridge.producer == "Scalar producer")
            #expect(bridge.engineer == "Scalar engineer")
            let before = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(before.producer == "Scalar producer")
            #expect(before.engineer == "Scalar engineer")

            try TagLibMetadataManager.applyMetadataPatch(
                .init(fields: [.producer: .text("Edited producer"), .engineer: .text("Edited engineer")]), to: url
            )
            let native = try ContractID3Oracle.read(url)
            #expect(native.version == version)
            #expect(native.frame(roleID)?.payload == roles)
            let after = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(after.producer == "Edited producer")
            #expect(after.engineer == "Edited engineer")
        }
    }
}
