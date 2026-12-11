import Foundation
import Testing
import CTagLibBridge
@testable import TagLibAudioMetadata

struct TrackerCommentTests {
    enum Layout: String, CaseIterable, Sendable {
        case s3m, it, itMessage

        var ext: String { self == .s3m ? "s3m" : "it" }
        var fixture: String { self == .itMessage ? "tracker-message" : "tracker-slots" }
        var names: [Range<Int>] { self == .s3m ? [176..<204, 256..<284] : [256..<282, 820..<846] }
        var message: Range<Int>? { self == .itMessage ? 880..<904 : nil }
        var title: Range<Int> { self == .s3m ? 0..<28 : 4..<30 }
    }

    private final class StageFlag: @unchecked Sendable {
        var staged = false
    }

    @Test(arguments: Layout.allCases)
    func typedAndBasicCommentsClearNativeSlotsAndErase(_ layout: Layout) throws {
        try ContractFixture.withCopy(layout.ext, name: layout.fixture) { url in
            let original = try Data(contentsOf: url)
            let originalComment = layout == .s3m ? "Sample A\nSample B"
                : "Instrument A\nSample B" + (layout.message == nil ? "" : "\nOriginal song message")
            #expect(try TagLibMetadataExtractor.extractMetadata(from: url).comment == originalComment)
            func check(_ lines: [Data], message: Data = Data(), erased: Bool = false) throws {
                let bytes = try Data(contentsOf: url)
                #expect(bytes.count == original.count)
                for (index, range) in layout.names.enumerated() {
                    let value = index < lines.count ? lines[index] : Data()
                    #expect(bytes[range] == value + Data(repeating: 0, count: range.count - value.count))
                }
                if let range = layout.message {
                    #expect(bytes[range] == message + Data(repeating: 0, count: range.count - message.count))
                }
                if erased { #expect(bytes[layout.title].allSatisfy { $0 == 0 }) }
                var compared = bytes
                for range in layout.names + [layout.message].compactMap({ $0 }) + (erased ? [layout.title] : []) {
                    compared.replaceSubrange(range, with: original[range])
                }
                #expect(compared == original)
            }

            let comment = layout.message == nil ? "Café\nSecond" : "Café\nSecond\nSong\nmessage"
            try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.comment: .text(comment)]), to: url)
            try check([Data([67, 97, 102, 233]), Data("Second".utf8)],
                      message: layout.message == nil ? Data() : Data("Song\rmessage".utf8))
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).comment == comment)

            try TagLibMetadataManager.updateBasicMetadata(at: url) { $0.comment = "Basic comment" }
            try check([Data("Basic comment".utf8)])
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).comment == "Basic comment")

            try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.comment: .remove]), to: url)
            try check([])
            #expect(try TagLibMetadataExtractor.extractMetadata(from: url).comment == nil)
            try TagLibMetadataManager.updateBasicMetadata(at: url) { $0.comment = "First\nLast" }
            try TagLibMetadataManager.updateBasicMetadata(at: url) { $0.comment = "" }
            try check([])

            try original.write(to: url)
            let result = try TagLibMetadataManager.eraseAllMetadataWithVerification(from: url)
            try check([], erased: true)
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).comment.isEmpty)
            #expect(result.warnings.contains { $0.contains("structural placeholders") && $0.contains("TRACKERNAME") })
        }
    }

    @Test func oversizedITMessageRejectsBeforeStaging() throws {
        try ContractFixture.withCopy("it", name: "tracker-message") { url in
            let original = try Data(contentsOf: url)
            let stage = StageFlag()
            try MetadataFileTransaction.$willStageForTesting.withValue({ _ in stage.staged = true }) {
                do {
                    try TagLibMetadataManager.updateBasicMetadata(at: url) {
                        $0.comment = "Name\nSample\n" + String(repeating: "x", count: 24)
                    }
                    Issue.record("IT accepted a message larger than its embedded allocation")
                } catch TagLibManagerError.unsupportedWritePolicy {}
            }
            #expect(!stage.staged)
            #expect(try Data(contentsOf: url) == original)
        }
    }
}
