import Foundation
import Testing
import CTagLibBridge
import TagLibAudioMetadata

/// R20/F-11: the Low-Level full-model writer must use TIT1 for Content Group
/// and GRP1 for Grouping on every ID3-backed container, without folding them
/// together or leaving the old TXXX fallbacks behind.
struct F11ContentGroupBridgeTests {
    private static func fixtureName(_ ext: String) -> String {
        switch ext {
        case "aiff": "clean-room"
        case "dsf", "dff": "hardening"
        default: "testAudioFile"
        }
    }

    private struct ID3State {
        let frames: [String: [Data]]
        let texts: [String: [String]]
    }

    private static func decode(_ payload: Data) -> [String] {
        guard let encoding = payload.first else { return [] }
        let body = payload.dropFirst()
        let text: String?
        switch encoding {
        case 0: text = String(data: body, encoding: .isoLatin1)
        case 3: text = String(data: body, encoding: .utf8)
        default: text = nil
        }
        return text?.components(separatedBy: "\0") ?? []
    }

    private static func id3State(_ url: URL, ext: String) throws -> ID3State {
        let frames: [String: [Data]]
        var texts: [String: [String]] = [:]
        switch ext {
        case "mp3", "mp2":
            let probe = try IndependentID3Probe.read(url)
            return ID3State(frames: probe.frames, texts: probe.texts)
        case "wav", "aiff", "dsf", "dff":
            frames = try IndependentID3ContainerProbe.read(url).frames
        case "tta":
            let data = try Data(contentsOf: url)
            let marker = Data("ID3".utf8)
            guard let range = data.range(of: marker, options: .backwards),
                  range.lowerBound >= 0, data.count - range.lowerBound >= 10 else {
                throw F11Error.missingTag
            }
            let start = range.lowerBound
            let tag = Data(data[start...])
            guard tag.count >= 10, tag[3] == 4, tag[5] == 0,
                  tag[6..<10].allSatisfy({ $0 < 128 }) else { throw F11Error.missingTag }
            let end = 10 + tag[6..<10].reduce(0) { $0 << 7 | Int($1) }
            guard end <= tag.count else { throw F11Error.missingTag }
            frames = try HardeningFixture.frames(Data(tag.prefix(end)))
        default:
            throw F11Error.missingTag
        }
        for (key, payloads) in frames {
            texts[key] = payloads.flatMap(decode)
        }
        return ID3State(frames: frames, texts: texts)
    }

    @Test(arguments: ["mp3", "mp2"])
    func bridgeRetiresExistingGroupingAliases(_ ext: String) throws {
        let name = ext == "mp2" ? "erase-layer2" : "testAudioFile"
        try HardeningFixture.withCopy(ext, name: name) { url in
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                .init(id3v2Frames: [
                    .init(frameID: "TXXX", type: "userText", values: ["Old content group"], description: "CONTENTGROUP"),
                    .init(frameID: "TXXX", type: "userText", values: ["Old grouping"], description: "GROUPING"),
                    .init(frameID: "TXXX", type: "userText", values: ["Keep"], description: "UNRELATED"),
                ]),
                to: url
            )
            let before = try Self.id3State(url, ext: ext)
            #expect(before.texts["TXXX:CONTENTGROUP"] == ["Old content group"])
            #expect(before.texts["TXXX:GROUPING"] == ["Old grouping"])
            let metadata = try TagLibMetadataExtractor.extractMetadata(from: url)
            metadata.contentGroup = "New content group"
            metadata.grouping = "New grouping"
            try TagLibMetadataExtractor.writeMetadata(metadata, to: url)
            let after = try Self.id3State(url, ext: ext)
            #expect(after.texts["TIT1"] == ["New content group"])
            #expect(after.texts["GRP1"] == ["New grouping"])
            #expect(after.texts["TXXX:CONTENTGROUP"] == nil)
            #expect(after.texts["TXXX:GROUPING"] == nil)
            #expect(after.texts["TXXX:UNRELATED"] == ["Keep"])
        }
    }

    @Test(arguments: ["mp3", "wav", "aiff", "tta", "dsf", "dff"])
    func bridgeWritesCanonicalTIT1AndSeparateGrouping(_ ext: String) throws {
        try HardeningFixture.withCopy(ext, name: Self.fixtureName(ext)) { url in
            let metadata = TagLibAudioMetadata()
            metadata.title = "Canonical title"
            metadata.contentGroup = "Content Group"
            metadata.grouping = "Grouping"
            try TagLibMetadataExtractor.writeMetadata(metadata, to: url)

            let state = try Self.id3State(url, ext: ext)
            #expect(state.frames["TIT1"]?.count == 1)
            #expect(state.texts["TIT1"] == ["Content Group"])
            #expect(state.frames["GRP1"]?.count == 1)
            #expect(state.texts["GRP1"] == ["Grouping"])
            #expect(state.frames["TXXX:CONTENTGROUP"] == nil)
            #expect(state.frames["TXXX:GROUPING"] == nil)

            let reopened = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(reopened.contentGroup == "Content Group")
            #expect(reopened.grouping == "Grouping")
            #expect(reopened.title == "Canonical title")
        }
    }
}

private enum F11Error: Error {
    case missingTag
}
