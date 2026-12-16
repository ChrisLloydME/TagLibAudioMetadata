import Foundation
import Darwin
import CTagLibBridge
import CTagLibBridgeInternalAPI

/// Owns coordinated staging, validation, atomic replacement and durability.
internal enum MetadataFileTransaction {
    /// Narrow task-local observation seam for preflight-ordering tests. It is
    /// internal, has no public controls, is never set by production code and
    /// does not introduce cross-test shared mutable state.
    @TaskLocal static var willStageForTesting: (@Sendable (URL) -> Void)?

    nonisolated private static let errorDomain = "TagLibMetadataManager"

    nonisolated private static func mutationError(
        code: Int,
        description: String,
        underlying: Error? = nil
    ) -> NSError {
        var userInfo: [String: Any] = [NSLocalizedDescriptionKey: description]
        if let underlying {
            userInfo[NSUnderlyingErrorKey] = underlying
        }
        return NSError(domain: errorDomain, code: code, userInfo: userInfo)
    }

    enum FileMutationDurability: Sendable {
        case durable
        case uncertain(String)
    }

    struct FileMutationOutcome<Result> {
        let result: Result
        let durability: FileMutationDurability
    }

    /// Runs the complete mutation and verification sequence on a sibling copy.
    /// The destination is replaced with a same-volume atomic rename only after
    /// every pre-commit step succeeds. The file is synced before rename and the
    /// parent directory is synced afterward for stronger durability.
    nonisolated static func withAtomicFileMutation<Result>(
        at url: URL,
        expectedVersion: MetadataFileVersion? = nil,
        directorySync: @escaping (Int32) -> Int32 = MetadataFileTransaction.fullSync,
        afterFinalValidation: @escaping () throws -> Void = {},
        _ operation: @escaping (URL) throws -> Result
    ) throws -> Result {
        let outcome = try withAtomicFileMutationOutcome(
            at: url,
            expectedVersion: expectedVersion,
            directorySync: directorySync,
            afterFinalValidation: afterFinalValidation,
            operation
        )
        switch outcome.durability {
        case .durable:
            return outcome.result
        case .uncertain(let detail):
            throw TagLibManagerError.committedButDurabilityUncertain(detail)
        }
    }

    /// Variant used by high-level writes, where post-rename durability uncertainty
    /// is a committed result rather than an exception that invites blind retry.
    nonisolated static func withAtomicMetadataWriteMutation(
        at url: URL,
        expectedVersion: MetadataFileVersion? = nil,
        allowLegacyDateRemoval: Bool = false,
        promotesLegacyFLACText: Bool = true,
        directorySync: @escaping (Int32) -> Int32 = MetadataFileTransaction.fullSync,
        validateBeforeStaging: @escaping () throws -> Void = {},
        _ operation: @escaping (URL) throws -> TagLibMetadataManager.MetadataWriteResult
    ) throws -> TagLibMetadataManager.MetadataWriteResult {
        var legacyDates: [StructuredID3v2Frame]?
        let outcome = try withAtomicFileMutationOutcome(
            at: url,
            expectedVersion: expectedVersion,
            directorySync: directorySync,
            preflight: {
                if !allowLegacyDateRemoval {
                    if promotesLegacyFLACText && url.pathExtension.lowercased() == "flac" {
                        do {
                            try TagLibMetadataExtractor.validateLegacyFLACDatePromotion(at: url)
                        } catch let error as NSError where error.domain == "TagLibMetadataExtractor" && error.code == 9291 {
                            throw TagLibManagerError.unsupportedWritePolicy(error.localizedDescription)
                        }
                    }
                    legacyDates = try ID3v23DateSafety.baseline(at: url)
                }
                try validateBeforeStaging()
            },
            { temporary in
                let result = try operation(temporary)
                if let legacyDates {
                    let after = try TagLibMetadataManager.readStructuredMetadataResult(from: temporary)
                    if let version = after.id3v2MajorVersion, version != 3 {
                        throw TagLibManagerError.verificationFailed(["The ID3v2.3 tag version changed during the write."])
                    }
                    let failures = ID3v23DateSafety.unexpectedChanges(before: legacyDates, after: after.id3v2Frames)
                    if !failures.isEmpty { throw TagLibManagerError.verificationFailed(failures) }
                }
                return result
            }
        )
        var result = outcome.result
        switch outcome.durability {
        case .durable:
            result.commitStatus = .durable
        case .uncertain(let detail):
            result.commitStatus = .durabilityUncertain(detail)
        }
        return result
    }

    /// Prefer macOS `F_FULLFSYNC` so `.durable` reflects a requested hardware
    /// cache flush. Filesystems that reject the request fall back to `fsync`;
    /// the commit status documentation still describes that weaker guarantee.
    nonisolated static func fullSync(_ descriptor: Int32) -> Int32 {
        guard descriptor >= 0 else { return -1 }
        if fcntl(descriptor, F_FULLFSYNC) == 0 {
            return 0
        }
        if errno == EINVAL || errno == ENOTSUP || errno == ENOTTY {
            return Darwin.fsync(descriptor)
        }
        return -1
    }

    nonisolated private static func withAtomicFileMutationOutcome<Result>(
        at fileURL: URL,
        expectedVersion: MetadataFileVersion?,
        directorySync: @escaping (Int32) -> Int32,
        preflight: @escaping () throws -> Void = {},
        afterFinalValidation: @escaping () throws -> Void = {},
        _ operation: @escaping (URL) throws -> Result
    ) throws -> FileMutationOutcome<Result> {
        let url = fileURL.isFileURL ? fileURL.standardizedFileURL : fileURL
        var outcome: FileMutationOutcome<Result>?
        var operationError: Error?
        do {
            try TagLibMetadataExtractor.coordinateMutation(at: url) { errorPointer in
                do {
                    outcome = try performAtomicFileMutation(
                        at: url,
                        expectedVersion: expectedVersion,
                        directorySync: directorySync,
                        preflight: preflight,
                        afterFinalValidation: afterFinalValidation,
                        operation
                    )
                    return true
                } catch {
                    operationError = error
                    errorPointer?.pointee = error as NSError
                    return false
                }
            }
        } catch {
            let underlying = operationError ?? error
            if let typed = underlying as? TagLibManagerError {
                throw typed
            }
            let nsError = underlying as NSError
            if nsError.domain == "TagLibMetadataExtractor" || nsError.domain == "TagLibMetadataManager" {
                throw TagLibManagerError.operationFailedWithUnderlying(nsError)
            }
            throw underlying
        }

        guard let outcome else {
            throw operationError ?? mutationError(
                code: 1010,
                description: "Metadata transaction coordination failed."
            )
        }
        return outcome
    }

    nonisolated private static func performAtomicFileMutation<Result>(
        at url: URL,
        expectedVersion: MetadataFileVersion?,
        directorySync: (Int32) -> Int32,
        preflight: () throws -> Void,
        afterFinalValidation: () throws -> Void,
        _ operation: (URL) throws -> Result
    ) throws -> FileMutationOutcome<Result> {
        guard url.isFileURL else {
            throw mutationError(code: 1001, description: "Metadata mutations require a file URL.")
        }

        let directory = url.deletingLastPathComponent()
        let destinationName = url.lastPathComponent
        let directoryDescriptor = Darwin.open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard directoryDescriptor >= 0 else {
            let openErrorCode = errno
            // Preserve the missing-path error for a nonexistent parent.
            let missingPath = openErrorCode == ENOENT || openErrorCode == ENOTDIR
            throw mutationError(
                code: missingPath ? 1003 : 1005,
                description: "Could not open the metadata destination directory.",
                underlying: NSError(domain: NSPOSIXErrorDomain, code: Int(openErrorCode))
            )
        }
        defer { Darwin.close(directoryDescriptor) }

        var pinnedDirectory = stat()
        guard fstat(directoryDescriptor, &pinnedDirectory) == 0 else {
            throw TagLibManagerError.fileChanged
        }
        func directoryMatchesPath() -> Bool {
            var current = stat()
            return fstatat(AT_FDCWD, directory.path, &current, 0) == 0
                && current.st_dev == pinnedDirectory.st_dev && current.st_ino == pinnedDirectory.st_ino
        }

        guard let originalIdentity = MetadataFileIdentity.read(inDirectory: directoryDescriptor, name: destinationName) else {
            throw mutationError(
                code: 1003,
                description: "Metadata mutations require an existing regular file and do not follow symbolic links."
            )
        }
        guard originalIdentity.mode & mode_t(S_ISUID | S_ISGID) == 0 else {
            throw mutationError(code: 1012, description: "Metadata mutations reject files with setuid or setgid permissions; clear privilege bits explicitly before editing.")
        }
        guard originalIdentity.linkCount == 1 else {
            throw TagLibManagerError.hardLinkedFile
        }
        if let expectedVersion, expectedVersion != originalIdentity.version {
            throw TagLibManagerError.fileChanged
        }

        let values: URLResourceValues
        do {
            values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        } catch {
            throw mutationError(
                code: 1002,
                description: "Could not inspect the metadata destination.",
                underlying: error
            )
        }

        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw mutationError(
                code: 1003,
                description: "Metadata mutations require an existing regular file and do not follow symbolic links."
            )
        }

        do {
            try MetadataProjectionReader.validateReadableAudioFile(at: url)
        } catch {
            throw mutationError(
                code: 1006,
                description: "The metadata destination is not a readable, valid audio file.",
                underlying: error
            )
        }

        try preflight()
        willStageForTesting?(url)
        let ext = url.pathExtension
        // Keep the staging name independent of the source basename so a valid
        // long source filename cannot push the sibling past NAME_MAX. Preserve
        // the extension for parser selection.
        let temporaryName = ext.isEmpty
            ? ".taglib-\(UUID().uuidString)"
            : ".taglib-\(UUID().uuidString).\(ext)"
        let temporaryURL = directory.appendingPathComponent(temporaryName)
        let sourceDescriptor = openat(directoryDescriptor, destinationName, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard sourceDescriptor >= 0 else {
            guard originalIdentity == MetadataFileIdentity.read(inDirectory: directoryDescriptor, name: destinationName) else {
                throw TagLibManagerError.fileChanged
            }
            throw mutationError(code: 1004, description: "Could not open the metadata destination for staging.")
        }
        defer { Darwin.close(sourceDescriptor) }
        guard originalIdentity == MetadataFileIdentity.read(descriptor: sourceDescriptor), directoryMatchesPath() else {
            throw TagLibManagerError.fileChanged
        }

        guard TagLibCopyTransactionFileAt(sourceDescriptor, directoryDescriptor, temporaryName) == 0 else {
            let copyErrorCode = errno
            throw mutationError(
                code: 1004,
                description: "Could not create a transactional copy of the metadata destination.",
                underlying: NSError(domain: NSPOSIXErrorDomain, code: Int(copyErrorCode))
            )
        }
        var shouldRemoveTemporaryFile = true
        defer {
            if shouldRemoveTemporaryFile { unlinkat(directoryDescriptor, temporaryName, 0) }
        }

        guard let stagedIdentity = MetadataFileIdentity.read(inDirectory: directoryDescriptor, name: temporaryName),
              stagedIdentity == MetadataFileIdentity.read(at: temporaryURL) else {
            throw TagLibManagerError.fileChanged
        }

        let result: Result
        do {
            result = try operation(temporaryURL)
        } catch let error as NSError where error.domain == "TagLibMetadataExtractor" && [9285, 9286, 9291].contains(error.code) {
            throw TagLibManagerError.unsupportedWritePolicy(error.localizedDescription)
        }
        guard let verifiedIdentity = MetadataFileIdentity.read(at: temporaryURL) else {
            throw TagLibManagerError.fileChanged
        }
        try MetadataProjectionReader.validateReadableAudioFile(at: temporaryURL)
        let temporaryDescriptor = openat(directoryDescriptor, temporaryName, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard temporaryDescriptor >= 0 else {
            let openErrorCode = errno
            throw mutationError(
                code: 1005,
                description: "Could not open the verified metadata mutation for flushing.",
                underlying: NSError(domain: NSPOSIXErrorDomain, code: Int(openErrorCode))
            )
        }
        defer { Darwin.close(temporaryDescriptor) }
        guard verifiedIdentity == MetadataFileIdentity.read(descriptor: temporaryDescriptor),
              verifiedIdentity.linkCount == 1 else {
            throw TagLibManagerError.fileChanged
        }

        guard fullSync(temporaryDescriptor) == 0 else {
            let syncErrorCode = errno
            throw mutationError(
                code: 1005,
                description: "Could not flush the verified metadata mutation before commit.",
                underlying: NSError(domain: NSPOSIXErrorDomain, code: Int(syncErrorCode))
            )
        }

        guard directoryMatchesPath(),
              verifiedIdentity == MetadataFileIdentity.read(inDirectory: directoryDescriptor, name: temporaryName),
              originalIdentity == MetadataFileIdentity.read(inDirectory: directoryDescriptor, name: destinationName) else {
            throw TagLibManagerError.fileChanged
        }

        // Internal test seam for the check/rename interval. Production callers
        // never supply work here; same-entry coordination still owns the lock.
        try afterFinalValidation()

        let renameResult = renameat(directoryDescriptor, temporaryName, directoryDescriptor, destinationName)
        let renameErrorCode = errno

        guard renameResult == 0 else {
            let underlying = NSError(domain: NSPOSIXErrorDomain, code: Int(renameErrorCode))
            throw mutationError(
                code: 1005,
                description: "Could not atomically commit the metadata mutation.",
                underlying: underlying
            )
        }

        shouldRemoveTemporaryFile = false
        guard directorySync(directoryDescriptor) == 0 else {
            let syncErrorCode = errno
            return FileMutationOutcome(
                result: result,
                durability: .uncertain(
                    "Directory fsync failed with POSIX error \(syncErrorCode). The metadata mutation is already committed; retrying may repeat it."
                )
            )
        }
        return FileMutationOutcome(result: result, durability: .durable)
    }

}
