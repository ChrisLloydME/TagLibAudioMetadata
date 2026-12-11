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
        promotedMPEG: StructuredMetadata? = nil,
        legacyMPEGDateIsYear: Bool = false,
        trackerCommentProjection: String? = nil
    ) throws {
        var expected = exactPropertyValues(before)
        if promotedMPEG != nil, legacyMPEGDateIsYear {
            expected["YEAR"] = expected.removeValue(forKey: "DATE")
            if patch.removingKeys.contains("DATE") { expected.removeValue(forKey: "YEAR") }
        }
        for key in patch.removingKeys { expected.removeValue(forKey: key) }
        for (key, entries) in patch.valuesToSet { expected[key] = entries }
        if let trackerCommentProjection { expected["COMMENT"] = [trackerCommentProjection] }
        var actual = exactPropertyValues(after)
        if let promotedMPEG {
            let values = promotedMPEGNativeValues(promotedMPEG)
            for key in mpegPromotionPropertyKeys {
                actual[key] = values[key]
            }
        }
        let mismatches = Set(expected.keys).union(actual.keys).sorted().filter { expected[$0] != actual[$0] }
        guard mismatches.isEmpty else {
            throw TagLibManagerError.verificationFailed(
                mismatches.map { "PropertyMap field \($0) differs from the requested delta." }
            )
        }
    }

    nonisolated static let mpegMigrationFields: [MetadataFieldKey] = [
        .year, .standaloneDate, .releaseDate, .originalReleaseDate,
        .encodedBy, .encoderSettings, .contentGroup, .grouping, .work,
    ]

    // TagLib's MPEG PropertyMap aliases TDRC to DATE and TIT1 to WORK.
    nonisolated static let mpegPromotionPropertyKeys: Set<String> = ["YEAR", "DATE", "WORK", "CONTENTGROUP"]

    nonisolated static func verifiesMPEGPropertyPromotion(
        keys: some Sequence<String>, format: String?, at url: URL
    ) throws -> Bool {
        guard ["mpeg-id3", "mpeg-aac"].contains(format ?? ""),
              !mpegPromotionPropertyKeys.isDisjoint(with: keys.map({ $0.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() })) else {
            return false
        }
        return try readStructuredMetadataResult(from: url).id3v2MajorVersion == nil
            && TagLibMetadataExtractor.hasSecondaryLegacyTag(at: url).boolValue
    }

    nonisolated static func promotedMPEGNativeValues(_ metadata: StructuredMetadata) -> [String: [String]] {
        mpegMigrationFields.reduce(into: [:]) { values, field in
            guard let schema = MetadataFieldRegistry.schema(for: field),
                  let target = schema.writeTarget(for: .id3v24) else { return }
            let payload = metadata.id3v2Frames.filter { frame in
                if target.storage == .userTextFrame {
                    return frame.frameID == "TXXX" && frame.description == target.nativeIdentity
                }
                return frame.frameID == target.nativeIdentity
            }.flatMap(\.values)
            if !payload.isEmpty {
                values[schema.semanticKey] = payload
            }
        }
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
        let mayPromoteMPEG = try verify
            && ["mpeg-id3", "mpeg-aac"].contains(capability(forExtension: url.pathExtension)?.identifier ?? "")
            && beforeStructured?.id3v2MajorVersion == nil
            && TagLibMetadataExtractor.hasSecondaryLegacyTag(at: url).boolValue
        var legacyMPEGDateIsYear = false
        if mayPromoteMPEG,
           before.properties.contains(where: { $0.key == "DATE" }),
           !before.properties.contains(where: { $0.key == "YEAR" }) {
            let basic = try readMetadataResult(from: url)
            legacyMPEGDateIsYear = !basic.year.isEmpty && basic.date.isEmpty
        }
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
        var promotedMPEG: StructuredMetadata?
        if mayPromoteMPEG {
            let afterStructured = try readStructuredMetadataResult(from: url)
            if afterStructured.id3v2MajorVersion != nil {
                promotedMPEG = afterStructured
            }
        }
        try verifyRawMetadataDelta(
            RawMetadataPatch(valuesToSet: replacements, removingKeys: removals),
            before: before, after: rawMetadataResult(from: url), promotedMPEG: promotedMPEG,
            legacyMPEGDateIsYear: legacyMPEGDateIsYear,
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
        let format = capability(forExtension: url.pathExtension)?.identifier
        if format == "mp4" {
            try TagLibMetadataExtractor.validateMP4PropertyValues(normalized.valuesToSet)
        }
        return try MetadataFileTransaction.withAtomicMetadataWriteMutation(
            at: url, expectedVersion: expectedVersion,
            validateBeforeStaging: {
                if format == "asf" {
                    try validateASFTextWrite(normalized.valuesToSet, at: url)
                }
                if TrackerCommentSlots.applies(to: url),
                   let comment = normalized.valuesToSet["COMMENT"] ?? (normalized.removingKeys.contains("COMMENT") ? [] : nil) {
                    _ = try TrackerCommentSlots.projectedComment(comment, at: url)
                }
                if normalized.valuesToSet.isEmpty {
                    try validatePrimaryTextRemoval(
                        format: format, propertyKeys: normalized.removingKeys, at: url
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
