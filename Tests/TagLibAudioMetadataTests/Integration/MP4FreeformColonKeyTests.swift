import Foundation
import Testing
import CTagLibBridge
import TagLibAudioMetadata

/// Regression coverage for F-14 colon-containing MP4 freeform keys. The
/// structured writer must address the exact `----:<mean>:<name>` key, preserve
/// its spelling and sibling atoms, and keep unsupported binary freeforms
/// inspection-only.
struct MP4FreeformColonKeyTests {
    private static let prefix = "----:com.apple.iTunes:"
    private static let target = prefix + "foo:bar:baz"
    private static let caseSibling = prefix + "foo:Bar:baz"
    private static let otherNamespace = "----:com.example.custom:foo:bar:baz"
    private static let binaryKey = prefix + "BIN:ARY"

    private func withSeededM4A(_ body: (URL) throws -> Void) throws {
        try ContractFixture.withCopy("m4a") { url in
            try ContractMP4Seed.seed([
                .init(key: "\u{00A9}nam", value: .text("Track")),
                .init(key: Self.target, value: .text("Original")),
                .init(key: Self.caseSibling, value: .text("CaseSibling")),
                .init(key: Self.otherNamespace, value: .text("OtherNamespace")),
                .init(key: Self.binaryKey, value: .binary(Data([0xDE, 0xAD, 0xBE, 0xEF]))),
                .init(key: "\u{00A9}alb", value: .text("Album")),
            ], to: url)
            try body(url)
        }
    }

    private func ilstOrder(_ url: URL) throws -> [String] {
        let data = try ContractFixture.bytes(url)
        let top = try ContractMP4Oracle.atoms(data, 0..<data.count)
        guard let moov = top.first(where: { $0.type == "moov" }),
              let udta = try ContractMP4Oracle.atoms(data, moov.payload).first(where: { $0.type == "udta" }),
              let meta = try ContractMP4Oracle.atoms(data, udta.payload).first(where: { $0.type == "meta" }),
              let ilst = try ContractMP4Oracle.atoms(
                  data, (meta.payload.lowerBound + 4)..<meta.payload.upperBound
              ).first(where: { $0.type == "ilst" }) else {
            return []
        }
        var keys: [String] = []
        for item in try ContractMP4Oracle.atoms(data, ilst.payload) {
            var key = item.type
            if key == "----" {
                let fields = try ContractMP4Oracle.atoms(data, item.payload)
                guard let meanField = fields.first(where: { $0.type == "mean" }),
                      let nameField = fields.first(where: { $0.type == "name" }) else {
                    continue
                }
                let mean = String(
                    data: data[(meanField.payload.lowerBound + 4)..<meanField.payload.upperBound],
                    encoding: .utf8
                ) ?? ""
                let name = String(
                    data: data[(nameField.payload.lowerBound + 4)..<nameField.payload.upperBound],
                    encoding: .utf8
                ) ?? ""
                key += ":\(mean):\(name)"
            }
            keys.append(key)
        }
        return keys
    }

    private func expectSiblingsUnchanged(
        _ after: ContractMP4Oracle,
        _ before: ContractMP4Oracle,
        order expectedOrder: [String],
        at url: URL
    ) throws {
        for key in [Self.caseSibling, Self.otherNamespace, Self.binaryKey, "\u{00A9}nam", "\u{00A9}alb"] {
            #expect(after.items[key] == before.items[key], "Untouched sibling \(key) changed")
        }
        #expect(try ilstOrder(url) == expectedOrder)
        #expect(after.audio == before.audio)
    }

    @Test func structuredUpdateAddressesExactColonKeyAndPreservesSiblings() throws {
        try withSeededM4A { url in
            let before = try ContractMP4Oracle.read(url)
            let beforeOrder = try ilstOrder(url)
            #expect(try before.text(Self.target) == "Original")

            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                StructuredMetadata(mp4Atoms: [
                    .init(key: Self.target, type: "stringList", values: ["Updated"]),
                ]),
                to: url,
                expectedVersion: try TagLibMetadataManager.fileVersion(at: url)
            )

            let after = try ContractMP4Oracle.read(url)
            #expect(try after.text(Self.target) == "Updated")
            try expectSiblingsUnchanged(after, before, order: beforeOrder, at: url)
        }
    }

    @Test func structuredRemovalAddressesExactColonKeyAndPreservesSiblings() throws {
        try withSeededM4A { url in
            let before = try ContractMP4Oracle.read(url)
            let beforeOrder = try ilstOrder(url)

            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                StructuredMetadata(mp4Atoms: [
                    .init(key: Self.target, type: "stringList", remove: true),
                ]),
                to: url,
                expectedVersion: try TagLibMetadataManager.fileVersion(at: url)
            )

            let after = try ContractMP4Oracle.read(url)
            #expect(after.items[Self.target] == nil)
            try expectSiblingsUnchanged(
                after,
                before,
                order: beforeOrder.filter { $0 != Self.target },
                at: url
            )
        }
    }

    @Test func structuredInsertCreatesExactColonKeyWithoutNormalizingName() throws {
        try withSeededM4A { url in
            let before = try ContractMP4Oracle.read(url)
            let beforeOrder = try ilstOrder(url)
            let newKey = Self.prefix + "New:Key:Part"

            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                StructuredMetadata(mp4Atoms: [
                    .init(key: newKey, type: "stringList", values: ["Created"]),
                ]),
                to: url,
                expectedVersion: try TagLibMetadataManager.fileVersion(at: url)
            )

            let after = try ContractMP4Oracle.read(url)
            #expect(try after.text(newKey) == "Created")
            #expect(after.items[Self.target] == before.items[Self.target])
            try expectSiblingsUnchanged(
                after,
                before,
                order: beforeOrder + [newKey],
                at: url
            )
        }
    }

    @Test func unsupportedBinaryFreeformRemainsInspectionOnly() throws {
        try withSeededM4A { url in
            let beforeBytes = try ContractFixture.bytes(url)
            let structured = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            let binary = try #require(structured.mp4Atoms.first { $0.key == Self.binaryKey })
            #expect(binary.type == "byteVectorList")

            #expect(throws: (any Error).self) {
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    StructuredMetadata(mp4Atoms: [binary]),
                    to: url,
                    expectedVersion: try TagLibMetadataManager.fileVersion(at: url)
                )
            }
            #expect(try ContractFixture.bytes(url) == beforeBytes)
        }
    }

    @Test func lowLevelBridgeAddressesExactColonKey() throws {
        try withSeededM4A { url in
            let before = try ContractMP4Oracle.read(url)
            let beforeOrder = try ilstOrder(url)

            let atoms: [[String: NSObject]] = [[
                "key": Self.target as NSString,
                "type": "stringList" as NSString,
                "values": ["BridgeUpdated"] as NSArray,
            ]]
            try TagLibMetadataExtractor.writeStructuredMetadata(
                ["mp4Atoms": atoms.map { $0 as NSDictionary } as NSArray],
                to: url
            )

            let after = try ContractMP4Oracle.read(url)
            #expect(try after.text(Self.target) == "BridgeUpdated")
            try expectSiblingsUnchanged(after, before, order: beforeOrder, at: url)
        }
    }
}
