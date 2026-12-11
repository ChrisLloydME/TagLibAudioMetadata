import Foundation
import Testing
import TagLibAudioMetadata
import CTagLibBridge

struct ID3v2NativePrecedenceTests {
    private static func textFrame(_ id: String, _ text: String) -> Data {
        HardeningFixture.frame(id, Data([3]) + Data(text.utf8))
    }

    private static func userTextFrame(_ description: String, _ value: String) -> Data {
        HardeningFixture.frame("TXXX", Data([3]) + Data(description.utf8) + Data([0]) + Data(value.utf8))
    }

    private static func ufidFrame(owner: String, identifier: String) -> Data {
        HardeningFixture.frame("UFID", Data(owner.utf8) + Data([0]) + Data(identifier.utf8))
    }

    private static func decodeText(_ payload: Data?) -> String? {
        guard let payload, !payload.isEmpty else { return nil }
        return String(decoding: payload.dropFirst(), as: UTF8.self)
    }

    private static func decodeUFID(_ frames: [String: [Data]], owner: String) -> String? {
        for payload in frames["UFID"] ?? [] {
            guard let nul = payload.firstIndex(of: 0) else { continue }
            let foundOwner = String(decoding: payload[..<nul], as: UTF8.self)
            if foundOwner == owner {
                return String(decoding: payload[(nul + 1)...], as: UTF8.self)
            }
        }
        return nil
    }

    private static func concat(_ chunks: [Data]) -> Data {
        chunks.reduce(into: Data()) { $0.append($1) }
    }

    @Test(arguments: [true, false])
    func nativeFramesBeatSynonymousTXXXRegardlessOfPhysicalOrder(nativeFirst: Bool) throws {
        try HardeningFixture.withCopy("mp3", name: "testAudioFile") { url in
            let audio = try IndependentID3Probe.read(url).audio
            let nativeFrames = Self.concat([
                Self.textFrame("TIT2", "Original Title"),
                Self.textFrame("TPUB", "Native Publisher"),
                Self.textFrame("TPE3", "Native Conductor"),
                Self.textFrame("TSRC", "USNAT0000001"),
                Self.textFrame("TRCK", "2/10"),
                Self.textFrame("TPOS", "1/3"),
                Self.textFrame("TPE4", "Native Remixer"),
                Self.textFrame("TEXT", "Native Lyricist"),
                Self.textFrame("TENC", "Native EncodedBy"),
                Self.textFrame("TSSE", "Native Settings"),
                Self.textFrame("TIT1", "Native ContentGroup"),
                Self.textFrame("GRP1", "Native Grouping"),
                Self.textFrame("MVIN", "2/4"),
                Self.ufidFrame(owner: "http://musicbrainz.org", identifier: "11111111-1111-1111-1111-111111111111"),
            ])

            let aliasFrames = Self.concat([
                Self.userTextFrame("PUBLISHER", "Alias Publisher"),
                Self.userTextFrame("LABEL", "Alias Label"),
                Self.userTextFrame("CONDUCTOR", "Alias Conductor"),
                Self.userTextFrame("ISRC", "USALI9999999"),
                Self.userTextFrame("TRACKTOTAL", "99"),
                Self.userTextFrame("TRACKNUMBER", "07/99"),
                Self.userTextFrame("DISCTOTAL", "88"),
                Self.userTextFrame("DISCNUMBER", "04/88"),
                Self.userTextFrame("REMIXER", "Alias Remixer"),
                Self.userTextFrame("LYRICIST", "Alias Lyricist"),
                Self.userTextFrame("ENCODEDBY", "Alias EncodedBy"),
                Self.userTextFrame("ENCODING", "Alias Settings"),
                Self.userTextFrame("CONTENTGROUP", "Alias ContentGroup"),
                Self.userTextFrame("GROUPING", "Alias Grouping"),
                Self.userTextFrame("MOVEMENTNUMBER", "9"),
                Self.userTextFrame("MOVEMENTCOUNT", "19"),
                Self.userTextFrame("MusicBrainz Track Id", "99999999-9999-9999-9999-999999999999"),
            ])

            let orderedFrames = nativeFirst ? (nativeFrames + aliasFrames) : (aliasFrames + nativeFrames)
            try (HardeningFixture.id3(orderedFrames) + audio).write(to: url)

            // Low-Level read must prefer every native frame regardless of physical order.
            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(bridge.title == "Original Title")
            #expect(bridge.label == "Native Publisher")
            #expect(bridge.conductor == "Native Conductor")
            #expect(bridge.isrc == "USNAT0000001")
            #expect(bridge.trackNumber == 2)
            #expect(bridge.totalTracks == 10)
            #expect(bridge.trackNumberText == "2/10")
            #expect(bridge.discNumber == 1)
            #expect(bridge.totalDiscs == 3)
            #expect(bridge.discNumberText == "1/3")
            #expect(bridge.remixer == "Native Remixer")
            #expect(bridge.lyricist == "Native Lyricist")
            #expect(bridge.encodedBy == "Native EncodedBy")
            #expect(bridge.encoderSettings == "Native Settings")
            #expect(bridge.contentGroup == "Native ContentGroup")
            #expect(bridge.grouping == "Native Grouping")
            #expect(bridge.movementNumber == 2)
            #expect(bridge.movementCount == 4)
            #expect(bridge.musicBrainzTrackId == "11111111-1111-1111-1111-111111111111")

            // Swift read must agree identically in both physical orders.
            let basic = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(basic.title == "Original Title")
            #expect(basic.publisher == "Native Publisher")
            #expect(basic.conductor == "Native Conductor")
            #expect(basic.isrc == "USNAT0000001")
            #expect(basic.track == 2)
            #expect(basic.trackTotal == 10)
            #expect(basic.trackNumberText == "2/10")
            #expect(basic.disc == 1)
            #expect(basic.discTotal == 3)
            #expect(basic.discNumberText == "1/3")
            #expect(basic.remixer == "Native Remixer")
            #expect(basic.lyricist == "Native Lyricist")
            #expect(basic.encodedBy == "Native EncodedBy")
            #expect(basic.encoderSettings == "Native Settings")
            #expect(basic.contentGroup == "Native ContentGroup")
            #expect(basic.grouping == "Native Grouping")
            #expect(basic.movementNumber == 2)
            #expect(basic.movementCount == 4)
            #expect(basic.musicBrainzTrackID == "11111111-1111-1111-1111-111111111111")

            // Low-Level title-only edit must not write back stale alias values into any native frame.
            bridge.title = "Edited Title"
            try TagLibMetadataExtractor.writeMetadata(bridge, to: url)

            let saved = try Data(contentsOf: url)
            let frames = try HardeningFixture.frames(saved)
            #expect(Self.decodeText(frames["TIT2"]?.first) == "Edited Title")
            #expect(Self.decodeText(frames["TPUB"]?.first) == "Native Publisher")
            #expect(Self.decodeText(frames["TPE3"]?.first) == "Native Conductor")
            #expect(Self.decodeText(frames["TSRC"]?.first) == "USNAT0000001")
            #expect(Self.decodeText(frames["TRCK"]?.first) == "2/10")
            #expect(Self.decodeText(frames["TPOS"]?.first) == "1/3")
            #expect(Self.decodeText(frames["TPE4"]?.first) == "Native Remixer")
            #expect(Self.decodeText(frames["TEXT"]?.first) == "Native Lyricist")
            #expect(Self.decodeText(frames["TENC"]?.first) == "Native EncodedBy")
            #expect(Self.decodeText(frames["TSSE"]?.first) == "Native Settings")
            #expect(Self.decodeText(frames["TIT1"]?.first) == "Native ContentGroup")
            #expect(Self.decodeText(frames["GRP1"]?.first) == "Native Grouping")
            #expect(Self.decodeText(frames["MVIN"]?.first) == "2/4")
            #expect(Self.decodeUFID(frames, owner: "http://musicbrainz.org") == "11111111-1111-1111-1111-111111111111")
        }
    }

    @Test(arguments: [true, false])
    func txxxAliasesFallbackWhenCanonicalFramesAreAbsent(canonicalAliasFirst: Bool) throws {
        try HardeningFixture.withCopy("mp3", name: "testAudioFile") { url in
            let audio = try IndependentID3Probe.read(url).audio
            let labelPair = canonicalAliasFirst
                ? (Self.userTextFrame("LABEL", "Canonical Label") + Self.userTextFrame("PUBLISHER", "Fallback Publisher"))
                : (Self.userTextFrame("PUBLISHER", "Fallback Publisher") + Self.userTextFrame("LABEL", "Canonical Label"))
            let frames = Self.textFrame("TIT2", "Alias Only")
                + labelPair
                + Self.userTextFrame("CONDUCTOR", "Fallback Conductor")
                + Self.userTextFrame("ISRC", "USFBK0000001")
                + Self.userTextFrame("TRACKNUMBER", "5/12")
                + Self.userTextFrame("DISCNUMBER", "2/3")
            try (HardeningFixture.id3(frames) + audio).write(to: url)

            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(bridge.label == "Canonical Label")
            #expect(bridge.conductor == "Fallback Conductor")
            #expect(bridge.isrc == "USFBK0000001")
            #expect(bridge.trackNumber == 5)
            #expect(bridge.totalTracks == 12)
            #expect(bridge.trackNumberText == "5/12")
            #expect(bridge.discNumber == 2)
            #expect(bridge.totalDiscs == 3)
            #expect(bridge.discNumberText == "2/3")

            let basic = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(basic.publisher == "Canonical Label")
            #expect(basic.conductor == "Fallback Conductor")
            #expect(basic.isrc == "USFBK0000001")
            #expect(basic.track == 5)
            #expect(basic.trackTotal == 12)
            #expect(basic.trackNumberText == "5/12")
        }
    }

    @Test(arguments: [true, false])
    func trackAndDiscTotalsRespectOmittedVsExplicitZeroSlash(nativeFirst: Bool) throws {
        try HardeningFixture.withCopy("mp3", name: "testAudioFile") { url in
            let audio = try IndependentID3Probe.read(url).audio

            // Omitted total ("2") allows fallback to TXXX:TRACKTOTAL ("12"), while keeping text "2".
            let omittedNative = Self.textFrame("TIT2", "Omitted") + Self.textFrame("TRCK", "2") + Self.textFrame("TPOS", "1")
            let omittedAliases = Self.userTextFrame("TRACKTOTAL", "12") + Self.userTextFrame("DISCTOTAL", "3")
            let omittedFrames = nativeFirst ? (omittedNative + omittedAliases) : (omittedAliases + omittedNative)
            try (HardeningFixture.id3(omittedFrames) + audio).write(to: url)

            let omittedBridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(omittedBridge.trackNumber == 2)
            #expect(omittedBridge.totalTracks == 12)
            #expect(omittedBridge.trackNumberText == "2")
            #expect(omittedBridge.discNumber == 1)
            #expect(omittedBridge.totalDiscs == 3)
            #expect(omittedBridge.discNumberText == "1")

            // Explicit zero total ("2/0") must NOT fall back to TXXX:TRACKTOTAL ("99").
            let explicitZeroNative = Self.textFrame("TIT2", "ExplicitZero") + Self.textFrame("TRCK", "2/0") + Self.textFrame("TPOS", "1/0")
            let explicitZeroAliases = Self.userTextFrame("TRACKTOTAL", "99") + Self.userTextFrame("DISCTOTAL", "88")
            let explicitZeroFrames = nativeFirst ? (explicitZeroNative + explicitZeroAliases) : (explicitZeroAliases + explicitZeroNative)
            try (HardeningFixture.id3(explicitZeroFrames) + audio).write(to: url)

            let zeroBridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(zeroBridge.trackNumber == 2)
            #expect(zeroBridge.totalTracks == 0)
            #expect(zeroBridge.trackNumberText == "2/0")
            #expect(zeroBridge.discNumber == 1)
            #expect(zeroBridge.totalDiscs == 0)
            #expect(zeroBridge.discNumberText == "1/0")

            let zeroBasic = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(zeroBasic.track == 2)
            #expect(zeroBasic.trackTotal == 0)
            #expect(zeroBasic.trackNumberText == "2/0")
            #expect(zeroBasic.disc == 1)
            #expect(zeroBasic.discTotal == 0)
            #expect(zeroBasic.discNumberText == "1/0")
        }
    }
}
