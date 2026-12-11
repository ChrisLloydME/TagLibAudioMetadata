import Foundation
import Testing
@testable import TagLibAudioMetadata

struct XMCommentSlotsTests {
    private final class StageFlag: @unchecked Sendable {
        var staged = false
    }

    @Test func typedCommentFillsNativeSlotsAndReadsBack() throws {
        try ContractFixture.withCopy("xm") { url in
            let original = try Data(contentsOf: url)
            let firstSlots = [861, 1204, 1507, 1850]
            #expect(original[861..<877] == Data("Instrument names".utf8))
            #expect(original[1138..<1144] == Data("Sample".utf8))
            func check(_ text: String, lines: [Data]) throws {
                let bytes = try Data(contentsOf: url)
                #expect(bytes.count == original.count)
                for (index, offset) in firstSlots.enumerated() {
                    let line = index < lines.count ? lines[index] : Data()
                    #expect(bytes[offset..<(offset + 22)] == line + Data(repeating: 0, count: 22 - line.count))
                }
                #expect(bytes[1138..<1160] == Data(repeating: 0, count: 22))
                #expect(bytes[118..<(firstSlots[0] - 4)] == original[118..<(firstSlots[0] - 4)])
                let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
                let padding = String(repeating: "\n", count: 133 - max(1, lines.count))
                #expect(snapshot.basic.comment == text)
                #expect(snapshot.raw.properties.first { $0.key == "COMMENT" }?.values == [text + padding])
            }

            try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.comment: .text("Short comment")]), to: url)
            try check("Short comment", lines: [Data("Short comment".utf8)])
            try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.comment: .text("Café\n\nLast")]), to: url)
            try check("Café\n\nLast", lines: [Data([67, 97, 102, 233]), Data(), Data("Last".utf8)])
            try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.comment: .remove]), to: url)
            try check("", lines: [])
        }
    }

    @Test func rejectsUnrepresentableTextBeforeStaging() throws {
        try ContractFixture.withCopy("xm") { url in
            let bytes = try Data(contentsOf: url)
            let stage = StageFlag()
            let invalid = [
                String(repeating: "A", count: 23),
                Array(repeating: "line", count: 134).joined(separator: "\n"),
                "Unencodable 🎵",
                "Read as a space ÿ",
            ]
            try MetadataFileTransaction.$willStageForTesting.withValue({ _ in stage.staged = true }) {
                for value in invalid {
                    do {
                        try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.comment: .text(value)]), to: url)
                        Issue.record("XM accepted text that the slots cannot retain")
                    } catch TagLibManagerError.unsupportedWritePolicy {}
                }
            }
            #expect(!stage.staged)
            #expect(try Data(contentsOf: url) == bytes)
        }
    }
}
