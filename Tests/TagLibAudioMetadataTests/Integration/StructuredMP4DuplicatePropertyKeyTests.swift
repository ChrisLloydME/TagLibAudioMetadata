import Foundation
import Testing
import CTagLibBridge
@testable import TagLibAudioMetadata

/// C-06 coverage: Structured MP4 writes must reject duplicate normalized
/// property keys before staging across both Swift (verify on/off) and Bridge
/// entry points, while preserving legitimate multi-value single entries.
struct StructuredMP4DuplicatePropertyKeyTests {
    private final class StageFlag: @unchecked Sendable {
        var staged = false
    }

    struct DuplicateCase: Sendable, CustomTestStringConvertible {
        let label: String
        let firstKey: String
        let firstValues: [String]
        let secondKey: String
        let secondValues: [String]

        var testDescription: String { label }
    }

    private static let duplicateCases: [DuplicateCase] = [
        .init(label: "exact-overflow-then-valid", firstKey: "TVEPISODE", firstValues: ["2147483648"], secondKey: "TVEPISODE", secondValues: ["1"]),
        .init(label: "case-variant-overflow-then-valid", firstKey: "tvepisode", firstValues: ["2147483648"], secondKey: "TVEPISODE", secondValues: ["1"]),
        .init(label: "whitespace-variant-overflow-then-valid", firstKey: " TVEPISODE ", firstValues: ["2147483648"], secondKey: "TVEPISODE", secondValues: ["1"]),
        .init(label: "mixed-case-and-whitespace-valid-values", firstKey: " artist ", firstValues: ["First"], secondKey: "ARTIST", secondValues: ["Second"]),
    ]

    @Test(arguments: duplicateCases, [true, false])
    func swiftStructuredRejectsDuplicateNormalizedPropertyKeysBeforeStaging(
        _ testCase: DuplicateCase,
        _ verifyAfterWrite: Bool
    ) throws {
        try ContractFixture.withCopy("m4a") { url in
            let original = try Data(contentsOf: url)
            let metadata = StructuredMetadata(properties: [
                .init(key: testCase.firstKey, values: testCase.firstValues),
                .init(key: testCase.secondKey, values: testCase.secondValues),
            ])

            let stageFlag = StageFlag()
            MetadataFileTransaction.$willStageForTesting.withValue({ _ in stageFlag.staged = true }) {
                #expect(throws: (any Error).self) {
                    try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                        metadata,
                        to: url,
                        includeProperties: true,
                        verifyAfterWrite: verifyAfterWrite
                    )
                }
            }
            #expect(stageFlag.staged == false)
            #expect(try Data(contentsOf: url) == original)
        }
    }

    @Test(arguments: duplicateCases)
    func bridgeStructuredRejectsDuplicateNormalizedPropertyKeys(_ testCase: DuplicateCase) throws {
        try ContractFixture.withCopy("m4a") { url in
            let original = try Data(contentsOf: url)
            let payload: [String: NSObject] = [
                "properties": [
                    ["key": testCase.firstKey, "values": testCase.firstValues],
                    ["key": testCase.secondKey, "values": testCase.secondValues],
                ] as NSArray,
            ]

            #expect(throws: (any Error).self) {
                try TagLibMetadataExtractor.writeStructuredMetadata(payload, to: url)
            }
            #expect(try Data(contentsOf: url) == original)
        }
    }

    @Test(arguments: [true, false])
    func singleEntryMultiValuePropertyRemainsAllowed(_ verifyAfterWrite: Bool) throws {
        try ContractFixture.withCopy("m4a") { url in
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                StructuredMetadata(properties: [
                    .init(key: "ARTIST", values: ["Artist One", "Artist Two"]),
                ]),
                to: url,
                includeProperties: true,
                verifyAfterWrite: verifyAfterWrite
            )
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            let artistEntry = snapshot.raw.properties.first { $0.key == "ARTIST" }
            #expect(artistEntry?.values == ["Artist One", "Artist Two"])
        }
    }
}
