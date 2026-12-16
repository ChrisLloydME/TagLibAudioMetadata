import Foundation
import TagLibAudioMetadata
import Testing

struct SnapshotNumberingInventoryTests {
    enum Layout: CaseIterable {
        case standard, equivalentAlias, recovered, ambiguous, malformed, absent
    }

    @Test(arguments: Layout.allCases)
    func snapshotInventoryMatchesURLInventory(_ layout: Layout) throws {
        try ContractFixture.withCopy("m4a") { url in
            let expected: MetadataNumberComponentState
            let total: Int
            let alias: String?
            switch layout {
            case .standard: (expected, total, alias) = (.native, 12, nil)
            case .equivalentAlias: (expected, total, alias) = (.native, 12, "012")
            case .recovered: (expected, total, alias) = (.recoveredLegacy, 0, "12")
            case .ambiguous: (expected, total, alias) = (.ambiguous, 13, "12")
            case .malformed: (expected, total, alias) = (.invalid, 0, "twelve")
            case .absent: (expected, total, alias) = (.absent, 0, nil)
            }
            var items: [ContractMP4Item] = [.init(key: "©nam", value: .text("Numbering fixture"))]
            if layout != .absent {
                items += [
                    .init(key: "trkn", value: .intPair(first: 3, second: total)),
                    .init(key: "disk", value: .intPair(first: 3, second: total)),
                ]
            }
            if let alias {
                items += [
                    .init(key: "----:com.apple.iTunes:TRACKTOTAL", value: .text(alias)),
                    .init(key: "----:com.apple.iTunes:DISCTOTAL", value: .text(alias)),
                ]
            }
            try ContractMP4Seed.seed(items, to: url)
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            let inventory = snapshot.numberingInventory
            #expect(inventory == (try TagLibMetadataManager.numberingInventory(at: url)))
            #expect(inventory.fileVersion == snapshot.fileVersion)
            for group in [inventory.track, inventory.disc] {
                #expect(group.number.state == (layout == .absent ? .absent : .native))
                #expect(group.total.state == expected)
                #expect(group.total.candidates == (alias.map { [$0] } ?? []))
            }
        }
    }

    @Test func snapshotInventoryRemainsAvailableAfterSourceIsRemoved() throws {
        try ContractFixture.withCopy("flac") { url in
            try TagLibMetadataManager.applyMetadataPatch(
                .init(fields: [.track: .integer(3), .trackTotal: .integer(12), .disc: .integer(2)]),
                to: url
            )
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
            let expected = try TagLibMetadataManager.numberingInventory(at: url)
            try FileManager.default.removeItem(at: url)
            #expect(throws: TagLibManagerError.self) {
                try TagLibMetadataManager.numberingInventory(at: url)
            }
            #expect(snapshot.numberingInventory == expected)
            #expect(snapshot.numberingInventory.track.total.nativeValue == 12)
            #expect(snapshot.numberingInventory.disc.number.nativeValue == 2)
        }
    }
}
