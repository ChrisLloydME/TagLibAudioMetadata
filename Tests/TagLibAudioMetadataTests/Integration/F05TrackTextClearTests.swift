import Foundation
import Testing
import CTagLibBridge
import TagLibAudioMetadata

/// F-05 text-entry coverage. An empty track text clears the track pair while
/// nil leaves it untouched; the disc sibling follows the same distinction.
struct F05TrackTextClearTests {
    static let formats = ["flac", "ogg", "opus", "oga", "ape", "wv", "mpc", "wma"]

    struct PairState: Equatable {
        let track: Int?
        let trackTotal: Int?
        let disc: Int?
        let discTotal: Int?
    }

    enum LowOperation: String, CaseIterable, Sendable {
        case clearTrack
        case clearDisc
        case setTrack
        case setDisc

        var trackText: String? {
            switch self {
            case .clearTrack: ""
            case .setTrack: "07/16"
            default: nil
            }
        }

        var discText: String? {
            switch self {
            case .clearDisc: ""
            case .setDisc: "04/05"
            default: nil
            }
        }
    }

    private static let seeded = PairState(track: 3, trackTotal: 12, disc: 1, discTotal: 2)
    private static let clearedTrack = PairState(track: nil, trackTotal: nil, disc: 1, discTotal: 2)
    private static let clearedDisc = PairState(track: 3, trackTotal: 12, disc: nil, discTotal: nil)
    private static let setTrack = PairState(track: 7, trackTotal: 16, disc: 1, discTotal: 2)
    private static let setDisc = PairState(track: 3, trackTotal: 12, disc: 4, discTotal: 5)

    private static func fixtureName(_ ext: String) -> String {
        ["ape", "mpc"].contains(ext) ? "hardening" : ext == "opus" ? "synthetic" : "testAudioFile"
    }

    private static func seed(_ url: URL) throws {
        if url.pathExtension == "wma" {
            try TagLibMetadataManager.applyMetadataPatch(.init(fields: [
                .track: .integer(3),
                .trackTotal: .integer(12),
                .disc: .integer(1),
                .discTotal: .integer(2),
            ]), to: url)
        } else {
            try TagLibMetadataManager.applyRawMetadataPatch(.init(valuesToSet: [
                "TRACKNUMBER": ["3"],
                "TRACKTOTAL": ["12"],
                "DISCNUMBER": ["1"],
                "DISCTOTAL": ["2"],
            ]), to: url)
        }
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
        func number(_ key: String) -> Int? { values[key]?.first.flatMap(Int.init) }
        let total = number("TRACKTOTAL") ?? number("TOTALTRACKS")
        let discTotal = number("DISCTOTAL") ?? number("TOTALDISCS")
        return .init(track: number("TRACKNUMBER"), trackTotal: total,
                     disc: number("DISCNUMBER"), discTotal: discTotal)
    }

    @Test(arguments: formats, LowOperation.allCases)
    func lowLevelTextDistinguishesEmptyNilAndSibling(
        _ ext: String,
        _ operation: LowOperation
    ) throws {
        try HardeningFixture.withCopy(ext, name: Self.fixtureName(ext)) { url in
            try Self.seed(url)
            #expect(try Self.state(at: url) == Self.seeded)

            try TagLibMetadataExtractor.writeTrackNumberText(
                operation.trackText,
                discNumberText: operation.discText,
                to: url
            )

            let expected: PairState = switch operation {
            case .clearTrack: Self.clearedTrack
            case .clearDisc: Self.clearedDisc
            case .setTrack: Self.setTrack
            case .setDisc: Self.setDisc
            }
            #expect(try Self.state(at: url) == expected)
        }
    }

    @Test(arguments: formats)
    func swiftEmptyTrackTextClearsPairAndPreservesDisc(_ ext: String) throws {
        try HardeningFixture.withCopy(ext, name: Self.fixtureName(ext)) { url in
            try Self.seed(url)
            #expect(try Self.state(at: url) == Self.seeded)

            try TagLibMetadataManager.writeTrackNumberText(
                "",
                discNumberText: nil,
                to: url
            )

            #expect(try Self.state(at: url) == Self.clearedTrack)
        }
    }
}
