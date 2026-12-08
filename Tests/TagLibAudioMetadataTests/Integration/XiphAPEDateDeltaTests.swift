import Foundation
import Testing
import CTagLibBridge
import TagLibAudioMetadata

/// F-03 regression coverage. Structured PropertyMap YEAR/DATE are an explicit
/// delta on Xiph and APE-family files: setting or removing one date must not
/// rewrite the omitted date, arrays or unrelated tags.
struct XiphAPEDateDeltaTests {
    static let formats = ["flac", "ogg", "opus", "oga", "ape", "wv", "mpc"]
    static let initialYear = ["2001"]
    static let initialDate = ["2001-02-03"]
    static let initialGenre = ["Rock", "Pop"]
    static let initialKeep = ["one", "two"]

    enum Operation: String, CaseIterable, Sendable {
        case setYear
        case setDate
        case removeYear
        case removeDate
        case omitDates

        var properties: [StructuredPropertyEntry] {
            switch self {
            case .setYear:
                return [.init(key: "YEAR", values: ["2025"])]
            case .setDate:
                return [.init(key: "DATE", values: ["2025-02-03"])]
            case .removeYear:
                return [.init(key: "YEAR", values: [])]
            case .removeDate:
                return [.init(key: "DATE", values: [])]
            case .omitDates:
                return [.init(key: "TITLE", values: ["Changed"])]
            }
        }

        var expectedYear: [String]? {
            switch self {
            case .setYear: ["2025"]
            case .removeYear: nil
            default: XiphAPEDateDeltaTests.initialYear
            }
        }

        var expectedDate: [String]? {
            switch self {
            case .setDate: ["2025-02-03"]
            case .removeDate: nil
            default: XiphAPEDateDeltaTests.initialDate
            }
        }

        var expectedTitle: [String] {
            self == .omitDates ? ["Changed"] : ["Seed"]
        }
    }

    enum Surface: String, CaseIterable, Sendable {
        case swiftVerified
        case swiftUnverified
        case lowLevel

        func apply(_ operation: Operation, to url: URL) throws {
            let properties = operation.properties
            switch self {
            case .swiftVerified:
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(properties: properties),
                    to: url,
                    includeProperties: true,
                    verifyAfterWrite: true
                )
            case .swiftUnverified:
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(properties: properties),
                    to: url,
                    includeProperties: true,
                    verifyAfterWrite: false
                )
            case .lowLevel:
                let payload: [String: NSObject] = [
                    "properties": properties.map {
                        ["key": $0.key, "values": $0.values] as NSDictionary
                    } as NSArray,
                ]
                try TagLibMetadataExtractor.writeStructuredMetadata(payload, to: url)
            }
        }
    }

    struct Case: Sendable {
        let ext: String
        let operation: Operation
        let surface: Surface
    }

    static let cases = formats.flatMap { ext in
        Operation.allCases.flatMap { operation in
            Surface.allCases.map { surface in
                Case(ext: ext, operation: operation, surface: surface)
            }
        }
    }

    private static func fixtureName(_ ext: String) -> String {
        if ["ape", "mpc"].contains(ext) { return "hardening" }
        if ext == "opus" { return "synthetic" }
        return "testAudioFile"
    }

    private static func seed(_ url: URL) throws {
        try TagLibMetadataManager.applyRawMetadataPatch(
            RawMetadataPatch(valuesToSet: [
                "YEAR": initialYear,
                "DATE": initialDate,
                "GENRE": initialGenre,
                "X-KEEP": initialKeep,
                "TITLE": ["Seed"],
            ]),
            to: url
        )
    }

    private static func bridgeProperties(_ url: URL) throws -> [String: [String]] {
        let raw = try TagLibMetadataExtractor.structuredMetadata(for: url)
        let entries = try #require(raw["properties"] as? NSArray)
        var result: [String: [String]] = [:]
        for case let entry as NSDictionary in entries {
            guard let key = entry["key"] as? String,
                  let values = entry["values"] as? [String] else { continue }
            result[key] = values
        }
        return result
    }

    @Test(arguments: cases)
    func structuredDateDeltaPreservesOmittedOwners(_ testCase: Case) throws {
        try HardeningFixture.withCopy(testCase.ext, name: Self.fixtureName(testCase.ext)) { url in
            try Self.seed(url)
            let helper = CrossContainerTextStateTests()
            let before = try helper.textState(url)
            #expect(before.values["YEAR"] == Self.initialYear)
            #expect(before.values["DATE"] == Self.initialDate)
            #expect(before.values["GENRE"] == Self.initialGenre)
            #expect(before.values["X-KEEP"] == Self.initialKeep)

            try testCase.surface.apply(testCase.operation, to: url)

            let after = try helper.textState(url)
            #expect(after.values["YEAR"] == testCase.operation.expectedYear, "\(testCase.ext) \(testCase.operation) \(testCase.surface)")
            #expect(after.values["DATE"] == testCase.operation.expectedDate, "\(testCase.ext) \(testCase.operation) \(testCase.surface)")
            #expect(after.values["GENRE"] == Self.initialGenre, "\(testCase.ext) \(testCase.operation) \(testCase.surface)")
            #expect(after.values["X-KEEP"] == Self.initialKeep, "\(testCase.ext) \(testCase.operation) \(testCase.surface)")
            #expect(after.values["TITLE"] == testCase.operation.expectedTitle, "\(testCase.ext) \(testCase.operation) \(testCase.surface)")
            if testCase.ext != "oga" {
                // The shared .oga fixture is Ogg FLAC; the date test reads its
                // comments through the bridge, so it cannot compare audio packets.
                #expect(after.audio == before.audio, "\(testCase.ext) \(testCase.operation) \(testCase.surface)")
            }

            let bridge = try Self.bridgeProperties(url)
            #expect(bridge["YEAR"] == testCase.operation.expectedYear, "\(testCase.ext) \(testCase.operation) \(testCase.surface)")
            #expect(bridge["DATE"] == testCase.operation.expectedDate, "\(testCase.ext) \(testCase.operation) \(testCase.surface)")
            #expect(bridge["GENRE"] == Self.initialGenre, "\(testCase.ext) \(testCase.operation) \(testCase.surface)")
            #expect(bridge["X-KEEP"] == Self.initialKeep, "\(testCase.ext) \(testCase.operation) \(testCase.surface)")
        }
    }
}
