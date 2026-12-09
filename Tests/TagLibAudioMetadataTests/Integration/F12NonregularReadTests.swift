import Foundation
import Testing
import CTagLibBridge
import TagLibAudioMetadata

/// R21/F-12: a FIFO with an Ogg extension must be rejected before any
/// process-wide TagLib guard or blocking Ogg probe, and a regular Ogg file must
/// remain readable afterwards.
struct F12NonregularReadTests {
    private static func bounded<T: Sendable>(_ operation: @escaping @Sendable () async -> T) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await operation() }
            group.addTask {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                return nil
            }
            let result = await group.next() ?? nil
            group.cancelAll()
            return result
        }
    }

    @Test func fifoIsRejectedPromptlyAndRegularOggStillReads() async throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("FIFO-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fifo = directory.appendingPathComponent("pipe.ogg")
        guard Darwin.mkfifo(fifo.path, 0o600) == 0 else {
            Issue.record("Could not create FIFO")
            return
        }

        let lowStart = Date()
        let lowResult = await Self.bounded {
            (try? TagLibMetadataExtractor.dumpMetadataText(from: fifo)) ?? ""
        }
        #expect(lowResult == "")
        #expect(Date().timeIntervalSince(lowStart) < 1.5)

        let swiftStart = Date()
        let swiftResult = await Self.bounded {
            TagLibMetadataManager.bestEffortRawMetadataText(from: fifo) ?? ""
        }
        #expect(swiftResult == "")
        #expect(Date().timeIntervalSince(swiftStart) < 1.5)

        let projectionStart = Date()
        let projectionsAvailable = await Self.bounded {
            (try? TagLibMetadataExtractor.metadataProjections(for: fifo, options: .basic)) != nil
        }
        #expect(projectionsAvailable == false)
        #expect(Date().timeIntervalSince(projectionStart) < 1.5)

        let regular = directory.appendingPathComponent("regular.ogg")
        try FileManager.default.copyItem(
            at: try HardeningFixture.url("ogg", name: "testAudioFile"),
            to: regular
        )
        #expect(TagLibMetadataManager.bestEffortRawMetadataText(from: regular) != nil)
        do {
            let basic = try TagLibMetadataManager.readMetadataResult(from: regular)
            #expect(basic.format == "Vorbis")
        } catch {
            Issue.record("Regular Ogg read failed: \(error)")
        }
    }
}
