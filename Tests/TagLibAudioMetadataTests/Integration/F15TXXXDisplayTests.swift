import Foundation
import Testing
import CTagLibBridge
import TagLibAudioMetadata

/// R22/F-15: TXXX display must omit the frame description, join every payload
/// value, and preserve the native value array independently of that display.
struct F15TXXXDisplayTests {
    private static func txxx(_ description: String, _ values: [String]) -> Data {
        var payload = Data([3]) + Data(description.utf8) + Data([0])
        payload += Data(values.joined(separator: "\0").utf8)
        return HardeningFixture.frame("TXXX", payload)
    }

    private static func rawValues(_ key: String, in dump: RawMetadataDump) -> [String] {
        dump.properties.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.values ?? []
    }

    @Test func multiSingleAndEmptyTXXXDisplaySeparatelyFromNativeArrays() throws {
        try HardeningFixture.withCopy("mp3", name: "testAudioFile") { url in
            let audio = try IndependentID3Probe.read(url).audio
            let frames = Self.txxx("BARCODE", ["FirstBC", "SecondBC"])
                + Self.txxx("CATALOGNUMBER", ["Single Catalog"])
                + Self.txxx("CUSTOM_MULTI", ["One", "Two"])
                + Self.txxx("EMPTY", [])
            try (HardeningFixture.id3(frames) + audio).write(to: url)

            let native = try IndependentID3Probe.read(url)
            #expect(native.texts["TXXX:BARCODE"] == ["FirstBC", "SecondBC"])
            #expect(native.texts["TXXX:CATALOGNUMBER"] == ["Single Catalog"])
            #expect(native.texts["TXXX:CUSTOM_MULTI"] == ["One", "Two"])
            #expect(native.texts["TXXX:EMPTY"] == [""])

            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(bridge.barcode == "FirstBC, SecondBC")
            #expect(bridge.catalogNumber == "Single Catalog")
            #expect(bridge.customFields?["CUSTOM_MULTI"] == "One, Two")
            #expect(bridge.customFields?["EMPTY"] == nil)

            let basic = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(basic.barcode == "FirstBC, SecondBC")
            #expect(basic.catalogNumber == "Single Catalog")
            #expect(basic.customFields["CUSTOM_MULTI"] == "One, Two")
            #expect(basic.customFieldValues["CUSTOM_MULTI"] == ["One", "Two"])
            #expect(basic.customFields["EMPTY"] == nil)

            let raw = try TagLibMetadataManager.readSnapshot(from: url).raw
            #expect(Self.rawValues("BARCODE", in: raw) == ["FirstBC", "SecondBC"])
            #expect(Self.rawValues("CATALOGNUMBER", in: raw) == ["Single Catalog"])
            #expect(Self.rawValues("CUSTOM_MULTI", in: raw) == ["One", "Two"])

            bridge.title = "New title"
            try TagLibMetadataExtractor.writeMetadata(bridge, to: url)
            let saved = try IndependentID3Probe.read(url)
            #expect(saved.texts["TXXX:BARCODE"] == ["FirstBC", "SecondBC"])
            #expect(saved.texts["TXXX:CUSTOM_MULTI"] == ["One", "Two"])
            #expect(saved.audio == audio)
        }
    }
}
