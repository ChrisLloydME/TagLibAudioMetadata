import Foundation
import CTagLibBridge
import CTagLibBridgeInternalAPI

/// A delta over TagLib's PropertyMap, not a replacement or a native-tag archive.
/// Keys omitted from both collections must remain unchanged. Array boundaries,
/// duplicate values, empty strings, and whitespace are significant. An empty
/// array is invalid: use `removingKeys` for deletion.
public struct RawMetadataPatch: Sendable {
    public var valuesToSet: [String: [String]]
    public var removingKeys: Set<String>

    public init(valuesToSet: [String: [String]] = [:], removingKeys: Set<String> = []) {
        self.valuesToSet = valuesToSet
        self.removingKeys = removingKeys
    }
}

public enum RawMetadataPatchError: Error, Equatable, Sendable, LocalizedError {
    case invalidKey(String)
    case emptyArray(String)
    case conflictingKey(String)
    case embeddedNull(String)
    case nativeKeyRequiresStructuredAPI(String)

    public var errorDescription: String? {
        switch self {
        case .invalidKey(let key): "Invalid or reserved PropertyMap key: \(key)"
        case .emptyArray(let key): "Use explicit removal to delete \(key); an empty value array is ambiguous."
        case .conflictingKey(let key): "Multiple changes target PropertyMap key \(key)."
        case .embeddedNull(let key): "PropertyMap field \(key) contains an unsupported null character."
        case .nativeKeyRequiresStructuredAPI(let key): "\(key) is a native MP4 atom key; use StructuredMetadata.mp4Atoms. Raw APIs require prefixless PropertyMap keys."
        }
    }
}

extension TagLibMetadataManager {
    nonisolated static func validateRawPropertyMapKeyNames(_ keys: [String]) throws {
        for key in keys where key.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("----:") {
            throw RawMetadataPatchError.nativeKeyRequiresStructuredAPI(key)
        }
    }

    nonisolated static func validateASFTextWrite(_ values: [String: [String]], native: Bool = false, at url: URL) throws {
        guard !values.isEmpty else { return }
        do {
            try TagLibMetadataExtractor.validateASFTextValues(values, native: native, at: url)
        } catch let error as NSError where error.domain == "TagLibMetadataExtractor" && error.code == 9291 {
            throw TagLibManagerError.unsupportedWritePolicy(error.localizedDescription)
        }
    }

    nonisolated static func exactPropertyValues(_ dump: RawMetadataDump) -> [String: [String]] {
        dump.properties.reduce(into: [:]) { result, entry in
            result[entry.key.uppercased(), default: []].append(contentsOf: entry.values)
        }
    }

    nonisolated static func verifyRawMetadataDelta(
        _ patch: RawMetadataPatch, before: RawMetadataDump, after: RawMetadataDump,
        promotedDates: [String: [String]]? = nil,
        trackerCommentProjection: String? = nil
    ) throws {
        var expected = exactPropertyValues(before)
        for key in patch.removingKeys { expected.removeValue(forKey: key) }
        for (key, entries) in patch.valuesToSet { expected[key] = entries }
        if let trackerCommentProjection { expected["COMMENT"] = [trackerCommentProjection] }
        var actual = exactPropertyValues(after)
        if let promotedDates {
            actual["YEAR"] = promotedDates["YEAR"]
            actual["DATE"] = promotedDates["DATE"]
        }
        let mismatches = Set(expected.keys).union(actual.keys).sorted().filter { expected[$0] != actual[$0] }
        guard mismatches.isEmpty else {
            throw TagLibManagerError.verificationFailed(
                mismatches.map { "PropertyMap field \($0) differs from the requested delta." }
            )
        }
    }

    nonisolated static func promotedMPEGDateValues(_ metadata: StructuredMetadata) -> [String: [String]] {
        var dates: [String: [String]] = [:]
        for frame in metadata.id3v2Frames {
            if frame.frameID == "TDRC" {
                dates["YEAR", default: []].append(contentsOf: frame.values)
            } else if frame.frameID == "TXXX", frame.description == "DATE" {
                dates["DATE", default: []].append(contentsOf: frame.values)
            }
        }
        return dates
    }

    /// Applies one raw delta and verifies the complete visible PropertyMap before
    /// committing. Formats that cannot represent a requested value exactly fail
    /// without modifying the destination. Opaque native metadata is not exposed
    /// by PropertyMap and is not claimed to be verified by this comparison.
    nonisolated static func applyRawMetadataDeltaInPlace(
        _ replacements: [String: [String]],
        removingKeys removals: Set<String>,
        verify: Bool,
        to url: URL
    ) throws {
        let trackerComment = replacements["COMMENT"] ?? (removals.contains("COMMENT") ? [] : nil)
        let trackerProjection = try trackerComment.flatMap {
            TrackerCommentSlots.applies(to: url) ? try TrackerCommentSlots.projectedComment($0, at: url) : nil
        }
        let before = try rawMetadataResult(from: url)
        let beforeStructured = try? readStructuredMetadataResult(from: url)
        let touchesV23Dates = Set(replacements.keys).union(removals).contains {
            ID3v23DateSafety.datePropertyKeys.contains($0.uppercased())
        }
        if let beforeStructured, beforeStructured.id3v2MajorVersion == 3,
           let reason = ID3v23DateSafety.unpreservableReason(in: beforeStructured.id3v2Frames) {
            throw TagLibManagerError.unsupportedWritePolicy(reason)
        }

        do {
            try TagLibMetadataExtractor.applyPropertyMapValuesInPlace(
                replacements, removingKeys: Array(removals), to: url
            )
        } catch let error as NSError where error.domain == "TagLibMetadataExtractor" && error.code == 9285 {
            throw TagLibManagerError.unsupportedWritePolicy(error.localizedDescription)
        }

        if let beforeStructured, beforeStructured.id3v2MajorVersion == 3, !touchesV23Dates {
            let afterStructured = try readStructuredMetadataResult(from: url)
            let changes = ID3v23DateSafety.unexpectedChanges(
                before: beforeStructured.id3v2Frames,
                after: afterStructured.id3v2Frames
            )
            if !changes.isEmpty { throw TagLibManagerError.verificationFailed(changes) }
        }

        guard verify else { return }
        var promotedDates: [String: [String]]?
        if ["mpeg-id3", "mpeg-aac"].contains(capability(forExtension: url.pathExtension)?.identifier ?? ""),
           let beforeStructured, beforeStructured.id3v2MajorVersion == nil,
           before.properties.contains(where: { $0.key == "YEAR" || $0.key == "DATE" }) {
            let afterStructured = try readStructuredMetadataResult(from: url)
            if afterStructured.id3v2MajorVersion != nil {
                promotedDates = promotedMPEGDateValues(afterStructured)
            }
        }
        try verifyRawMetadataDelta(
            RawMetadataPatch(valuesToSet: replacements, removingKeys: removals),
            before: before, after: rawMetadataResult(from: url), promotedDates: promotedDates,
            trackerCommentProjection: trackerProjection
        )
    }

    @discardableResult
    public nonisolated static func applyRawMetadataPatch(
        _ patch: RawMetadataPatch,
        to url: URL,
        expectedVersion: MetadataFileVersion? = nil
    ) throws -> MetadataWriteResult {
        try applyRawMetadataPatchValidatingAudio(patch, to: url, expectedVersion: expectedVersion, expectedAudioContent: nil)
    }

    /// Guards a rebased raw delta with the baseline audio identity and the exact
    /// revision used to decide the merge. Missing identities require explicit reload.
    @discardableResult
    public nonisolated static func applyRawMetadataPatch(
        _ patch: RawMetadataPatch,
        to url: URL,
        expectedVersion: MetadataFileVersion,
        expectedAudioContent: MetadataAudioContentIdentity
    ) throws -> MetadataWriteResult {
        try applyRawMetadataPatchValidatingAudio(
            patch, to: url, expectedVersion: expectedVersion, expectedAudioContent: expectedAudioContent
        )
    }

    nonisolated private static func applyRawMetadataPatchValidatingAudio(
        _ patch: RawMetadataPatch,
        to url: URL,
        expectedVersion: MetadataFileVersion?,
        expectedAudioContent: MetadataAudioContentIdentity?
    ) throws -> MetadataWriteResult {
        let normalized = try validatedRawMetadataPatch(patch)
        guard !normalized.valuesToSet.isEmpty || !normalized.removingKeys.isEmpty else {
            return MetadataWriteResult(warnings: [])
        }
        guard isWritableExtension(url.pathExtension) else { throw TagLibManagerError.unsupportedFormat }
        switch capability(forExtension: url.pathExtension)?.identifier {
        case "mp4": try TagLibMetadataExtractor.validateMP4PropertyValues(normalized.valuesToSet)
        case "asf": try validateASFTextWrite(normalized.valuesToSet, at: url)
        default: break
        }
        return try MetadataFileTransaction.withAtomicMetadataWriteMutation(
            at: url, expectedVersion: expectedVersion,
            validateBeforeStaging: {
                if TrackerCommentSlots.applies(to: url),
                   let comment = normalized.valuesToSet["COMMENT"] ?? (normalized.removingKeys.contains("COMMENT") ? [] : nil) {
                    _ = try TrackerCommentSlots.projectedComment(comment, at: url)
                }
                if normalized.valuesToSet.isEmpty {
                    try validatePrimaryTextRemoval(
                        format: capability(forExtension: url.pathExtension)?.identifier,
                        propertyKeys: normalized.removingKeys, at: url
                    )
                }
            }
        ) { temporary in
            if let expectedAudioContent {
                try requireAudioContent(at: temporary, matching: expectedAudioContent)
            }
            try applyRawMetadataDeltaInPlace(
                normalized.valuesToSet,
                removingKeys: normalized.removingKeys,
                verify: true,
                to: temporary
            )
            return MetadataWriteResult(warnings: [])
        }
    }

    nonisolated static func validatedRawMetadataPatch(_ patch: RawMetadataPatch) throws -> RawMetadataPatch {
        try validateRawPropertyMapKeyNames(Array(patch.valuesToSet.keys) + Array(patch.removingKeys))
        func validatedKey(_ key: String) throws -> String {
            let normalized = key.uppercased()
            guard !key.isEmpty,
                  key == key.trimmingCharacters(in: .whitespacesAndNewlines),
                  !key.contains("\0"),
                  !hiddenInternalRawFieldKeys.contains(normalized) else {
                throw RawMetadataPatchError.invalidKey(key)
            }
            return normalized
        }
        var values: [String: [String]] = [:]
        var removed: Set<String> = []
        for key in patch.removingKeys {
            let normalized = try validatedKey(key)
            guard removed.insert(normalized).inserted else { throw RawMetadataPatchError.conflictingKey(key) }
        }
        for (key, entries) in patch.valuesToSet {
            let normalized = try validatedKey(key)
            guard values[normalized] == nil, !removed.contains(normalized) else {
                throw RawMetadataPatchError.conflictingKey(key)
            }
            guard !entries.isEmpty else { throw RawMetadataPatchError.emptyArray(key) }
            guard entries.allSatisfy({ !$0.contains("\0") }) else { throw RawMetadataPatchError.embeddedNull(key) }
            values[normalized] = entries
        }
        return RawMetadataPatch(valuesToSet: values, removingKeys: removed)
    }
}
