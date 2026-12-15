import Foundation
import CTagLibBridge
import CTagLibBridgeInternalAPI

public enum MetadataPatchValue: Hashable, Sendable {
    /// Non-empty text. Leading and trailing whitespace is removed before mutation.
    case text(String)
    /// A schema-constrained integer. Track/disc pair components accept zero as
    /// explicit removal and otherwise begin at one; use `.remove` to unset them.
    /// Other numeric fields retain their schema ranges.
    case integer(Int)
    case boolean(Bool)
    /// One or more non-empty values. Each value is trimmed before mutation.
    case values([String])
    /// Explicitly removes the field. Empty text and value arrays are not deletion aliases.
    /// Removing one track/disc component preserves its sibling. MP4 uses
    /// the native zero sentinel for an absent component; ID3 writes /total.
    /// Layouts without a verified total-only codec reject that operation.
    case remove

    nonisolated var kind: MetadataPatchValueKind? {
        switch self {
        case .text: .text
        case .integer: .integer
        case .boolean: .boolean
        case .values: .values
        case .remove: nil
        }
    }

    nonisolated var propertyMapValues: [String] {
        switch self {
        case .text(let value): [value]
        case .integer(let value): [String(value)]
        case .boolean(let value): [value ? "1" : "0"]
        case .values(let values): values
        case .remove: []
        }
    }

    nonisolated func normalized(location: String) throws -> MetadataPatchValue {
        switch self {
        case .text(let value):
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                throw MetadataPatchValidationError.emptyText(location: location)
            }
            if trimmed.contains("\0") {
                throw MetadataValidationError.embeddedNull(location: location)
            }
            return .text(trimmed)
        case .values(let values):
            guard !values.isEmpty else {
                throw MetadataPatchValidationError.emptyValueList(location: location)
            }
            var normalizedValues: [String] = []
            normalizedValues.reserveCapacity(values.count)
            for (index, value) in values.enumerated() {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else {
                    throw MetadataPatchValidationError.emptyValue(location: location, index: index)
                }
                if trimmed.contains("\0") {
                    throw MetadataValidationError.embeddedNull(location: "\(location)[\(index)]")
                }
                normalizedValues.append(trimmed)
            }
            return .values(normalizedValues)
        case .integer, .boolean, .remove:
            return self
        }
    }
}

public enum MetadataPatchValidationError: Error, Equatable, Sendable, LocalizedError {
    case unsupportedField(MetadataFieldKey)
    case unsupportedFieldForFormat(field: MetadataFieldKey, format: String)
    case incompatibleValue(
        field: MetadataFieldKey,
        expected: Set<MetadataPatchValueKind>,
        actual: MetadataPatchValueKind
    )
    case integerOutOfRange(field: MetadataFieldKey, minimum: Int, maximum: Int, actual: Int)
    case knownFieldRequiresTypedAPI(customKey: String, field: MetadataFieldKey)
    case conflictingFieldRepresentations(field: MetadataFieldKey, customKey: String)
    case duplicateCustomField(normalizedKey: String)
    case invalidCustomFieldKey(String)
    case emptyText(location: String)
    case emptyValueList(location: String)
    case emptyValue(location: String, index: Int)
    case conflictingNumberRepresentations
    case numberTextMismatch(field: String, text: String)
    case roleQualifiedFieldRequiresRawAPI(MetadataFieldKey)
    case unsupportedPartialPairRemoval(field: MetadataFieldKey, format: String)
    case ambiguousNumberRecovery(field: String, identities: [String])

    public var errorDescription: String? {
        switch self {
        case .unsupportedField(let field):
            return "\(field.rawValue) uses a dedicated patch property or is not writable."
        case .unsupportedFieldForFormat(let field, let format):
            return "\(field.rawValue) is not writable for the \(format) format through MetadataPatch."
        case .incompatibleValue(let field, let expected, let actual):
            let expectedNames = expected.map(\.rawValue).sorted().joined(separator: " or ")
            return "\(field.rawValue) requires \(expectedNames); received \(actual.rawValue)."
        case .integerOutOfRange(let field, let minimum, let maximum, let actual):
            return "\(field.rawValue) must be between \(minimum) and \(maximum); received \(actual)."
        case .knownFieldRequiresTypedAPI(let customKey, let field):
            return "Custom key \(customKey) is the known \(field.rawValue) field; use the typed MetadataPatch API."
        case .conflictingFieldRepresentations(let field, let customKey):
            return "\(field.rawValue) was specified through both typed fields and custom key \(customKey)."
        case .duplicateCustomField(let normalizedKey):
            return "Multiple custom field keys normalize to \(normalizedKey)."
        case .invalidCustomFieldKey(let key):
            return "Custom field key \(key.debugDescription) is empty after normalization."
        case .emptyText(let location):
            return "\(location) requires non-empty text; use .remove to delete the field."
        case .emptyValueList(let location):
            return "\(location) requires at least one value; use .remove to delete the field."
        case .emptyValue(let location, let index):
            return "\(location) contains an empty value at index \(index); use .remove to delete the field."
        case .conflictingNumberRepresentations:
            return "Use either formatted number text or typed track/disc fields in one patch, not both."
        case .numberTextMismatch(let field, let text):
            return "\(field) \(text.debugDescription) does not match the numeric track/disc pair; update both consistently."
        case .roleQualifiedFieldRequiresRawAPI(let field):
            return "\(field.rawValue) requires a role-qualified key; use RawMetadataPatch or StructuredMetadata instead of the typed Patch field."
        case .unsupportedPartialPairRemoval(let field, let format):
            return "\(field.rawValue) requires a positive number when its paired total is present for \(format); set the number or remove both components."
        case .ambiguousNumberRecovery(let field, let identities):
            return "\(field) has ambiguous legacy numbering recovery; resolve the exact identities explicitly: \(identities.joined(separator: ", "))."
        }
    }
}

public enum MetadataArtworkPatch: Hashable, Sendable {
    case unchanged
    case replace([StructuredArtwork])
    case removeAll
}

/// An intentional formatted track/disc edit. Each optional independently means:
/// `nil` leaves that pair unchanged, a nonempty value sets it, and an empty string
/// removes it.
public struct MetadataNumberTextPatch: Hashable, Sendable {
    public var trackNumberText: String?
    public var discNumberText: String?

    public init(trackNumberText: String? = nil, discNumberText: String? = nil) {
        self.trackNumberText = trackNumberText
        self.discNumberText = discNumberText
    }

    public var isEmpty: Bool {
        trackNumberText == nil && discNumberText == nil
    }
}

/// Only explicitly supplied semantic fields are intentionally modified.
/// Other supported metadata is preserved where the format and TagLib representation allow it.
public struct MetadataPatch: Hashable, Sendable {
    public var fields: [MetadataFieldKey: MetadataPatchValue]
    public var customFields: [String: MetadataPatchValue]
    public var explicitAdvisory: ExplicitAdvisory?
    public var artwork: MetadataArtworkPatch
    public var numberText: MetadataNumberTextPatch?

    public init(
        fields: [MetadataFieldKey: MetadataPatchValue] = [:],
        customFields: [String: MetadataPatchValue] = [:],
        explicitAdvisory: ExplicitAdvisory? = nil,
        artwork: MetadataArtworkPatch = .unchanged,
        numberText: MetadataNumberTextPatch? = nil
    ) {
        self.fields = fields
        self.customFields = customFields
        self.explicitAdvisory = explicitAdvisory
        self.artwork = artwork
        self.numberText = numberText
    }

    public var isEmpty: Bool {
        fields.isEmpty && customFields.isEmpty && explicitAdvisory == nil && artwork == .unchanged && (numberText == nil || numberText?.isEmpty == true)
    }
}

extension TagLibMetadataManager {
    nonisolated static func validateNativeNumberPair(
        number: Int, total: Int, field: MetadataFieldKey, for url: URL
    ) throws {
        let format = capability(forExtension: url.pathExtension)?.identifier ?? url.pathExtension
        let maximum = format == "mp4" ? 65535 : Int(Int32.max)
        for value in [number, total] where value < 0 || value > maximum {
            throw MetadataPatchValidationError.integerOutOfRange(field: field, minimum: 0, maximum: maximum, actual: value)
        }
        if format == "asf", number == 0, total > 0 {
            throw MetadataPatchValidationError.unsupportedPartialPairRemoval(field: field, format: format)
        }
    }

    nonisolated static func validateNativeMovement(_ value: Int, field: MetadataFieldKey, for url: URL) throws {
        guard capability(forExtension: url.pathExtension)?.identifier == "mp4" else { return }
        guard (0...Int(Int16.max)).contains(value) else {
            throw MetadataPatchValidationError.integerOutOfRange(field: field, minimum: 0, maximum: Int(Int16.max), actual: value)
        }
    }

    /// Captures a regular-file version without following a final symbolic link.
    public nonisolated static func fileVersion(at url: URL) throws -> MetadataFileVersion {
        guard url.isFileURL, let identity = MetadataFileIdentity.read(at: url) else {
            throw TagLibManagerError.invalidFile
        }
        return identity.version
    }

    private struct ValidatedMetadataPatch: Sendable {
        var fields: [MetadataFieldKey: MetadataPatchValue]
        var customFields: [String: MetadataPatchValue]
    }

    nonisolated private static func validate(
        _ patch: MetadataPatch,
        formatIdentifier: String
    ) throws -> ValidatedMetadataPatch {
        var normalizedFields: [MetadataFieldKey: MetadataPatchValue] = [:]
        for (field, value) in patch.fields {
            guard field != .artwork, field != .custom, field != .explicitContent,
                  let schema = MetadataFieldRegistry.schema(for: field),
                  !schema.propertyMapKeys.isEmpty else {
                throw MetadataPatchValidationError.unsupportedField(field)
            }
            if schema.isRoleQualified {
                throw MetadataPatchValidationError.roleQualifiedFieldRequiresRawAPI(field)
            }
            guard !schema.acceptedPatchValueKinds.isEmpty else {
                throw MetadataPatchValidationError.unsupportedField(field)
            }
            if let kind = value.kind, !schema.acceptedPatchValueKinds.contains(kind) {
                throw MetadataPatchValidationError.incompatibleValue(
                    field: field,
                    expected: schema.acceptedPatchValueKinds,
                    actual: kind
                )
            }
            if case .integer(let integer) = value {
                try validateInteger(integer, field: field, schema: schema, formatIdentifier: formatIdentifier)
            }
            normalizedFields[field] = try value.normalized(location: field.rawValue)
        }

        var normalizedCustomFields: [String: MetadataPatchValue] = [:]
        for (key, value) in patch.customFields {
            if key.contains("\0") {
                throw MetadataValidationError.embeddedNull(location: "customFields key")
            }
            let normalizedKey = MetadataFieldRegistry.normalizePropertyMapKey(key)
            guard !normalizedKey.isEmpty else {
                throw MetadataPatchValidationError.invalidCustomFieldKey(key)
            }
            if let schema = MetadataFieldRegistry.schema(forHighLevelCustomKey: normalizedKey) {
                if patch.fields[schema.key] != nil {
                    throw MetadataPatchValidationError.conflictingFieldRepresentations(
                        field: schema.key,
                        customKey: key
                    )
                }
                if schema.isRoleQualified {
                    throw MetadataPatchValidationError.roleQualifiedFieldRequiresRawAPI(schema.key)
                }
                throw MetadataPatchValidationError.knownFieldRequiresTypedAPI(
                    customKey: key,
                    field: schema.key
                )
            }
            guard normalizedCustomFields[normalizedKey] == nil else {
                throw MetadataPatchValidationError.duplicateCustomField(normalizedKey: normalizedKey)
            }
            normalizedCustomFields[normalizedKey] = try value.normalized(location: key)
        }
        return ValidatedMetadataPatch(fields: normalizedFields, customFields: normalizedCustomFields)
    }

    nonisolated static func validateInteger(
        _ value: Int, field: MetadataFieldKey, schema: MetadataFieldSchema, formatIdentifier: String
    ) throws {
        guard let constraint = schema.integerConstraint else { return }
        let maximum: Int
        if formatIdentifier == "mp4" {
            switch field {
            case .bpm:
                // TagLib renders the native tmpo handler through a signed
                // 16-bit integer, so the schema's wider text range would be
                // truncated by the MP4 codec.
                maximum = Int(Int16.max)
            case .itunesArtistID, .itunesGenreID,
                 .itunesComposerID, .itunesCountryID,
                 .tvEpisode, .tvSeason:
                // These six owners use TagLib's four-byte UInt handler,
                // rendered as QuickTime signed type 21. Values above
                // Int32.max are negative to external readers.
                maximum = Int(Int32.max)
            default:
                maximum = constraint.maximum
            }
        } else {
            maximum = constraint.maximum
        }
        guard (constraint.minimum...maximum).contains(value) else {
            throw MetadataPatchValidationError.integerOutOfRange(
                field: field, minimum: constraint.minimum, maximum: maximum, actual: value
            )
        }
    }

    /// Streams the encoded audio when requested. Unsupported layouts return a nil
    /// identity; callers must require explicit reload instead of automatic rebase.
    public nonisolated static func readSnapshot(
        from url: URL, includingAudioContent: Bool = false
    ) throws -> MetadataSnapshot {
        try readSnapshot(from: url, includingAudioContent: includingAudioContent, afterExtraction: {})
    }

    // Internal, per-call seam for deterministic external-change tests. No global
    // hook or public synchronization policy is added to the read API.
    nonisolated static func readSnapshot(
        from url: URL, includingAudioContent: Bool = false, afterExtraction: () throws -> Void
    ) throws -> MetadataSnapshot {
        let version = try fileVersion(at: url)
        let projections = try MetadataProjectionReader.complete(from: url)
        try afterExtraction()
        let audioIdentity = includingAudioContent ? try audioContentIdentity(at: url, version: version) : nil
        let raw = rawMetadataDump(fromBridgeDictionary: projections.raw)
        let structured = structuredMetadata(fromBridgeDictionary: projections.structured)
        let basic = basicMetadata(
            fromBridgeMetadata: projections.basic,
            rawDump: raw,
            fileExtension: url.pathExtension,
            structured: structured
        )
        guard version == (try? fileVersion(at: url)) else {
            throw TagLibManagerError.fileChanged
        }
        var snapshot = MetadataSnapshot(
            basic: basic, raw: raw, structured: structured, fileVersion: version, audioContentIdentity: audioIdentity
        )
        snapshot.supportsMP4EditorFields = capability(forExtension: url.pathExtension)?.identifier == "mp4"
        return snapshot
    }

    /// Applies only explicitly requested changes through the transactional coordinator.
    @discardableResult
    public nonisolated static func applyMetadataPatch(
        _ patch: MetadataPatch,
        to url: URL,
        expectedVersion: MetadataFileVersion? = nil
    ) throws -> MetadataWriteResult {
        try applyMetadataPatchValidatingAudio(patch, to: url, expectedVersion: expectedVersion, expectedAudioContent: nil)
    }

    /// Applies a rebased patch only if the baseline audio still matches. Both
    /// guards are required: audio identity allows metadata-only conflicts, while
    /// expectedVersion binds the caller's merge decision to the exact current revision.
    @discardableResult
    public nonisolated static func applyMetadataPatch(
        _ patch: MetadataPatch,
        to url: URL,
        expectedVersion: MetadataFileVersion,
        expectedAudioContent: MetadataAudioContentIdentity
    ) throws -> MetadataWriteResult {
        try applyMetadataPatchValidatingAudio(
            patch, to: url, expectedVersion: expectedVersion, expectedAudioContent: expectedAudioContent
        )
    }

    struct ResolvedNumberTextPair: Hashable, Sendable {
        var number: Int
        var total: Int
        var hasExplicitTotal: Bool
        var isEmpty: Bool
        var text: String
    }

    struct ResolvedNumberTextPairs: Hashable, Sendable {
        var track: ResolvedNumberTextPair?
        var disc: ResolvedNumberTextPair?
    }

    /// Resolve a formatted numberText patch against a captured snapshot.
    /// This is the single preflight and staged-file implementation: both
    /// stages use the same inventory/version and range checks.
    ///
    /// Presence is intent. A slash makes the total explicit, including zero
    /// and an empty total component; an omitted total is resolved from the
    /// canonical sibling or strictly trustworthy legacy evidence.
    nonisolated static func resolveNumberTextPairs(
        _ numberText: MetadataNumberTextPatch,
        from snapshot: MetadataSnapshot,
        fileURL: URL
    ) throws -> ResolvedNumberTextPairs {
        let inventory = numberingInventory(from: snapshot)
        func inputPair(_ text: String, field: String) throws -> ResolvedNumberTextPair {
            let trimmed = normalizedTrimmed(text)
            if trimmed.isEmpty {
                return ResolvedNumberTextPair(
                    number: 0, total: 0, hasExplicitTotal: false,
                    isEmpty: true, text: text
                )
            }
            let components = trimmed.split(separator: "/", omittingEmptySubsequences: false)
            guard components.count <= 2,
                  components.contains(where: { !normalizedTrimmed(String($0)).isEmpty }) else {
                throw MetadataPatchValidationError.numberTextMismatch(field: field, text: text)
            }
            var values: [Int] = []
            for component in components {
                let value = normalizedTrimmed(String(component))
                if value.isEmpty { values.append(0); continue }
                guard value.utf8.allSatisfy({ (48...57).contains($0) }), let integer = Int(value) else {
                    throw MetadataPatchValidationError.numberTextMismatch(field: field, text: text)
                }
                values.append(integer)
            }
            let hasExplicitTotal = trimmed.contains("/")
            return ResolvedNumberTextPair(
                number: values[0],
                total: hasExplicitTotal ? (values.count == 2 ? values[1] : 0) : 0,
                hasExplicitTotal: hasExplicitTotal,
                isEmpty: false,
                text: text
            )
        }
        var track = try numberText.trackNumberText.map { try inputPair($0, field: "track") }
        var disc = try numberText.discNumberText.map { try inputPair($0, field: "disc") }
        if var pair = track, !pair.hasExplicitTotal, !pair.isEmpty {
            pair.total = try automaticNumberValue(in: inventory.track, number: false, field: "trackTotal")
            track = pair
        }
        if var pair = disc, !pair.hasExplicitTotal, !pair.isEmpty {
            pair.total = try automaticNumberValue(in: inventory.disc, number: false, field: "discTotal")
            disc = pair
        }
        if let pair = track {
            try validateNativeNumberPair(
                number: pair.number, total: pair.total, field: .track, for: fileURL
            )
        }
        if let pair = disc {
            try validateNativeNumberPair(
                number: pair.number, total: pair.total, field: .disc, for: fileURL
            )
        }
        return ResolvedNumberTextPairs(track: track, disc: disc)
    }

    nonisolated static func validateNumberTextDoesNotEmptyPrimaryID3v2(
        _ numberText: MetadataNumberTextPatch,
        at url: URL
    ) throws {
        guard try TagLibMetadataExtractor.hasSecondaryLegacyTag(at: url).boolValue else { return }
        try validatePatchDoesNotEmptyPrimaryID3v2(
            patch: MetadataPatch(numberText: numberText),
            validatedPatch: ValidatedMetadataPatch(fields: [:], customFields: [:]),
            fieldStorage: [:],
            at: url
        )
    }

    nonisolated private static func validatePatchDoesNotEmptyPrimaryID3v2(
        patch: MetadataPatch,
        validatedPatch: ValidatedMetadataPatch,
        fieldStorage: [MetadataFieldKey: SemanticPropertyStorage],
        at url: URL
    ) throws {
        // Any positive value guarantees a non-empty primary ID3v2 tag after save.
        for (_, value) in validatedPatch.fields {
            switch value {
            case .text, .values, .boolean:
                return
            case .integer(let number) where number > 0:
                return
            case .integer, .remove:
                continue
            }
        }
        for (_, value) in validatedPatch.customFields where value != .remove {
            return
        }
        if let advisory = patch.explicitAdvisory, advisory != .unspecified {
            return
        }
        if case .replace(let artwork) = patch.artwork, !artwork.isEmpty {
            return
        }
        if let numberText = patch.numberText {
            if let text = numberText.trackNumberText, !normalizedTrimmed(text).isEmpty { return }
            if let text = numberText.discNumberText, !normalizedTrimmed(text).isEmpty { return }
        }

        let before = try readSnapshot(from: url)
        let removesArtwork: Bool = switch patch.artwork {
        case .removeAll: true
        case .replace(let items): items.isEmpty
        case .unchanged: false
        }
        if !removesArtwork, !before.structured.artwork.isEmpty { return }
        if validatedPatch.fields[.comment] == nil, !before.structured.comments.isEmpty { return }
        if validatedPatch.fields[.lyrics] == nil, !before.structured.lyrics.isEmpty { return }

        // If a partial number-pair edit leaves a non-zero sibling, TRCK/TPOS/MVIN survives.
        let removesTrackFrame: Bool
        if let text = patch.numberText?.trackNumberText, normalizedTrimmed(text).isEmpty {
            removesTrackFrame = true
        } else if validatedPatch.fields[.track] != nil || validatedPatch.fields[.trackTotal] != nil {
            let trackAfter = validatedPatch.fields[.track] != nil ? 0 : before.basic.track
            let totalAfter = validatedPatch.fields[.trackTotal] != nil ? 0 : before.basic.trackTotal
            if trackAfter > 0 || totalAfter > 0 { return }
            removesTrackFrame = true
        } else {
            removesTrackFrame = false
        }

        let removesDiscFrame: Bool
        if let text = patch.numberText?.discNumberText, normalizedTrimmed(text).isEmpty {
            removesDiscFrame = true
        } else if validatedPatch.fields[.disc] != nil || validatedPatch.fields[.discTotal] != nil {
            let discAfter = validatedPatch.fields[.disc] != nil ? 0 : before.basic.disc
            let totalAfter = validatedPatch.fields[.discTotal] != nil ? 0 : before.basic.discTotal
            if discAfter > 0 || totalAfter > 0 { return }
            removesDiscFrame = true
        } else {
            removesDiscFrame = false
        }

        let removesMovementFrame: Bool
        if validatedPatch.fields[.movementNumber] != nil || validatedPatch.fields[.movementCount] != nil {
            let numAfter = validatedPatch.fields[.movementNumber] != nil ? 0 : before.basic.movementNumber
            let countAfter = validatedPatch.fields[.movementCount] != nil ? 0 : before.basic.movementCount
            if numAfter > 0 || countAfter > 0 { return }
            removesMovementFrame = true
        } else {
            removesMovementFrame = false
        }

        var removedFrameIDs: Set<String> = []
        var removedUserTextDescriptions: Set<String> = []
        var removedPropertyKeys: Set<String> = []
        if removesTrackFrame {
            removedFrameIDs.insert("TRCK")
            removedUserTextDescriptions.formUnion(["TRACKTOTAL", "TOTALTRACKS"])
            removedPropertyKeys.formUnion(["TRACKNUMBER", "TRACK", "TRACKTOTAL", "TOTALTRACKS"])
        }
        if removesDiscFrame {
            removedFrameIDs.insert("TPOS")
            removedUserTextDescriptions.formUnion(["DISCTOTAL", "TOTALDISCS"])
            removedPropertyKeys.formUnion(["DISCNUMBER", "DISC", "DISCTOTAL", "TOTALDISCS"])
        }
        if removesMovementFrame {
            removedFrameIDs.insert("MVIN")
            removedUserTextDescriptions.formUnion(["MOVEMENTNUMBER", "MOVEMENTCOUNT"])
            removedPropertyKeys.formUnion(["MOVEMENTNUMBER", "MOVEMENTCOUNT"])
        }
        if patch.explicitAdvisory == .unspecified {
            removedUserTextDescriptions.formUnion(["ITUNESADVISORY", "ADVISORY", "EXPLICITCONTENT", "EXPLICIT"])
            removedPropertyKeys.formUnion(["ITUNESADVISORY", "ADVISORY", "EXPLICITCONTENT", "EXPLICIT"])
        }
        for (field, storage) in fieldStorage {
            removedPropertyKeys.formUnion(storage.keysToRemove)
            if field == .year {
                removedPropertyKeys.insert("DATE")
            }
            switch storage.mechanism {
            case .id3Frame(let frame):
                if frame.type == "versionedText" {
                    for id in [frame.v23ID, frame.v24ID].compactMap({ $0 }) { removedFrameIDs.insert(id) }
                    for desc in [frame.v23Description, frame.v24Description].compactMap({ $0 }) {
                        removedUserTextDescriptions.insert(desc.uppercased())
                    }
                } else if frame.type == "userText", let desc = frame.description {
                    removedUserTextDescriptions.insert(desc.uppercased())
                } else {
                    removedFrameIDs.insert(frame.frameID)
                }
            case .propertyMap(let key):
                removedPropertyKeys.insert(key.uppercased())
                if field == .musicBrainzTrackID { removedFrameIDs.insert("UFID") }
            case .mp4Atom, .nativeTextKey:
                break
            }
            if !basicDateFields.contains(field) {
                for key in MetadataFieldRegistry.schema(for: field)?.propertyMapKeys ?? [] {
                    removedUserTextDescriptions.insert(key.uppercased())
                }
            }
        }
        for key in validatedPatch.customFields.keys {
            removedUserTextDescriptions.insert(key.uppercased())
            removedPropertyKeys.insert(key.uppercased())
        }

        if before.structured.id3v2MajorVersion == nil {
            // No ID3v2 tag exists yet; first write promotes legacy raw properties.
            let anyPromotedSurvives = before.raw.properties.contains { entry in
                !removedPropertyKeys.contains(entry.key.uppercased())
            }
            if anyPromotedSurvives { return }
        } else {
            let anyFrameSurvives = before.structured.id3v2Frames.contains { frame in
                if frame.frameID == "TXXX" {
                    let desc = (frame.description ?? "").trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                    return !removedUserTextDescriptions.contains(desc)
                }
                return !removedFrameIDs.contains(frame.frameID)
            }
            if anyFrameSurvives { return }
        }

        throw TagLibManagerError.unsupportedWritePolicy(
            "Removing the last primary ID3v2 field would leave ID3v2 empty while preserving a non-empty secondary tag. Keep at least one ID3v2 field or use eraseAllMetadataWithVerification."
        )
    }

    nonisolated static func hasNativeTextPrimary(_ identifier: String?) -> Bool {
        ["flac", "ape", "wavpack", "musepack"].contains(identifier ?? "")
    }

    nonisolated static func validatePrimaryTextRemoval(
        format: String?,
        nativeKeys: Set<String> = [],
        propertyKeys: Set<String> = [],
        replacingProperties: Bool = false,
        at url: URL
    ) throws {
        guard hasNativeTextPrimary(format),
              replacingProperties || !nativeKeys.isEmpty || !propertyKeys.isEmpty else { return }
        if try TagLibMetadataExtractor.wouldEmptyPrimaryTextTag(
            at: url, removingKeys: Array(nativeKeys), removingProperties: Array(propertyKeys),
            replaceProperties: replacingProperties
        ).boolValue {
            throw TagLibManagerError.unsupportedWritePolicy(
                "Removing the last primary Xiph or APEv2 item would expose preserved secondary ID3 metadata."
            )
        }
    }

    nonisolated static func clearedNumberTextProperties(_ numberText: MetadataNumberTextPatch?) -> Set<String>? {
        var keys: Set<String> = []
        if let track = numberText?.trackNumberText {
            guard normalizedTrimmed(track).isEmpty else { return nil }
            keys.formUnion(["TRACKNUMBER", "TRACKTOTAL", "TOTALTRACKS"])
        }
        if let disc = numberText?.discNumberText {
            guard normalizedTrimmed(disc).isEmpty else { return nil }
            keys.formUnion(["DISCNUMBER", "DISCTOTAL", "TOTALDISCS"])
        }
        return keys
    }

    nonisolated private static func validateNativeTextRemovalsKeepPrimaryTag(
        patch: MetadataPatch,
        validatedPatch: ValidatedMetadataPatch,
        fieldStorage: [MetadataFieldKey: SemanticPropertyStorage],
        format: String,
        at url: URL
    ) throws {
        guard patch.explicitAdvisory == nil,
              validatedPatch.customFields.values.allSatisfy({ $0 == .remove }),
              var propertyKeys = clearedNumberTextProperties(patch.numberText) else { return }
        var nativeKeys: Set<String> = []
        for (field, value) in validatedPatch.fields {
            guard value == .remove, let storage = fieldStorage[field],
                  case .nativeTextKey(let target) = storage.mechanism else { return }
            nativeKeys.insert(target.uppercased())
            nativeKeys.formUnion(storage.keysToRemove)
        }
        if format != "flac" {
            switch patch.artwork {
            case .unchanged: break
            case .replace(let artwork) where !artwork.isEmpty: return
            case .replace, .removeAll: nativeKeys.formUnion(["COVER ART (FRONT)", "COVER ART (BACK)"])
            }
        }
        propertyKeys.formUnion(validatedPatch.customFields.keys)
        try validatePrimaryTextRemoval(format: format, nativeKeys: nativeKeys, propertyKeys: propertyKeys, at: url)
    }

    internal nonisolated static func rejectWAVTrackClear(infoKeys: Set<String>) throws {
        guard infoKeys.contains("TRACKNUMBER") else { return }
        throw TagLibManagerError.unsupportedWritePolicy(
            "WAV track removal would leave a RIFF INFO IPRT value. Remove the INFO owner through the raw TRACKNUMBER property."
        )
    }

    nonisolated private static func validateWAVDeletionDoesNotResurfaceInfo(
        patch: MetadataPatch,
        validatedPatch: ValidatedMetadataPatch,
        fieldStorage: [MetadataFieldKey: SemanticPropertyStorage],
        at url: URL
    ) throws {
        let infoKeys = try TagLibMetadataExtractor.wavInfoPropertyKeys(at: url)
        guard !infoKeys.isEmpty else { return }

        if case .remove = validatedPatch.fields[.year],
           infoKeys.contains("DATE") || infoKeys.contains("ICRD") {
            throw TagLibManagerError.unsupportedWritePolicy(
                "WAV year removal would leave a RIFF INFO ICRD value. Remove the INFO owner through the raw DATE property."
            )
        }

        // Check whether a requested removal targets any field currently supplied by RIFF INFO.
        let nonInfoDateFields: Set<MetadataFieldKey> = [.year, .standaloneDate, .releaseDate, .originalReleaseDate]
        for (field, value) in validatedPatch.fields where value == .remove && !nonInfoDateFields.contains(field) {
            if field == .track || field == .trackTotal {
                continue
            }
            var candidateKeys: Set<String> = []
            if let storage = fieldStorage[field] {
                candidateKeys.formUnion(storage.keysToRemove.map { $0.uppercased() })
                if case .propertyMap(let key) = storage.mechanism {
                    candidateKeys.insert(key.uppercased())
                }
            }
            if let schema = MetadataFieldRegistry.schema(for: field) {
                candidateKeys.formUnion(schema.propertyMapKeys.map { $0.uppercased() })
            }
            if let resurfacedKey = candidateKeys.sorted().first(where: { infoKeys.contains($0) }) {
                throw TagLibManagerError.unsupportedWritePolicy(
                    "WAV \(field.rawValue) removal would leave a RIFF INFO \(resurfacedKey) value. Remove the INFO owner through the raw \(resurfacedKey) property."
                )
            }
        }

        if infoKeys.contains("TRACKNUMBER") {
            let clearsTrackPair: Bool
            if let text = patch.numberText?.trackNumberText, normalizedTrimmed(text).isEmpty {
                clearsTrackPair = true
            } else if validatedPatch.fields[.track] != nil || validatedPatch.fields[.trackTotal] != nil {
                let before = try readSnapshot(from: url)
                let trackAfter: Int = switch validatedPatch.fields[.track] {
                case .integer(let n): n
                case .remove: 0
                default: before.basic.track
                }
                let totalAfter: Int = switch validatedPatch.fields[.trackTotal] {
                case .integer(let n): n
                case .remove: 0
                default: before.basic.trackTotal
                }
                clearsTrackPair = trackAfter == 0 && totalAfter == 0
            } else {
                clearsTrackPair = false
            }
            if clearsTrackPair {
                try rejectWAVTrackClear(infoKeys: infoKeys)
            }
        }

        for (key, value) in validatedPatch.customFields where value == .remove {
            let upper = key.uppercased()
            if infoKeys.contains(upper) {
                throw TagLibManagerError.unsupportedWritePolicy(
                    "WAV \(upper) removal would leave a RIFF INFO \(upper) value. Remove the INFO owner through the raw \(upper) property."
                )
            }
        }
    }

    nonisolated private static func applyMetadataPatchValidatingAudio(
        _ patch: MetadataPatch,
        to url: URL,
        expectedVersion: MetadataFileVersion?,
        expectedAudioContent: MetadataAudioContentIdentity?
    ) throws -> MetadataWriteResult {
        guard !patch.isEmpty else { return MetadataWriteResult(warnings: []) }
        let ext = url.pathExtension.lowercased()
        let formatCapability = capability(forExtension: ext)
        let formatIdentifier = formatCapability?.identifier ?? ext
        let validatedPatch = try validate(patch, formatIdentifier: formatIdentifier)
        if case .replace(let artwork) = patch.artwork {
            try validateAPEArtwork(artwork, family: formatIdentifier)
        }
        for field in [MetadataFieldKey.movementNumber, .movementCount] {
            if case .integer(let value) = validatedPatch.fields[field] {
                try validateNativeMovement(value, field: field, for: url)
            }
        }
        let trackPairFields: Set<MetadataFieldKey> = [.track, .trackTotal]
        let discPairFields: Set<MetadataFieldKey> = [.disc, .discTotal]
        if patch.numberText?.trackNumberText != nil,
           !trackPairFields.isDisjoint(with: validatedPatch.fields.keys) {
            throw MetadataPatchValidationError.conflictingNumberRepresentations
        }
        if patch.numberText?.discNumberText != nil,
           !discPairFields.isDisjoint(with: validatedPatch.fields.keys) {
            throw MetadataPatchValidationError.conflictingNumberRepresentations
        }
        guard !ext.isEmpty, TagLibMetadataExtractor.isWritableFormat(ext) else {
            throw TagLibManagerError.unsupportedFormat
        }
        let fieldFormats = formatCapability?.metadataFieldFormats ?? []
        if let capability = formatCapability {
            let requestedFields = Set(validatedPatch.fields.keys)
                .union(patch.explicitAdvisory == nil ? [] : [.explicitContent])
                .union(patch.artwork == .unchanged ? [] : [.artwork])
                .union(patch.numberText?.trackNumberText == nil ? [] : [.track, .trackTotal])
                .union(patch.numberText?.discNumberText == nil ? [] : [.disc, .discTotal])
            if let unsupported = requestedFields
                .filter({ capability.writeSupport(for: $0) == .unsupported })
                .sorted(by: { $0.rawValue < $1.rawValue })
                .first {
                throw MetadataPatchValidationError.unsupportedFieldForFormat(
                    field: unsupported,
                    format: capability.identifier
                )
            }
        }

        // MP4 movement components have independent integer atoms, unlike
        // shared ID3 MVIN. Route them through the registry's native planner.
        let structuredNumberPairFields: Set<MetadataFieldKey> = Set([
            .track, .trackTotal, .disc, .discTotal, .movementNumber, .movementCount,
        ]).subtracting(formatIdentifier == "mp4" ? [.movementNumber, .movementCount] : [])
        let fieldStorage = try validatedPatch.fields.reduce(into: [MetadataFieldKey: SemanticPropertyStorage]()) {
            result, entry in
            guard !structuredNumberPairFields.contains(entry.key) else { return }
            result[entry.key] = try semanticStorage(for: entry.key, formatIdentifier: formatIdentifier, formats: fieldFormats)
        }

        // Format-level numberText rejection happens before any staging copy.
        // The staged file re-resolves the same pair against its own snapshot so
        // a concurrent change cannot bypass the captured-version checks.
        if let numberText = patch.numberText {
            let preflightVersion = try fileVersion(at: url)
            if let expectedVersion, expectedVersion != preflightVersion {
                throw TagLibManagerError.fileChanged
            }
            let preflightSnapshot = try readSnapshot(from: url)
            _ = try resolveNumberTextPairs(numberText, from: preflightSnapshot, fileURL: url)
        }

        var trackerCommentProjection: String?
        return try MetadataFileTransaction.withAtomicMetadataWriteMutation(
            at: url,
            expectedVersion: expectedVersion,
            promotesLegacyFLACText: !validatedPatch.fields.isEmpty || !validatedPatch.customFields.isEmpty
                || patch.explicitAdvisory != nil || patch.numberText != nil,
            validateBeforeStaging: {
                if formatIdentifier == "asf" {
                    var properties: [String: [String]] = [:]
                    var native = validatedPatch.customFields.mapValues(\.propertyMapValues)
                    for (field, value) in validatedPatch.fields {
                        switch fieldStorage[field]?.mechanism {
                        case .propertyMap(let key): properties[key] = value.propertyMapValues
                        case .nativeTextKey(let key): native[key] = value.propertyMapValues
                        default: break
                        }
                    }
                    try validateASFTextWrite(properties, at: url)
                    try validateASFTextWrite(native, native: true, at: url)
                }
                if formatIdentifier == "asf", case .replace(let artwork) = patch.artwork {
                    try validateASFStructuredWrite(bridgePayload(
                        from: StructuredMetadata(artwork: artwork), includeProperties: false,
                        replacingCollections: [.artwork], riffPolicy: .preserveInfo
                    ), at: url)
                }
                if TrackerCommentSlots.applies(to: url), let comment = validatedPatch.fields[.comment] {
                    trackerCommentProjection = try TrackerCommentSlots.projectedComment(comment.propertyMapValues, at: url)
                }
                if ext == "wav" {
                    try validateWAVDeletionDoesNotResurfaceInfo(
                        patch: patch,
                        validatedPatch: validatedPatch,
                        fieldStorage: fieldStorage,
                        at: url
                    )
                }
                if hasNativeTextPrimary(formatIdentifier) {
                    try validateNativeTextRemovalsKeepPrimaryTag(
                        patch: patch, validatedPatch: validatedPatch, fieldStorage: fieldStorage,
                        format: formatIdentifier, at: url
                    )
                }
                if ["mpeg-id3", "mpeg-aac", "trueaudio"].contains(formatIdentifier),
                   try TagLibMetadataExtractor.hasSecondaryLegacyTag(at: url).boolValue {
                    try validatePatchDoesNotEmptyPrimaryID3v2(
                        patch: patch,
                        validatedPatch: validatedPatch,
                        fieldStorage: fieldStorage,
                        at: url
                    )
                }
            }
        ) { mutationURL in
            if let expectedAudioContent {
                try requireAudioContent(at: mutationURL, matching: expectedAudioContent)
            }
            let before = try readSnapshot(from: mutationURL)
            if before.structured.id3v2MajorVersion == 3 {
                if let field = validatedPatch.fields.keys.first(where: {
                    [.year, .standaloneDate, .releaseDate, .originalReleaseDate].contains($0)
                }) {
                    throw MetadataPatchValidationError.unsupportedFieldForFormat(field: field, format: "ID3v2.3 independent dates (read-only)")
                }
                if let reason = ID3v23DateSafety.unpreservableReason(in: before.structured.id3v2Frames) {
                    throw TagLibManagerError.unsupportedWritePolicy(reason)
                }
            }
            var warnings: [String] = []
            var propertyValues: [String: [String]] = [:]
            var keysToRemove: Set<String> = []
            var nativeFieldAliases: Set<String> = []
            var nativeAtoms: [StructuredMP4Atom] = []
            let patchesNumberPair = !structuredNumberPairFields.isDisjoint(with: validatedPatch.fields.keys)
            var expectedNumberPairs: [MetadataFieldKey: Int] = [:]
            var numberMutations: [() throws -> Void] = []
            var numberInventory: MetadataNumberingInventory?

            if patchesNumberPair {
                let current = before.basic
                let inventory = numberingInventory(from: before)
                numberInventory = inventory
                let updatesTrackPair = validatedPatch.fields[.track] != nil || validatedPatch.fields[.trackTotal] != nil
                let updatesDiscPair = validatedPatch.fields[.disc] != nil || validatedPatch.fields[.discTotal] != nil
                var track = updatesTrackPair ? try automaticNumberValue(in: inventory.track, number: true,
                    replacement: validatedPatch.fields[.track], field: "track") : current.track
                var trackTotal = updatesTrackPair ? try automaticNumberValue(in: inventory.track, number: false,
                    replacement: validatedPatch.fields[.trackTotal], field: "trackTotal") : current.trackTotal
                var disc = updatesDiscPair ? try automaticNumberValue(in: inventory.disc, number: true,
                    replacement: validatedPatch.fields[.disc], field: "disc") : current.disc
                var discTotal = updatesDiscPair ? try automaticNumberValue(in: inventory.disc, number: false,
                    replacement: validatedPatch.fields[.discTotal], field: "discTotal") : current.discTotal
                var movementNumber = current.movementNumber
                var movementCount = current.movementCount

                func patchedInteger(_ value: MetadataPatchValue, current: Int) -> Int {
                    switch value {
                    case .integer(let integer): integer
                    case .remove: 0
                    default: current
                    }
                }

                if let value = validatedPatch.fields[.track] {
                    track = patchedInteger(value, current: track)
                }
                if let value = validatedPatch.fields[.trackTotal] {
                    trackTotal = patchedInteger(value, current: trackTotal)
                }
                if let value = validatedPatch.fields[.disc] {
                    disc = patchedInteger(value, current: disc)
                }
                if let value = validatedPatch.fields[.discTotal] {
                    discTotal = patchedInteger(value, current: discTotal)
                }
                if let value = validatedPatch.fields[.movementNumber] {
                    movementNumber = patchedInteger(value, current: movementNumber)
                }
                if let value = validatedPatch.fields[.movementCount] {
                    movementCount = patchedInteger(value, current: movementCount)
                }

                let updatesMovementPair = structuredNumberPairFields.contains(.movementNumber)
                    && (validatedPatch.fields[.movementNumber] != nil || validatedPatch.fields[.movementCount] != nil)
                if updatesTrackPair {
                    try validateNativeNumberPair(number: track, total: trackTotal, field: .track, for: url)
                }
                if updatesDiscPair {
                    try validateNativeNumberPair(number: disc, total: discTotal, field: .disc, for: url)
                }

                if updatesTrackPair {
                    expectedNumberPairs[.track] = track
                    expectedNumberPairs[.trackTotal] = trackTotal
                }
                if updatesDiscPair {
                    expectedNumberPairs[.disc] = disc
                    expectedNumberPairs[.discTotal] = discTotal
                }
                if updatesMovementPair {
                    expectedNumberPairs[.movementNumber] = movementNumber
                    expectedNumberPairs[.movementCount] = movementCount
                }

                numberMutations.append {
                    try TagLibMetadataExtractor.writeNumberPairsInPlace(
                        trackNumber: track,
                        totalTracks: trackTotal,
                        updateTrackPair: updatesTrackPair,
                        discNumber: disc,
                        totalDiscs: discTotal,
                        updateDiscPair: updatesDiscPair,
                        movementNumber: movementNumber,
                        movementCount: movementCount,
                        updateMovementPair: updatesMovementPair,
                        to: mutationURL
                    )
                }
            }

            if let numberText = patch.numberText {
                if numberInventory == nil { numberInventory = numberingInventory(from: before) }
                let resolved = try resolveNumberTextPairs(
                    numberText, from: before, fileURL: mutationURL
                )
                let trackPair = resolved.track
                let discPair = resolved.disc
                numberMutations.append {
                    try TagLibMetadataExtractor.writeNumberPairsInPlace(
                        trackNumber: trackPair?.number ?? 0,
                        totalTracks: trackPair?.total ?? 0,
                        updateTrackPair: trackPair != nil,
                        discNumber: discPair?.number ?? 0,
                        totalDiscs: discPair?.total ?? 0,
                        updateDiscPair: discPair != nil,
                        movementNumber: 0,
                        movementCount: 0,
                        updateMovementPair: false,
                        to: mutationURL
                    )
                }
                numberMutations.append {
                    try TagLibMetadataExtractor.writeTrackNumberTextInPlace(
                        numberText.trackNumberText,
                        discNumberText: numberText.discNumberText,
                        to: mutationURL
                    )
                }
                if let trackPair {
                    expectedNumberPairs[.track] = trackPair.number
                    expectedNumberPairs[.trackTotal] = trackPair.total
                }
                if let discPair {
                    expectedNumberPairs[.disc] = discPair.number
                    expectedNumberPairs[.discTotal] = discPair.total
                }
            }

            var id3Frames: [StructuredID3v2Frame] = []
            var nativeTextValues: [String: [String]] = [:]
            var nativeTextRemovals: Set<String> = []
            for (field, value) in validatedPatch.fields where !structuredNumberPairFields.contains(field) {
                guard let storage = fieldStorage[field] else { continue }
                switch storage.mechanism {
                case .mp4Atom:
                    nativeFieldAliases.formUnion(storage.keysToRemove)
                    nativeAtoms.append(contentsOf: storage.nativeAliasesToRemove.map {
                        StructuredMP4Atom(key: $0, type: "stringList", values: [], remove: true)
                    })
                    if let atom = structuredMP4Atom(for: storage.mechanism, value: value) {
                        nativeAtoms.append(atom)
                    }
                case .id3Frame(var frame):
                    nativeFieldAliases.formUnion(storage.keysToRemove)
                    if !basicDateFields.contains(field) {
                        for original in before.structured.id3v2Frames where original.frameID == "TXXX" {
                            guard let description = original.description,
                                  MetadataFieldRegistry.schema(forPropertyMapKey: description)?.key == field else { continue }
                            id3Frames.append(.init(frameID: "TXXX", type: "userText", description: description))
                        }
                    }
                    frame.values = value.propertyMapValues
                    id3Frames.append(frame)
                case .nativeTextKey(let key):
                    nativeFieldAliases.formUnion(storage.keysToRemove)
                    nativeTextRemovals.formUnion(storage.keysToRemove)
                    if value.propertyMapValues.isEmpty {
                        nativeTextRemovals.insert(key)
                    } else {
                        nativeTextValues[key] = value.propertyMapValues
                    }
                case .propertyMap(let key):
                    keysToRemove.formUnion(storage.keysToRemove)
                    if !value.propertyMapValues.isEmpty {
                        propertyValues[key] = value.propertyMapValues
                    }
                }
            }

            // Scalar comments/lyrics own every qualified native entry.
            for field in [MetadataFieldKey.comment, .lyrics] where validatedPatch.fields[field] != nil {
                let prefix = field == .comment ? "COMMENT:" : "LYRICS:"
                for entry in before.raw.properties where entry.key.uppercased().hasPrefix(prefix) {
                    keysToRemove.insert(entry.key)
                }
            }

            for (key, value) in validatedPatch.customFields {
                if formatIdentifier == "asf" {
                    // ASF PropertyMap cannot represent arbitrary attributes.
                    nativeTextRemovals.insert(key)
                    if !value.propertyMapValues.isEmpty { nativeTextValues[key] = value.propertyMapValues }
                } else {
                    keysToRemove.insert(key)
                    if !value.propertyMapValues.isEmpty { propertyValues[key] = value.propertyMapValues }
                }
            }

            if let advisory = patch.explicitAdvisory {
                let bridgeAdvisory: TagLibExplicitAdvisory = switch advisory {
                case .unspecified: .unspecified
                case .notExplicit: .notExplicit
                case .clean: .clean
                case .explicit: .explicit
                }
                try TagLibMetadataExtractor.writeExplicitAdvisoryInPlace(
                    bridgeAdvisory,
                    to: mutationURL
                )
            }

            func mutateNativeText() throws {
                if !nativeTextValues.isEmpty || !nativeTextRemovals.isEmpty {
                    try TagLibMetadataExtractor.applyNativeTextKeyValuesInPlace(
                        nativeTextValues,
                        removingKeys: Array(nativeTextRemovals),
                        to: mutationURL
                    )
                }
            }
            func mutateProperties() throws {
                if !propertyValues.isEmpty || !keysToRemove.isEmpty {
                    if ext == "wav" {
                        try TagLibMetadataExtractor.applyPropertyMapValuesPreservingInfoSurfaceInPlace(
                            propertyValues, removingKeys: Array(keysToRemove), preserveInfoOnlyValues: false, to: mutationURL)
                    } else {
                        try TagLibMetadataExtractor.applyPropertyMapValuesInPlace(
                            propertyValues, removingKeys: Array(keysToRemove), to: mutationURL)
                    }
                }
            }

            // A save checks primary authority after each bridge operation.
            // When a different surface supplies the surviving item, write
            // that item before a deletion can temporarily empty the tag.
            let nativePrimary = hasNativeTextPrimary(formatIdentifier)
            func mutateArtwork() throws {
                let images: [StructuredArtwork]
                switch patch.artwork {
                case .unchanged: return
                case .replace(let replacements): images = replacements
                case .removeAll: images = []
                }
                try TagLibMetadataExtractor.writeStructuredMetadataInPlace(
                    bridgePayload(
                        from: StructuredMetadata(artwork: images),
                        includeProperties: false,
                        replacingCollections: [.artwork],
                        riffPolicy: .preserveInfo
                    ), to: mutationURL
                )
            }
            let writesPrimaryArtwork: Bool
            if nativePrimary, formatIdentifier != "flac", case .replace(let images) = patch.artwork {
                writesPrimaryArtwork = !images.isEmpty
            } else {
                writesPrimaryArtwork = false
            }
            let writesNumberItem = nativePrimary && propertyValues.isEmpty && nativeTextValues.isEmpty
                && !writesPrimaryArtwork && expectedNumberPairs.values.contains(where: { $0 > 0 })
                && (!nativeTextRemovals.isEmpty || !keysToRemove.isEmpty || patch.artwork != .unchanged)
            if writesNumberItem {
                for mutation in numberMutations { try mutation() }
            }
            if writesPrimaryArtwork { try mutateArtwork() }
            if nativePrimary, nativeTextValues.isEmpty, !propertyValues.isEmpty {
                try mutateProperties()
                try mutateNativeText()
            } else {
                try mutateNativeText()
                try mutateProperties()
            }

            let numberingGroups = numberInventory.map { [
                (expectedNumberPairs[.track] != nil, $0.track),
                (expectedNumberPairs[.disc] != nil, $0.disc),
            ] } ?? []
            var retiredNumberProvenance = Set<String>()
            for (edited, group) in numberingGroups where edited {
                retiredNumberProvenance.formUnion(group.privateTexts.map(\.identity))
            }
            nativeAtoms.append(contentsOf: retiredNumberProvenance.sorted().map {
                StructuredMP4Atom(key: $0, type: "stringList", remove: true)
            })

            if before.structured.id3v2MajorVersion == 3 {
                id3Frames.append(contentsOf: ID3v23DateSafety.preservationFrames(
                    in: before.structured.id3v2Frames
                ))
            }

            if !nativeAtoms.isEmpty || !id3Frames.isEmpty {
                try TagLibMetadataExtractor.writeStructuredMetadataInPlace(
                    bridgePayload(
                        from: StructuredMetadata(id3v2Frames: id3Frames, mp4Atoms: nativeAtoms),
                        includeProperties: false,
                        replacingCollections: [],
                        riffPolicy: .preserveInfo
                    ),
                    to: mutationURL
                )
            }

            if !writesPrimaryArtwork { try mutateArtwork() }

            // PropertyMap replay can normalize native number pairs. Emit their
            // exact requested representation after other mutation surfaces.
            for mutation in numberMutations { try mutation() }
            let projections = try MetadataProjectionReader.complete(from: mutationURL)
            let afterRaw = rawMetadataDump(fromBridgeDictionary: projections.raw)
            let afterStructured = structuredMetadata(fromBridgeDictionary: projections.structured)
            if before.structured.id3v2MajorVersion == 3 {
                warnings.append(contentsOf: ID3v23DateSafety.unexpectedChanges(
                    before: before.structured.id3v2Frames,
                    after: afterStructured.id3v2Frames
                ))
            }
            let afterBasic = basicMetadata(
                fromBridgeMetadata: projections.basic,
                rawDump: afterRaw,
                fileExtension: mutationURL.pathExtension,
                structured: afterStructured
            )
            for identity in retiredNumberProvenance where afterStructured.mp4Atoms.contains(where: { $0.key == identity }) {
                warnings.append("Edited numbering provenance remains after save: \(identity).")
            }
            // Retirement must never touch the counterpart group's provenance.
            for (edited, group) in numberingGroups where !edited {
                let identities = Set(group.privateTexts.map(\.identity))
                if before.structured.mp4Atoms.filter({ identities.contains($0.key) })
                    != afterStructured.mp4Atoms.filter({ identities.contains($0.key) }) {
                    warnings.append("Unedited numbering provenance changed during save.")
                }
            }
            var intentionallyChangedKeys = keysToRemove.union(nativeFieldAliases)
            for field in validatedPatch.fields.keys {
                intentionallyChangedKeys.formUnion(
                    MetadataFieldRegistry.schema(for: field)?.propertyMapKeys ?? []
                )
            }
            for field in expectedNumberPairs.keys {
                intentionallyChangedKeys.formUnion(MetadataFieldRegistry.schema(for: field)?.propertyMapKeys ?? [])
            }
            if patch.explicitAdvisory != nil {
                intentionallyChangedKeys.formUnion(["ITUNESADVISORY", "ADVISORY", "EXPLICITCONTENT", "EXPLICIT", "RTNG"])
            }
            // Engine DATE can project YEAR or standalone DATE depending on tag
            // contents. Native ownership is verified below, so that projection
            // must not make an independent DATE removal fail spuriously.
            if validatedPatch.fields[.year] != nil
                || validatedPatch.fields[.standaloneDate] != nil {
                intentionallyChangedKeys.insert("DATE")
            }
            // TagLib projects MP4 ©grp as PropertyMap GROUPING, although
            // semantic GROUPING belongs to the independent iTunes freeform.
            // Allow this engine projection only for a Content Group edit;
            // exact native siblings are still checked below.
            let isMP4 = formatIdentifier == "mp4"
            if isMP4, validatedPatch.fields[.contentGroup] != nil {
                intentionallyChangedKeys.insert("GROUPING")
            }
            if (isMP4 || fieldFormats.contains(.id3v2)), validatedPatch.fields[.encoderSettings] != nil {
                intentionallyChangedKeys.insert("ENCODING")
            }
            let primaryID3 = ["mpeg-id3", "mpeg-aac", "wav", "aiff", "trueaudio", "dsf", "dsdiff"]
                .contains(formatIdentifier)
            if (primaryID3 || formatIdentifier == "asf"), validatedPatch.fields[.contentGroup] != nil {
                // TagLib projects TIT1 and ASF Content Group as WORK.
                // Exact native siblings are verified separately below.
                intentionallyChangedKeys.insert("WORK")
            }
            let beforeValues = exactPropertyValues(before.raw)
            let afterValues = exactPropertyValues(afterRaw)
            let promotedMPEG = ["mpeg-id3", "mpeg-aac"].contains(formatIdentifier)
                && before.structured.id3v2MajorVersion == nil && afterStructured.id3v2MajorVersion != nil
            let promotedValues = promotedMPEG ? promotedMPEGNativeValues(afterStructured) : [:]
            var legacyValues = beforeValues
            if promotedMPEG {
                // APE exposes independent native keys, while ID3v1 uses the
                // engine's DATE key for its year. Verify the actual ID3 owners below.
                if legacyValues["YEAR"] == nil, !before.basic.year.isEmpty, before.basic.date.isEmpty {
                    legacyValues["YEAR"] = legacyValues.removeValue(forKey: "DATE")
                }
                intentionallyChangedKeys.formUnion(mpegMigrationFields.compactMap {
                    MetadataFieldRegistry.schema(for: $0)?.semanticKey
                })
            }
            for key in Set(beforeValues.keys).union(afterValues.keys) {
                // MP4 may expose a known field through its freeform alias.
                let unqualified = key.hasPrefix("----:COM.APPLE.ITUNES:")
                    ? String(key.dropFirst("----:COM.APPLE.ITUNES:".count)) : key
                guard !intentionallyChangedKeys.contains(unqualified) else { continue }
                if beforeValues[key] != afterValues[key] {
                    warnings.append("Unedited PropertyMap field \(key) changed during the patch.")
                }
            }
            // PropertyMap aliases can overlap semantic identities. Exact native
            // Xiph/APE date values must remain unchanged even when their engine
            // spelling appears in intentionallyChangedKeys for another field.
            let nativeTextDateFamily = ["flac", "ogg-vorbis", "ogg-opus", "ogg-flac", "ogg-speex", "ape", "wavpack", "musepack"]
                .contains(formatIdentifier)
            if nativeTextDateFamily {
                for (field, key) in [(MetadataFieldKey.year, "YEAR"), (.standaloneDate, "DATE"),
                                     (.releaseDate, "RELEASEDATE"), (.originalReleaseDate, "ORIGINALDATE")] {
                    let changed = validatedPatch.fields[field] != nil
                    guard !changed else { continue }
                    let old = before.structured.properties.filter { $0.key.uppercased() == key }
                    let new = afterStructured.properties.filter { $0.key.uppercased() == key }
                    if old != new { warnings.append("Unedited native date field \(key) changed during the patch.") }
                }
            }
            let dateFields: [MetadataFieldKey] = [.year, .standaloneDate, .releaseDate, .originalReleaseDate]
            let identifier = formatIdentifier
            let independentNativeFields = dateFields
                + (identifier == "mp4" || primaryID3 ? [.contentGroup, .grouping, .work] : [])
                + (identifier == "mp4" || primaryID3 ? [.encodedBy, .encoderSettings] : [])
                + (identifier == "mp4" ? [.movementNumber, .movementCount] : [])
            for field in independentNativeFields {
                guard validatedPatch.fields[field] == nil,
                      let schema = MetadataFieldRegistry.schema(for: field) else { continue }
                if promotedMPEG, mpegMigrationFields.contains(field) {
                    let key = schema.semanticKey
                    if legacyValues[key] != promotedValues[key] {
                        warnings.append("Migrated MPEG field \(key) differs after save.")
                    }
                } else if identifier == "mp4" {
                    let keys = Set(schema.targets(for: .mp4).map { target in
                        target.storage == .mp4Freeform
                            ? "----:com.apple.iTunes:" + target.nativeIdentity : target.nativeIdentity
                    }).union(mp4ReadAliasDescriptions(for: field).map { "----:com.apple.iTunes:" + $0 })
                    if before.structured.mp4Atoms.filter({ keys.contains($0.key) })
                        != afterStructured.mp4Atoms.filter({ keys.contains($0.key) }) {
                        let kind = dateFields.contains(field) ? "date field" : "field"
                        warnings.append("Unedited native \(kind) \(field.rawValue) changed during the patch.")
                    }
                } else if !nativeTextDateFamily,
                          fieldFormats.contains(.id3v2) {
                    let targets = schema.targets(for: .id3v23) + schema.targets(for: .id3v24)
                    func owned(_ frame: StructuredID3v2Frame) -> Bool {
                        targets.contains { target in
                            target.storage == .userTextFrame
                                ? frame.frameID == "TXXX" && frame.description == target.nativeIdentity
                                : frame.frameID == target.nativeIdentity
                        }
                    }
                    // Other formats may project a pre-ID3v2 year as DATE.
                    let promotedLegacyYear = field == .year && before.structured.id3v2Frames.isEmpty
                        && before.raw.properties.first(where: { $0.key == "DATE" })?.values == [afterBasic.year]
                    if !promotedLegacyYear, before.structured.id3v2Frames.filter(owned) != afterStructured.id3v2Frames.filter(owned) {
                        warnings.append("Unedited native date field \(field.rawValue) changed during the patch.")
                    }
                }
            }
            if patch.artwork == .unchanged, before.structured.artwork != afterStructured.artwork {
                warnings.append("Unedited artwork changed during the patch.")
            }
            for (field, expected) in expectedNumberPairs {
                let actual = switch field {
                case .track: afterBasic.track
                case .trackTotal: afterBasic.trackTotal
                case .disc: afterBasic.disc
                case .discTotal: afterBasic.discTotal
                case .movementNumber: afterBasic.movementNumber
                case .movementCount: afterBasic.movementCount
                default: expected
                }
                if actual != expected {
                    warnings.append("Patched field \(field.rawValue) differs after save (expected \(expected), got \(actual)).")
                }
            }
            for (field, value) in validatedPatch.fields where expectedNumberPairs[field] == nil {
                guard let storage = fieldStorage[field] else { continue }
                // Grouping's display can still read a case-distinct freeform
                // after the exact canonical MP4 item has been removed.
                let verifiesExactGroupingRemoval = isMP4 && field == .grouping && value == .remove
                let actual: [String]
                switch storage.mechanism {
                case .mp4Atom(let key, let type):
                    let atom = afterStructured.mp4Atoms.first { $0.key == key }
                    if value == .remove {
                        actual = atom == nil ? [] : (atom?.values ?? [atom?.value ?? ""])
                        if let atom, verifiesExactGroupingRemoval || !atom.values.isEmpty || !atom.value.isEmpty {
                            warnings.append("Patched field \(field.rawValue) remains after removal.")
                        }
                    } else if type == "stringList" {
                        actual = atom?.values ?? []
                    } else if type == "bool" {
                        actual = [structuredBoolean(atom?.value ?? "") == true ? "1" : "0"]
                    } else {
                        actual = [Int(atom?.value ?? "") ?? 0].map(String.init)
                    }
                    let stale = afterStructured.mp4Atoms.filter {
                        storage.nativeAliasesToRemove.contains($0.key)
                    }
                    if !stale.isEmpty {
                        warnings.append("Patched field \(field.rawValue) has stale native aliases.")
                    }
                case .id3Frame(let expectedFrame):
                    if expectedFrame.type == "versionedText" {
                        let frameIDs = [expectedFrame.v23ID, expectedFrame.v24ID].compactMap { $0 }
                        let descriptions = [expectedFrame.v23Description, expectedFrame.v24Description].compactMap { $0 }
                        if value == .remove {
                            let remains = afterStructured.id3v2Frames.contains { frame in
                                frameIDs.contains(frame.frameID)
                                    || (frame.frameID == "TXXX" && descriptions.contains(frame.description ?? ""))
                            }
                            if remains {
                                warnings.append("Patched field \(field.rawValue) remains after removal.")
                            }
                            actual = remains ? value.propertyMapValues : []
                        } else {
                            let matching = afterStructured.id3v2Frames.first { frame in
                                frameIDs.contains(frame.frameID)
                                    || (frame.frameID == "TXXX" && descriptions.contains(frame.description ?? ""))
                            }
                            actual = matching.map { $0.values.isEmpty ? [$0.value] : $0.values } ?? []
                        }
                    } else {
                        let matching = afterStructured.id3v2Frames.first {
                            $0.frameID == expectedFrame.frameID && $0.description == expectedFrame.description
                        }
                        actual = matching?.values ?? []
                    }
                case .nativeTextKey(let key), .propertyMap(let key):
                    // TagLib exposes these exact APE owners under its
                    // canonical PropertyMap dialect rather than native names.
                    let isAPE = ["ape", "wavpack", "musepack"].contains(formatIdentifier)
                    let projectionKey: String = isAPE ? ([
                        "ALBUM ARTIST": "ALBUMARTIST",
                        "MIXARTIST": "REMIXER",
                        "MUSICBRAINZ_ALBUMTYPE": "RELEASETYPE",
                        "MUSICBRAINZ_ALBUMSTATUS": "RELEASESTATUS",
                    ][key] ?? key) : key
                    let asfValues = afterStructured.asfAttributes
                        .filter { key.caseInsensitiveCompare($0.key) == .orderedSame }
                        .map(\.value)
                    if case .nativeTextKey = storage.mechanism,
                       formatIdentifier == "asf" {
                        // Native absence is authoritative. Engine DATE can
                        // still project WM/Year after independent DATE removal.
                        actual = asfValues
                    } else {
                        actual = !asfValues.isEmpty
                            ? asfValues
                            : afterRaw.properties.first {
                                projectionKey.caseInsensitiveCompare($0.key) == .orderedSame
                            }?.values ?? []
                    }
                }
                if field == .comment, let trackerCommentProjection {
                    if actual != [trackerCommentProjection] || afterBasic.comment != (value.propertyMapValues.first ?? "") {
                        warnings.append("Patched tracker comment differs from its native-slot readback.")
                    }
                    continue
                }
                if !verifiesExactGroupingRemoval,
                   MetadataFieldRegistry.schema(for: field)?.acceptedPatchValueKinds.contains(.text) == true,
                   let semantic = basicProjectionValue(for: field, metadata: afterBasic) {
                    switch value {
                    case .text(let expected) where semantic != expected:
                        warnings.append("Patched semantic field \(field.rawValue) differs after save.")
                    case .remove where !semantic.isEmpty:
                        warnings.append("Patched semantic field \(field.rawValue) remains after removal.")
                    default: break
                    }
                }
                if actual != value.propertyMapValues {
                    warnings.append("Patched field \(field.rawValue) differs after save.")
                }
            }
            let formats = fieldFormats
            // FLAC may contain secondary ID3 tags, but its semantic comment
            // writes use Xiph. Verify the active family, not every possible tag.
            if formats.contains(.id3v2), !nativeTextDateFamily, !formats.contains(.asf) {
                for field in [MetadataFieldKey.comment, .lyrics] {
                    guard let value = validatedPatch.fields[field] else { continue }
                    let texts = field == .comment ? afterStructured.comments.map(\.text) : afterStructured.lyrics.map(\.text)
                    if texts != value.propertyMapValues {
                        warnings.append("Patched native \(field.rawValue) collection differs after save.")
                    }
                }
            }
            for (key, value) in validatedPatch.customFields {
                let actual: [String]
                if formatIdentifier == "asf" {
                    actual = afterStructured.asfAttributes.filter {
                        $0.key.caseInsensitiveCompare(key) == .orderedSame
                    }.map(\.value)
                } else {
                    actual = afterRaw.properties.first {
                        $0.key.caseInsensitiveCompare(key) == .orderedSame
                    }?.values ?? []
                }
                if actual != value.propertyMapValues {
                    warnings.append("Patched custom field \(key) differs after save.")
                }
            }
            if let advisory = patch.explicitAdvisory, afterBasic.explicitAdvisory != advisory {
                warnings.append("Patched explicit advisory differs after save.")
            }
            if let numberText = patch.numberText {
                if let trackNumberText = numberText.trackNumberText {
                    let expectedTrackText = trackNumberText.trimmingCharacters(in: .whitespacesAndNewlines)
                    let expectedTrackPair = parseNumberPair(expectedTrackText)
                    let trackPairStoredAcrossFields = afterBasic.track == expectedTrackPair.number &&
                        afterBasic.trackTotal == (expectedNumberPairs[.trackTotal] ?? expectedTrackPair.total)
                    if afterBasic.trackNumberText != expectedTrackText && !trackPairStoredAcrossFields {
                        warnings.append("Patched track number text differs after save.")
                    }
                }
                if let discNumberText = numberText.discNumberText {
                    let expectedDiscText = discNumberText.trimmingCharacters(in: .whitespacesAndNewlines)
                    let expectedDiscPair = parseNumberPair(expectedDiscText)
                    let discPairStoredAcrossFields = afterBasic.disc == expectedDiscPair.number &&
                        afterBasic.discTotal == (expectedNumberPairs[.discTotal] ?? expectedDiscPair.total)
                    if afterBasic.discNumberText != expectedDiscText && !discPairStoredAcrossFields {
                        warnings.append("Patched disc number text differs after save.")
                    }
                }
            }
            switch patch.artwork {
            case .unchanged: break
            case .replace(let expected):
                if expected.count != afterStructured.artwork.count ||
                    !zip(expected, afterStructured.artwork).allSatisfy({ structuredArtworkMatches($0, $1) }) {
                    warnings.append("Patched artwork differs after save.")
                }
            case .removeAll where !afterStructured.artwork.isEmpty:
                warnings.append("Patched artwork removal could not be confirmed.")
            default: break
            }

            try throwOnVerificationFailures(warnings)
            return MetadataWriteResult(warnings: warnings)
        }
    }


}
