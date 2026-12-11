import Foundation
import os
import Testing
import CTagLibBridge
import CTagLibBridgeInternalAPI
import TagLibAudioMetadata

/// R21/F-12: a FIFO with an Ogg extension must be rejected before any
/// process-wide TagLib guard or blocking Ogg probe, and a regular Ogg file must
/// remain readable afterwards.
struct F12NonregularReadTests {
    @Test(arguments: ["file://", "file://host"])
    func pathlessFileURLsReturnBridgeErrors(_ address: String) throws {
        let url = try #require(URL(string: address))
        #expect(url.isFileURL)
        let operations: [() throws -> Void] = [
            { _ = try TagLibMetadataExtractor.extractMetadata(from: url) },
            { _ = try TagLibMetadataExtractor.primaryID3v2Version(at: url) },
            { _ = try TagLibMetadataExtractor.dumpMetadataText(from: url) },
            { try TagLibMetadataExtractor.writeMetadata(TagLibAudioMetadata(), to: url) },
            { try TagLibMetadataExtractor.writeRawPropertyMap([:], to: url) },
            { try TagLibMetadataExtractor.writeRawPropertyMapValues([:], to: url) },
            { try TagLibMetadataExtractor.writeTrackNumberText("1", discNumberText: nil, to: url) },
        ]
        for operation in operations {
            do {
                try operation()
                Issue.record("A pathless file URL was accepted")
            } catch {
                let bridgeError = error as NSError
                #expect(bridgeError.domain == "TagLibMetadataExtractor")
                #expect([9100, 9204].contains(bridgeError.code))
            }
        }
    }

    private static func bounded<T: Sendable>(_ operation: @escaping @Sendable () async -> T) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await operation() }
            group.addTask {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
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

        let lowResult = await Self.bounded {
            (try? TagLibMetadataExtractor.dumpMetadataText(from: fifo)) ?? ""
        }
        #expect(lowResult == "")

        let swiftResult = await Self.bounded {
            TagLibMetadataManager.bestEffortRawMetadataText(from: fifo) ?? ""
        }
        #expect(swiftResult == "")

        let projectionsAvailable = await Self.bounded {
            (try? TagLibMetadataExtractor.metadataProjections(for: fifo, options: .basic)) != nil
        }
        #expect(projectionsAvailable == false)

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

    @Test func writePreflightsRejectNonregularTargetsBeforeOpeningThem() throws {
        try HardeningFixture.withCopy("wma", name: "testAudioFile") { regular in
            let directory = regular.deletingLastPathComponent()
            let original = try Data(contentsOf: regular)
            let missing = directory.appendingPathComponent("missing.wma")
            let link = directory.appendingPathComponent("link.wma")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: regular)
            for url in [missing, link] {
                Self.expectASFRejection(at: url)
                do {
                    try TagLibMetadataExtractor.writeRawPropertyMap(["TITLE": "Edit"], to: url)
                    Issue.record("Low-Level write accepted a nonregular destination")
                } catch {
                    #expect((error as NSError).code == 9101)
                }
            }

            let writes: [(String, @Sendable (URL) throws -> Void)] = [
                ("wma", { _ = try TagLibMetadataManager.applyRawMetadataPatch(
                    RawMetadataPatch(valuesToSet: ["TITLE": ["Edit"]]), to: $0
                ) }),
                ("wma", { try TagLibMetadataExtractor.writeRawPropertyMap(["TITLE": "Edit"], to: $0) }),
                ("wma", { try TagLibMetadataExtractor.writeStructuredMetadata(
                    ["properties": [["key": "TITLE", "values": ["Edit"]]] as NSArray], to: $0
                ) }),
                ("flac", { try TagLibMetadataExtractor.writeRawPropertyMap(["TITLE": "Edit"], to: $0) }),
                ("xm", { try TagLibMetadataExtractor.writeRawPropertyMap(["COMMENT": "Edit"], to: $0) }),
                ("wv", { try TagLibMetadataExtractor.writeRawPropertyMapValues([:], to: $0) })
            ]
            for (index, entry) in writes.enumerated() {
                let (ext, write) = entry
                let fifo = directory.appendingPathComponent("pipe-\(index).\(ext)")
                try #require(Darwin.mkfifo(fifo.path, 0o600) == 0)
                let started = DispatchSemaphore(value: 0)
                let finished = DispatchSemaphore(value: 0)
                let errorCode = OSAllocatedUnfairLock(initialState: Optional<Int>.none)
                // A dedicated thread keeps the timeout independent of the
                // parallel Swift Testing and dispatch executors.
                Thread.detachNewThread {
                    started.signal()
                    defer { finished.signal() }
                    do {
                        try write(fifo)
                    } catch let TagLibManagerError.operationFailedWithUnderlying(error) {
                        errorCode.withLock { $0 = (error as NSError).code }
                    } catch {
                        errorCode.withLock { $0 = (error as NSError).code }
                    }
                }
                started.wait()
                if finished.wait(timeout: .now() + .seconds(10)) == .timedOut {
                    // Release a blocking FIFO reader so a regression does not
                    // keep the test runner's TagLib mutex locked.
                    let writer = Darwin.open(fifo.path, O_WRONLY | O_NONBLOCK)
                    if writer >= 0 { Darwin.close(writer) }
                    Issue.record("Write preflight blocked on \(fifo.lastPathComponent)")
                    return
                }
                #expect(errorCode.withLock { $0 } == (index == 0 ? 1003 : 9101))
            }
            _ = try TagLibMetadataManager.readSnapshot(from: regular)
            #expect(try Data(contentsOf: regular) == original)
        }
    }

    private static func expectASFRejection(at url: URL) {
        do {
            try TagLibMetadataManager.applyRawMetadataPatch(
                RawMetadataPatch(valuesToSet: ["TITLE": ["Edit"]]), to: url
            )
            Issue.record("Facade write accepted a nonregular destination")
        } catch let TagLibManagerError.operationFailedWithUnderlying(error) {
            #expect((error as NSError).code == 1003)
        } catch {
            Issue.record("Unexpected preflight error: \(error)")
        }
    }
}
