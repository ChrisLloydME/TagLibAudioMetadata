import Foundation
import Testing
import CTagLibBridge
import TagLibAudioMetadata

/// F-05 numeric-zero coverage. A submitted zero is explicit intent: zero clears
/// the selected component, while an omitted component keeps its current value.
struct F05NumericZeroTests {
    static let formats = ["mp3", "m4a", "flac", "ogg", "opus", "oga", "ape", "wv", "mpc", "wma"]

    struct PairState: Equatable {
        let track: Int?
        let trackTotal: Int?
        let disc: Int?
        let discTotal: Int?
    }

    enum LowOperation: String, CaseIterable, Sendable {
        case clearPair
        case clearTotal
        case totalOnly

        var track: Int { self == .clearPair ? 0 : self == .clearTotal ? 3 : 0 }
        var total: Int { self == .totalOnly ? 12 : 0 }
    }

    enum TypedOperation: String, CaseIterable, Sendable {
        case clearBoth
        case clearTrackTotal
        case clearDiscTotal
        case totalOnlyTrack
        case totalOnlyDisc
        case omitTotal

        var fields: [MetadataFieldKey: MetadataPatchValue] {
            switch self {
            case .clearBoth:
                [.track: .integer(0), .trackTotal: .integer(0), .disc: .integer(0), .discTotal: .integer(0)]
            case .clearTrackTotal:
                [.trackTotal: .integer(0)]
            case .clearDiscTotal:
                [.discTotal: .integer(0)]
            case .totalOnlyTrack:
                [.track: .integer(0), .trackTotal: .integer(12)]
            case .totalOnlyDisc:
                [.disc: .integer(0), .discTotal: .integer(2)]
            case .omitTotal:
                [.track: .integer(5)]
            }
        }

        var expectsASFRejection: Bool {
            self == .totalOnlyTrack || self == .totalOnlyDisc
        }
    }

    private static let seeded = PairState(track: 3, trackTotal: 12, disc: 1, discTotal: 2)

    private static func fixtureName(_ ext: String) -> String {
        ["ape", "mpc"].contains(ext) ? "hardening" : ext == "opus" ? "synthetic" : "testAudioFile"
    }

    private static func seed(_ url: URL) throws {
        try TagLibMetadataManager.applyMetadataPatch(.init(fields: [
            .track: .integer(3),
            .trackTotal: .integer(12),
            .disc: .integer(1),
            .discTotal: .integer(2),
        ]), to: url)
    }

    private static func asfText(_ attribute: IndependentASF.Attribute) -> String {
        (String(data: attribute.value, encoding: .utf16LittleEndian) ?? "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "\0"))
    }

    private static func pair(_ text: String?) -> (number: Int?, total: Int?) {
        guard let text, !text.isEmpty else { return (nil, nil) }
        let parts = text.split(separator: "/", omittingEmptySubsequences: false)
        return (Int(parts.first ?? ""), parts.count > 1 ? Int(parts[1]) : nil)
    }

    private static func state(at url: URL) throws -> PairState {
        if url.pathExtension == "wma" {
            let attributes = try IndependentASF.attributes(Data(contentsOf: url))
            let track = attributes.first { $0.name == "WM/TrackNumber" }.map(asfText)
            let disc = attributes.first { $0.name == "WM/PartOfSet" }.map(asfText)
            let trackPair = pair(track)
            let discPair = pair(disc)
            return .init(track: trackPair.number, trackTotal: trackPair.total,
                         disc: discPair.number, discTotal: discPair.total)
        }
        let structured = try TagLibMetadataExtractor.structuredMetadata(for: url)
        let entries = structured["properties"] as? NSArray ?? []
        var values: [String: [String]] = [:]
        for case let entry as NSDictionary in entries {
            guard let key = entry["key"] as? String,
                  let valuesArray = entry["values"] as? [String] else { continue }
            values[key] = valuesArray
        }
        func component(_ raw: String?) -> Int? {
            guard let raw, let value = Int(raw), value > 0 else { return nil }
            return value
        }
        func pairFromValues(numberKey: String, totalKey: String, aliasKey: String) -> (Int?, Int?) {
            guard let raw = values[numberKey]?.first else {
                return (nil, component(values[totalKey]?.first ?? values[aliasKey]?.first))
            }
            if raw.contains("/") {
                let parts = raw.split(separator: "/", omittingEmptySubsequences: false)
                return (component(parts.first.map(String.init)),
                        parts.count > 1 ? component(String(parts[1])) : nil)
            }
            return (component(raw), component(values[totalKey]?.first ?? values[aliasKey]?.first))
        }
        let trackPair = pairFromValues(numberKey: "TRACKNUMBER", totalKey: "TRACKTOTAL", aliasKey: "TOTALTRACKS")
        let discPair = pairFromValues(numberKey: "DISCNUMBER", totalKey: "DISCTOTAL", aliasKey: "TOTALDISCS")
        return .init(track: trackPair.0, trackTotal: trackPair.1,
                     disc: discPair.0, discTotal: discPair.1)
    }

    @Test(arguments: formats, LowOperation.allCases)
    func lowLevelZeroClearsSelectedTrackComponent(_ ext: String, _ operation: LowOperation) throws {
        try HardeningFixture.withCopy(ext, name: Self.fixtureName(ext)) { url in
            try Self.seed(url)
            #expect(try Self.state(at: url) == Self.seeded)
            let before = try Data(contentsOf: url)

            if ext == "wma" && operation == .totalOnly {
                #expect(throws: (any Error).self) {
                    try TagLibMetadataExtractor.writeTrackNumber(0, totalTracks: 12, padWidth: 0, to: url)
                }
                #expect(try Data(contentsOf: url) == before)
                #expect(try Self.state(at: url) == Self.seeded)
                return
            }

            try TagLibMetadataExtractor.writeTrackNumber(
                operation.track,
                totalTracks: operation.total,
                padWidth: 0,
                to: url
            )

            let expected: PairState = switch operation {
            case .clearPair: .init(track: nil, trackTotal: nil, disc: 1, discTotal: 2)
            case .clearTotal: .init(track: 3, trackTotal: nil, disc: 1, discTotal: 2)
            case .totalOnly: .init(track: nil, trackTotal: 12, disc: 1, discTotal: 2)
            }
            #expect(try Self.state(at: url) == expected)
        }
    }

    @Test(arguments: ["wma"])
    func lowLevelTotalOnlyRejectsOnASFWithoutMutation(_ ext: String) throws {
        try HardeningFixture.withCopy(ext, name: Self.fixtureName(ext)) { url in
            try Self.seed(url)
            let before = try Data(contentsOf: url)
            do {
                try TagLibMetadataExtractor.writeTrackNumber(0, totalTracks: 12, padWidth: 0, to: url)
                Issue.record("ASF total-only track write must reject")
            } catch let error as NSError {
                #expect(error.domain == "TagLibMetadataExtractor")
                #expect(error.localizedDescription.contains("total-only"))
            }
            #expect(try Data(contentsOf: url) == before)
            #expect(try Self.state(at: url) == Self.seeded)
        }
    }

    @Test(arguments: formats, TypedOperation.allCases)
    func typedZeroClearsSelectedPairComponents(_ ext: String, _ operation: TypedOperation) throws {
        try HardeningFixture.withCopy(ext, name: Self.fixtureName(ext)) { url in
            try Self.seed(url)
            let before = try Data(contentsOf: url)

            if ext == "wma" && operation.expectsASFRejection {
                do {
                    try TagLibMetadataManager.applyMetadataPatch(.init(fields: operation.fields), to: url)
                    Issue.record("ASF partial pair must reject")
                } catch let error as MetadataPatchValidationError {
                    guard case .unsupportedPartialPairRemoval = error else {
                        Issue.record("expected unsupportedPartialPairRemoval, got \(error)")
                        return
                    }
                }
                #expect(try Data(contentsOf: url) == before)
                #expect(try Self.state(at: url) == Self.seeded)
                return
            }

            try TagLibMetadataManager.applyMetadataPatch(.init(fields: operation.fields), to: url)

            let expected: PairState = switch operation {
            case .clearBoth: .init(track: nil, trackTotal: nil, disc: nil, discTotal: nil)
            case .clearTrackTotal: .init(track: 3, trackTotal: nil, disc: 1, discTotal: 2)
            case .clearDiscTotal: .init(track: 3, trackTotal: 12, disc: 1, discTotal: nil)
            case .totalOnlyTrack: .init(track: nil, trackTotal: 12, disc: 1, discTotal: 2)
            case .totalOnlyDisc: .init(track: 3, trackTotal: 12, disc: nil, discTotal: 2)
            case .omitTotal: .init(track: 5, trackTotal: 12, disc: 1, discTotal: 2)
            }
            #expect(try Self.state(at: url) == expected)
        }
    }

    @Test(arguments: ["mp3", "m4a", "flac", "wma"])
    func basicZeroClearsPairAndUnchangedZeroDoesNot(_ ext: String) throws {
        try HardeningFixture.withCopy(ext, name: Self.fixtureName(ext)) { url in
            try Self.seed(url)
            try TagLibMetadataManager.updateBasicMetadata(at: url) { metadata in
                metadata.track = 0
                metadata.trackTotal = 0
            }
            #expect(try Self.state(at: url) == .init(track: nil, trackTotal: nil, disc: 1, discTotal: 2))

            try Self.seed(url)
            try TagLibMetadataManager.updateBasicMetadata(at: url) { metadata in
                metadata.trackTotal = 0
            }
            #expect(try Self.state(at: url) == .init(track: 3, trackTotal: nil, disc: 1, discTotal: 2))
        }
    }

    @Test func basicUnchangedZeroPreservesExplicitText() throws {
        try HardeningFixture.withCopy("mp3", name: "testAudioFile") { url in
            try TagLibMetadataManager.applyMetadataPatch(
                .init(numberText: .init(trackNumberText: "5/0")), to: url
            )
            #expect(try IndependentID3Probe.read(url).texts["TRCK"] == ["5/0"])
            try TagLibMetadataManager.updateBasicMetadata(at: url) { metadata in
                metadata.title = "Unchanged explicit zero"
            }
            #expect(try IndependentID3Probe.read(url).texts["TRCK"] == ["5/0"])
            #expect(try Self.state(at: url).track == 5)
            #expect(try Self.state(at: url).trackTotal == nil)
        }
    }

    @Test func mp4NumericZeroRetiresOnlySelectedPrivateSources() throws {
        try HardeningFixture.withCopy("m4a", name: "testAudioFile") { url in
            let trackA = "----:com.apple.iTunes:AUDIOMATOR_TRACKNUMBER_TEXT"
            let trackB = "----:com.apple.iTunes:TAGLIBAUDIOMETADATA_TRACKNUMBER_TEXT"
            let discA = "----:com.apple.iTunes:AUDIOMATOR_DISCNUMBER_TEXT"
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(.init(mp4Atoms: [
                .init(key: "trkn", type: "intPair", first: 3, second: 12),
                .init(key: "disk", type: "intPair", first: 1, second: 2),
                .init(key: trackA, type: "stringList", values: ["03/12"]),
                .init(key: trackB, type: "stringList", values: ["03/12"]),
                .init(key: discA, type: "stringList", values: ["01/02"]),
            ]), to: url)
            let audioBefore = try IndependentMP4Probe.read(url).audio

            try TagLibMetadataManager.applyMetadataPatch(
                .init(fields: [.track: .integer(0), .trackTotal: .integer(0)]), to: url
            )

            let probe = try IndependentMP4Probe.read(url)
            #expect(probe.values["trkn"] == nil)
            #expect(probe.values["disk"] != nil)
            #expect(probe.values[trackA] == nil)
            #expect(probe.values[trackB] == nil)
            #expect(probe.values[discA] == [Data("01/02".utf8)])
            #expect(probe.audio == audioBefore)
        }
    }
}
