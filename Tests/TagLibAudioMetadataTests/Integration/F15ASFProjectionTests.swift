import Foundation
import Testing
import CTagLibBridge
import TagLibAudioMetadata

/// R23/F-15: ASF Basic and bridge display must include ReplayGain peaks and
/// aggregate repeated Unicode custom attributes, while Structured retains the
/// individual language/stream-bearing attributes.
struct F15ASFProjectionTests {
    @Test func modeledNativeAttributesDoNotAlsoAppearAsCustomFields() throws {
        try HardeningFixture.withCopy("wma", name: "testAudioFile") { url in
            try TagLibMetadataManager.applyMetadataPatch(.init(fields: [
                .standaloneDate: .text("2022-03-04"),
                .musicBrainzArtistID: .text("mb-artist"),
                .acoustID: .text("acoust-id"),
            ]), to: url)
            let keys = ["DATE", "MusicBrainz/Artist Id", "Acoustid/Id"]
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(snapshot.basic.date == "2022-03-04")
            #expect(snapshot.basic.musicBrainzArtistID == "mb-artist")
            #expect(snapshot.basic.acoustID == "acoust-id")
            for key in keys {
                #expect(bridge.customFields?[key] == nil)
                #expect(snapshot.basic.customFields[key] == nil)
                #expect(snapshot.structured.asfAttributes.contains { $0.key == key })
            }
        }
    }

    @Test(arguments: [true, false])
    func repeatedAttributesOfOneIdentitySurviveStructuredAndScalarWrites(_ verify: Bool) throws {
        try HardeningFixture.withCopy("wma", name: "testAudioFile") { url in
            let key = "TLAM_DUPLICATE_CUSTOM"
            let requested = ["One", "Two", "Two"]
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                .init(asfAttributes: requested.map {
                    .init(key: key, type: "string", value: $0, language: 1, stream: 1)
                }), to: url, verifyAfterWrite: verify
            )
            let native = Self.textAttributes(try IndependentASF.attributes(Data(contentsOf: url)), key: key)
            #expect(native.map(Self.text).sorted() == requested.sorted())

            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            bridge.title = "New title"
            try TagLibMetadataExtractor.writeMetadata(bridge, to: url)
            let saved = Self.textAttributes(try IndependentASF.attributes(Data(contentsOf: url)), key: key)
            #expect(saved.map(Self.text).sorted() == requested.sorted())
            #expect(saved.map(\.language) == [1, 1, 1])
            #expect(saved.map(\.stream) == [1, 1, 1])
        }
    }

    private static func textAttributes(_ attributes: [IndependentASF.Attribute], key: String) -> [IndependentASF.Attribute] {
        attributes.filter { $0.name.caseInsensitiveCompare(key) == .orderedSame }
    }

    private static func text(_ attribute: IndependentASF.Attribute) -> String {
        (String(data: attribute.value, encoding: .utf16LittleEndian) ?? "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
    }

    @Test func repeatedASFCustomAttributesAndPeaksProjectWithoutLosingNativeValues() throws {
        try HardeningFixture.withCopy("wma", name: "testAudioFile") { url in
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(.init(asfAttributes: [
                .init(key: "CUSTOM_MULTI_ASF", type: "string", value: "One", language: 1, stream: 1),
                .init(key: "CUSTOM_MULTI_ASF", type: "string", value: "Two", language: 2, stream: 1),
                .init(key: "REPLAYGAIN_TRACK_PEAK", type: "string", value: "0.9876"),
                .init(key: "REPLAYGAIN_ALBUM_PEAK", type: "string", value: "0.8765"),
            ]), to: url)

            let disk = try IndependentASF.attributes(Data(contentsOf: url))
            let nativeCustom = Self.textAttributes(disk, key: "CUSTOM_MULTI_ASF")
            #expect(nativeCustom.map(Self.text) == ["One", "Two"])
            #expect(nativeCustom.map(\.language) == [1, 2])
            #expect(nativeCustom.map(\.stream) == [1, 1])
            #expect(Self.textAttributes(disk, key: "REPLAYGAIN_TRACK_PEAK").map(Self.text) == ["0.9876"])
            #expect(Self.textAttributes(disk, key: "REPLAYGAIN_ALBUM_PEAK").map(Self.text) == ["0.8765"])

            let basic = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(basic.replayGainTrackPeak == "0.9876")
            #expect(basic.replayGainAlbumPeak == "0.8765")
            #expect(basic.customFields["CUSTOM_MULTI_ASF"] == "One; Two")
            #expect(basic.customFieldValues["CUSTOM_MULTI_ASF"] == ["One", "Two"])

            let bridge = try TagLibMetadataExtractor.extractMetadata(from: url)
            #expect(bridge.replayGainTrackPeak == "0.9876")
            #expect(bridge.replayGainAlbumPeak == "0.8765")
            #expect(bridge.customFields?["CUSTOM_MULTI_ASF"] == "One; Two")

            let structured = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            let structuredCustom = structured.asfAttributes.filter {
                $0.key.caseInsensitiveCompare("CUSTOM_MULTI_ASF") == .orderedSame
            }
            #expect(structuredCustom.map(\.value) == ["One", "Two"])
            #expect(structuredCustom.map(\.language) == [1, 2])
            #expect(structuredCustom.map(\.stream) == [1, 1])
        }
    }
}
