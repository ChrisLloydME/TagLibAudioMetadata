import Darwin
import Dispatch
import Foundation
import XCTest
@testable import TagLibAudioMetadata
import CTagLibBridge
import CTagLibBridgeInternalAPI

final class SameFileTransactionTests: XCTestCase {
    func testBothEnginesStandardizeDestinationBeforePinningParent() throws {
        let url = try copyFixture("flac")
        let directory = url.deletingLastPathComponent()
        let dotted = URL(fileURLWithPath: directory.path + "/missing/.././" + url.lastPathComponent)
        XCTAssertTrue(dotted.path.contains("/missing/.././"))
        let version = try TagLibMetadataManager.fileVersion(at: url)
        try MetadataFileTransaction.withAtomicFileMutation(at: dotted, expectedVersion: version) { staged in
            try TagLibMetadataExtractor.applyPropertyMapValuesInPlace(
                ["TITLE": ["Swift transaction"]], removingKeys: [], to: staged
            )
        }
        XCTAssertEqual(try TagLibMetadataManager.readMetadataResult(from: url).title, "Swift transaction")
        var bridgeError: NSError?
        let succeeded = PerformAtomicTagLibMutation(dotted, &bridgeError, "Title write") { staged, error in
            do {
                try TagLibMetadataExtractor.applyPropertyMapValuesInPlace(
                    ["TITLE": ["Bridge transaction"]], removingKeys: [], to: staged
                )
                return true
            } catch let failure {
                error?.pointee = failure as NSError
                return false
            }
        }
        XCTAssertTrue(succeeded, String(describing: bridgeError))
        XCTAssertEqual(try TagLibMetadataManager.readMetadataResult(from: url).title, "Bridge transaction")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: directory.path), [url.lastPathComponent])
    }

    func testCommitAndFlushUsePinnedParentWhenPathMovesAfterValidation() throws {
        let url = try copyFixture("flac")
        let directory = url.deletingLastPathComponent()
        let moved = directory.appendingPathExtension("moved")
        let movedURL = moved.appendingPathComponent(url.lastPathComponent)
        defer { try? FileManager.default.removeItem(at: moved) }
        let originalBytes = try Data(contentsOf: url)
        try MetadataFileTransaction.withAtomicFileMutation(at: url, directorySync: { descriptor in
            var flushed = stat()
            var committed = stat()
            XCTAssertEqual(fstat(descriptor, &flushed), 0)
            XCTAssertEqual(lstat(moved.path, &committed), 0)
            XCTAssertEqual(flushed.st_ino, committed.st_ino)
            XCTAssertEqual(flushed.st_dev, committed.st_dev)
            return MetadataFileTransaction.fullSync(descriptor)
        }, afterFinalValidation: {
            try FileManager.default.moveItem(at: directory, to: moved)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
            try originalBytes.write(to: url)
        }) { staged in
            try TagLibMetadataExtractor.applyPropertyMapValuesInPlace(
                ["TITLE": ["Pinned parent"]], removingKeys: [], to: staged
            )
        }
        XCTAssertEqual(try Data(contentsOf: url), originalBytes)
        XCTAssertEqual(try TagLibMetadataManager.readMetadataResult(from: movedURL).title, "Pinned parent")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: moved.path), [url.lastPathComponent])
    }

    func testDestinationReplacementBeforeFinalValidationPreservesBothFiles() throws {
        let url = try copyFixture("flac")
        let parent = url.deletingLastPathComponent()
        let displaced = parent.appendingPathComponent("original.flac")
        let originalBytes = try Data(contentsOf: url)
        let replacementBytes = originalBytes + Data("External replacement".utf8)
        let version = try TagLibMetadataManager.fileVersion(at: url)
        XCTAssertThrowsError(
            try MetadataFileTransaction.withAtomicFileMutation(at: url, expectedVersion: version) { staged in
                try TagLibMetadataExtractor.applyPropertyMapValuesInPlace(
                    ["TITLE": ["Must not commit"]], removingKeys: [], to: staged
                )
                try FileManager.default.moveItem(at: url, to: displaced)
                try replacementBytes.write(to: url)
            }
        ) { error in
            guard case TagLibManagerError.fileChanged = error else {
                return XCTFail("Expected fileChanged, got \(error)")
            }
        }
        XCTAssertEqual(try Data(contentsOf: displaced), originalBytes)
        XCTAssertEqual(try Data(contentsOf: url), replacementBytes)
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: parent.path)),
                       Set([url.lastPathComponent, displaced.lastPathComponent]))
    }

    func testDirectBridgeRejectsMovedParentAndCleansPinnedStage() throws {
        let url = try copyFixture("flac")
        let directory = url.deletingLastPathComponent()
        let moved = directory.appendingPathExtension("moved")
        let movedURL = moved.appendingPathComponent(url.lastPathComponent)
        defer { try? FileManager.default.removeItem(at: moved) }
        let originalBytes = try Data(contentsOf: url)
        let replacementBytes = originalBytes + Data("External replacement".utf8)
        var bridgeError: NSError?
        var stageName: String?
        let succeeded = PerformAtomicTagLibMutation(url, &bridgeError, "Title write") { staged, error in
            do {
                try TagLibMetadataExtractor.applyPropertyMapValuesInPlace(
                    ["TITLE": ["Must not commit"]], removingKeys: [], to: staged
                )
                try FileManager.default.moveItem(at: directory, to: moved)
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
                try replacementBytes.write(to: url)
                // Leave a different entry at the old stage path to detect cleanup by pathname.
                try originalBytes.write(to: staged)
                stageName = staged.lastPathComponent
                return true
            } catch let failure {
                error?.pointee = failure as NSError
                return false
            }
        }
        XCTAssertFalse(succeeded)
        XCTAssertEqual(bridgeError?.domain, TagLibMetadataErrorDomain)
        XCTAssertEqual(bridgeError?.code, 9108)
        XCTAssertEqual(try Data(contentsOf: movedURL), originalBytes)
        XCTAssertEqual(try Data(contentsOf: url), replacementBytes)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: moved.path), [url.lastPathComponent])
        let replacementStage = directory.appendingPathComponent(try XCTUnwrap(stageName))
        XCTAssertEqual(try Data(contentsOf: replacementStage), originalBytes)
    }

    func testHardLinkCreatedDuringMutationPreventsCommit() throws {
        let url = try copyFixture("flac")
        let linkedURL = url.deletingLastPathComponent().appendingPathComponent("linked.flac")
        let originalBytes = try Data(contentsOf: url)

        XCTAssertThrowsError(
            try MetadataFileTransaction.withAtomicFileMutation(at: url) { mutationURL in
                try TagLibMetadataExtractor.applyPropertyMapValuesInPlace(
                    ["TITLE": ["Must not commit"]],
                    removingKeys: ["TITLE"],
                    to: mutationURL
                )
                try FileManager.default.linkItem(at: url, to: linkedURL)
            }
        ) { error in
            guard case TagLibManagerError.fileChanged = error else {
                return XCTFail("Expected fileChanged, got \(error)")
            }
        }

        XCTAssertEqual(try Data(contentsOf: url), originalBytes)
        XCTAssertEqual(try Data(contentsOf: linkedURL), originalBytes)
    }

    func testReplacementDoesNotChangeCoordinationLockThroughDirectoryAlias() throws {
        let url = try copyFixture("flac")
        let alias = url.deletingLastPathComponent().appendingPathComponent("directory-alias")
        try FileManager.default.createSymbolicLink(
            at: alias, withDestinationURL: url.deletingLastPathComponent()
        )
        let aliasedURL = alias.appendingPathComponent(url.lastPathComponent)
        let committed = DispatchSemaphore(value: 0)
        let releaseCommit = DispatchSemaphore(value: 0)
        let nextEntered = DispatchSemaphore(value: 0)
        let group = DispatchGroup()
        let errors = LockedTransactionErrors()
        let queue = DispatchQueue(label: "TagLibAudioMetadata.after-rename", attributes: .concurrent)

        group.enter()
        queue.async {
            defer { group.leave() }
            do {
                try MetadataFileTransaction.withAtomicFileMutation(at: url, directorySync: { _ in
                    // The destination inode has already changed, but the
                    // transaction still owns the entry through durability work.
                    committed.signal()
                    return releaseCommit.wait(timeout: .now() + 5) == .success ? 0 : -1
                }) { temporary in
                    try TagLibMetadataExtractor.applyPropertyMapValuesInPlace(
                        ["TITLE": ["Before replacement"]], removingKeys: ["TITLE"], to: temporary
                    )
                }
            } catch { errors.append(error) }
        }
        XCTAssertEqual(committed.wait(timeout: .now() + 5), .success)
        group.enter()
        queue.async {
            defer { group.leave() }
            do {
                try MetadataFileTransaction.withAtomicFileMutation(at: aliasedURL) { temporary in
                    nextEntered.signal()
                    try TagLibMetadataExtractor.applyPropertyMapValuesInPlace(
                        ["COMMENT": ["After replacement"]], removingKeys: ["COMMENT"], to: temporary
                    )
                }
            } catch { errors.append(error) }
        }
        XCTAssertEqual(nextEntered.wait(timeout: .now() + 0.5), .timedOut)
        releaseCommit.signal()
        XCTAssertEqual(group.wait(timeout: .now() + 5), .success)
        XCTAssertTrue(errors.values.isEmpty, "Unexpected errors: \(errors.values)")
        let raw = try TagLibMetadataManager.rawMetadataResult(from: url)
        XCTAssertEqual(values(for: "TITLE", in: raw), ["Before replacement"])
        XCTAssertEqual(values(for: "COMMENT", in: raw), ["After replacement"])
    }

    func testSameFileTransactionsSerializeTheWholeMutation() throws {
        let url = try copyFixture("flac")
        let firstEntered = DispatchSemaphore(value: 0)
        let allowFirstToFinish = DispatchSemaphore(value: 0)
        let secondAttempting = DispatchSemaphore(value: 0)
        let secondEntered = DispatchSemaphore(value: 0)
        let group = DispatchGroup()
        let errors = LockedTransactionErrors()
        let queue = DispatchQueue(label: "TagLibAudioMetadata.same-file-transactions", attributes: .concurrent)

        group.enter()
        queue.async {
            defer { group.leave() }
            do {
                try MetadataFileTransaction.withAtomicFileMutation(at: url, afterFinalValidation: {
                    firstEntered.signal()
                    guard allowFirstToFinish.wait(timeout: .now() + 5) == .success else {
                        throw TestTransactionError.timedOut
                    }
                }) { mutationURL in
                    try TagLibMetadataExtractor.applyPropertyMapValuesInPlace(
                        ["TITLE": ["First transaction"]],
                        removingKeys: ["TITLE"],
                        to: mutationURL
                    )
                }
            } catch {
                errors.append(error)
            }
        }

        XCTAssertEqual(firstEntered.wait(timeout: .now() + 5), .success)

        group.enter()
        queue.async {
            defer { group.leave() }
            secondAttempting.signal()
            do {
                try MetadataFileTransaction.withAtomicFileMutation(at: url) { mutationURL in
                    secondEntered.signal()
                    try TagLibMetadataExtractor.applyPropertyMapValuesInPlace(
                        ["COMMENT": ["Second transaction"]],
                        removingKeys: ["COMMENT"],
                        to: mutationURL
                    )
                }
            } catch {
                errors.append(error)
            }
        }

        XCTAssertEqual(secondAttempting.wait(timeout: .now() + 5), .success)
        XCTAssertEqual(
            secondEntered.wait(timeout: .now() + 0.25),
            .timedOut,
            "A second transaction must not enter while the first is paused after final identity validation and before rename."
        )

        allowFirstToFinish.signal()
        XCTAssertEqual(group.wait(timeout: .now() + 5), .success)
        XCTAssertTrue(errors.values.isEmpty, "Unexpected transaction errors: \(errors.values)")

        let raw = try TagLibMetadataManager.rawMetadataResult(from: url)
        XCTAssertEqual(values(for: "TITLE", in: raw), ["First transaction"])
        XCTAssertEqual(values(for: "COMMENT", in: raw), ["Second transaction"])
    }

    private func fixtureURL(_ ext: String) throws -> URL {
        try XCTUnwrap(
            Bundle.module.url(forResource: "testAudioFile", withExtension: ext, subdirectory: "Audio")
                ?? Bundle.module.url(forResource: "testAudioFile", withExtension: ext)
        )
    }

    private func copyFixture(_ ext: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TagLibAudioMetadataTransactions-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }
        let destination = directory.appendingPathComponent("testAudioFile.\(ext)")
        try FileManager.default.copyItem(at: try fixtureURL(ext), to: destination)
        return destination
    }

    private func values(for key: String, in raw: RawMetadataDump) -> [String] {
        raw.properties.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.values ?? []
    }
}

private enum TestTransactionError: Error {
    case timedOut
}

private final class LockedTransactionErrors: @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [Error] = []

    var values: [Error] {
        lock.withLock { storage }
    }

    func append(_ error: Error) {
        lock.withLock { storage.append(error) }
    }
}
