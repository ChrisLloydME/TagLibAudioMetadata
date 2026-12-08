import Foundation
import Testing
import TagLibAudioMetadata

/// Regression coverage for the MP4 BPM preflight. The native `tmpo` handler
/// is a signed 16-bit integer, while the schema-wide text range is wider.
struct MP4BPMRangeTests {
    private static let mp4Maximum = Int(Int16.max)

    @Test(arguments: [0, 1, 32767])
    func mp4BPMAcceptsCodecBoundaries(_ value: Int) throws {
        try ContractFixture.withCopy("m4a") { url in
            try TagLibMetadataManager.applyMetadataPatch(
                MetadataPatch(fields: [.bpm: .integer(value)]),
                to: url
            )
            let oracle = try ContractMP4Oracle.read(url)
            #expect(try oracle.integer("tmpo") == value)
            #expect(oracle.values["tmpo"]?.first?.count == 2)
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).bpm == value)
        }
    }

    @Test(arguments: [32768, 65535, Int(Int32.max)])
    func mp4BPMOverflowFailsTypedPreflightWithoutMutation(_ value: Int) throws {
        try ContractFixture.withCopy("m4a") { url in
            let before = try ContractFixture.bytes(url)
            #expect(throws: MetadataPatchValidationError.integerOutOfRange(
                field: .bpm, minimum: 0, maximum: Self.mp4Maximum, actual: value
            )) {
                try TagLibMetadataManager.applyMetadataPatch(
                    MetadataPatch(fields: [
                        .title: .text("Must not commit"),
                        .bpm: .integer(value),
                    ]),
                    to: url
                )
            }
            #expect(try ContractFixture.bytes(url) == before)
        }
    }

    @Test(arguments: [32768, Int(Int32.max)])
    func mp4BPMOverflowFailsBasicPreflightWithoutMutation(_ value: Int) throws {
        try ContractFixture.withCopy("m4a") { url in
            let before = try ContractFixture.bytes(url)
            let expected = MetadataPatchValidationError.integerOutOfRange(
                field: .bpm, minimum: 0, maximum: Self.mp4Maximum, actual: value
            )
            #expect(throws: expected) {
                try TagLibMetadataManager.updateBasicMetadata(at: url) {
                    $0.bpm = value
                }
            }
            #expect(throws: expected) {
                var basic = try TagLibMetadataManager.readMetadataResult(from: url)
                basic.bpm = value
                try TagLibMetadataManager.replaceBasicMetadata(basic, to: url)
            }
            #expect(try ContractFixture.bytes(url) == before)
        }
    }

    @Test(arguments: [32767, 32768])
    func structuredBPMVerificationDisabledStillEnforcesMP4Range(_ value: Int) throws {
        try ContractFixture.withCopy("m4a") { url in
            let before = try ContractFixture.bytes(url)
            let write = {
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(properties: [
                        .init(key: "BPM", values: [String(value)]),
                    ]),
                    to: url,
                    includeProperties: true,
                    verifyAfterWrite: false
                )
            }
            if value <= Self.mp4Maximum {
                _ = try write()
                #expect(try ContractMP4Oracle.read(url).integer("tmpo") == value)
            } else {
                #expect(throws: (any Error).self) { try write() }
                #expect(try ContractFixture.bytes(url) == before)
            }
        }
    }

    @Test(arguments: ["flac", "wma"])
    func nonMP4BPMFallsBackToTheWiderSchemaRange(_ ext: String) throws {
        try ContractFixture.withCopy(ext) { url in
            try TagLibMetadataManager.applyMetadataPatch(
                MetadataPatch(fields: [.bpm: .integer(32768)]),
                to: url
            )
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).bpm == 32768)
        }
    }
}
