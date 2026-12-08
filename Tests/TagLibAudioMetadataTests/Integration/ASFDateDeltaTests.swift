import Foundation
import Testing
import CTagLibBridge
import TagLibAudioMetadata

/// F-03 ASF coverage. TagLib's ASF PropertyMap does not map YEAR and DATE to
/// their distinct native attributes: YEAR is lost and DATE falls back to
/// WM/Year. Explicit structured date deltas therefore reject before mutation;
/// omitted dates and unrelated properties remain untouched.
struct ASFDateDeltaTests {
    static let rejectionReason =
        "ASF structured YEAR and DATE properties are not safely representable; use typed date fields or asfAttributes"

    enum Operation: String, CaseIterable, Sendable {
        case setYear
        case setDate
        case removeYear
        case removeDate

        var title: String {
            switch self {
            case .setYear: "YEAR set"
            case .setDate: "DATE set"
            case .removeYear: "YEAR remove"
            case .removeDate: "DATE remove"
            }
        }

        var properties: [StructuredPropertyEntry] {
            switch self {
            case .setYear: [.init(key: "YEAR", values: ["2025"])]
            case .setDate: [.init(key: "DATE", values: ["2025-02-03"])]
            case .removeYear: [.init(key: "YEAR", values: [])]
            case .removeDate: [.init(key: "DATE", values: [])]
            }
        }
    }

    enum Surface: String, CaseIterable, Sendable {
        case swiftVerified
        case swiftUnverified
        case lowLevel

        func apply(properties: [StructuredPropertyEntry], to url: URL) throws {
            switch self {
            case .swiftVerified, .swiftUnverified:
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(properties: properties),
                    to: url,
                    includeProperties: true,
                    verifyAfterWrite: self == .swiftVerified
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

    struct RejectionCase: Sendable {
        let operation: Operation
        let surface: Surface
    }

    static let rejectionCases = Operation.allCases.flatMap { operation in
        Surface.allCases.map { RejectionCase(operation: operation, surface: $0) }
    }

    private static func seed(_ url: URL) throws {
        try TagLibMetadataManager.applyMetadataPatch(.init(fields: [
            .year: .remove,
            .standaloneDate: .remove,
            .originalReleaseDate: .remove,
        ]), to: url)
        try TagLibMetadataManager.writeStructuredMetadataWithVerification(.init(asfAttributes: [
            .init(key: "WM/Year", type: "string", value: "2001"),
            .init(key: "DATE", type: "string", value: "2001-02-03"),
            .init(key: "X-KEEP", type: "string", value: "Keep"),
        ]), to: url)
    }

    private static func attributes(_ url: URL) throws -> [IndependentASF.Attribute] {
        try IndependentASF.attributes(Data(contentsOf: url))
    }

    private static func value(_ attributes: [IndependentASF.Attribute], _ name: String) -> [Data] {
        attributes.filter { $0.name == name }.map(\.value)
    }

    private static func expectSeed(_ attributes: [IndependentASF.Attribute]) {
        #expect(value(attributes, "WM/Year") == [IndependentASF.text("2001")])
        #expect(value(attributes, "DATE") == [IndependentASF.text("2001-02-03")])
        #expect(value(attributes, "X-KEEP") == [IndependentASF.text("Keep")])
    }

    private static func expectRejection(_ surface: Surface, properties: [StructuredPropertyEntry], at url: URL) {
        do {
            try surface.apply(properties: properties, to: url)
            Issue.record("\(surface.rawValue) unexpectedly accepted an ASF structured date property")
        } catch TagLibManagerError.unsupportedWritePolicy(let reason) {
            #expect(reason == Self.rejectionReason)
        } catch let error as NSError {
            #expect(error.domain == "TagLibMetadataExtractor")
            #expect(error.code == 243)
            #expect(error.localizedDescription.contains("ASF structured YEAR and DATE"))
        }
    }

    @Test(arguments: rejectionCases)
    func explicitDatePropertyRejectsWithoutMutation(_ testCase: RejectionCase) throws {
        try HardeningFixture.withCopy("wma", name: "testAudioFile") { url in
            try Self.seed(url)
            let beforeBytes = try Data(contentsOf: url)
            let beforeAttributes = try Self.attributes(url)
            let beforeHeader = try IndependentASF.headerState(beforeBytes)
            Self.expectSeed(beforeAttributes)

            Self.expectRejection(testCase.surface, properties: testCase.operation.properties, at: url)

            #expect(try Data(contentsOf: url) == beforeBytes)
            let afterAttributes = try Self.attributes(url)
            Self.expectSeed(afterAttributes)
            let afterHeader = try IndependentASF.headerState(try Data(contentsOf: url))
            #expect(afterHeader.tail == beforeHeader.tail)
        }
    }

    @Test(arguments: Surface.allCases)
    func omittedDatesSurviveUnrelatedStructuredProperty(_ surface: Surface) throws {
        try HardeningFixture.withCopy("wma", name: "testAudioFile") { url in
            try Self.seed(url)
            let beforeBytes = try Data(contentsOf: url)
            let beforeAttributes = try Self.attributes(url)
            Self.expectSeed(beforeAttributes)

            try surface.apply(
                properties: [.init(key: "COMMENT", values: ["Changed"])],
                to: url
            )

            #expect(try Data(contentsOf: url) != beforeBytes)
            let afterAttributes = try Self.attributes(url)
            Self.expectSeed(afterAttributes)
        }
    }
}
