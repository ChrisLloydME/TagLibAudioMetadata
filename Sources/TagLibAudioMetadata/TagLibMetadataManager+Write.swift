//
//  TagLibMetadataManager+Write.swift
//  TagLibAudioMetadata
//

import Foundation
import CTagLibBridge
import CTagLibBridgeInternalAPI

extension TagLibMetadataManager {
    nonisolated static let basicDateFields: [MetadataFieldKey] = [.year, .standaloneDate, .releaseDate, .originalReleaseDate]

    nonisolated static func isRepresentableYearText(_ text: String) -> Bool {
        let trimmed = normalizedTrimmed(text)
        guard !trimmed.isEmpty else { return true }
        if trimmed.allSatisfy(\.isNumber) {
            return UInt32(trimmed).map { _ in true } ?? false
        }
        // Complete date text such as 2021-07-15 or 2021/07/15 is valid; the
        // stored value is not truncated to its first four characters.
        let scalars = Array(trimmed.unicodeScalars)
        guard scalars.count >= 5,
              scalars.prefix(4).allSatisfy({ CharacterSet.decimalDigits.contains($0) }),
              scalars[4] == "-" || scalars[4] == "/" || scalars[4] == "." else {
            return false
        }
        return true
    }

    nonisolated static func validateBasicMetadataForWrite(_ metadata: BasicMetadata) throws {
        guard isRepresentableYearText(metadata.year) else {
            throw MetadataValidationError.invalidYearText(metadata.year)
        }
        for field in BasicMetadata.editableFieldKeys {
            if basicProjectionValue(for: field, metadata: metadata)?.contains("\0") == true {
                throw MetadataValidationError.embeddedNull(location: field.rawValue)
            }
        }
        for value in [metadata.trackNumberText, metadata.discNumberText, metadata.artworkMIMEType ?? ""] {
            if value.contains("\0") {
                throw MetadataValidationError.embeddedNull(location: "number text or artwork MIME type")
            }
        }
        for (key, value) in metadata.customFields {
            if key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw MetadataValidationError.invalidCustomFieldKey(key)
            }
            if key.contains("\0") {
                throw MetadataValidationError.embeddedNull(location: "customFields key")
            }
            if value.contains("\0") {
                throw MetadataValidationError.embeddedNull(location: "customFields[\(key)]")
            }
            if MetadataFieldRegistry.schema(forHighLevelCustomKey: key) != nil {
                // Native containers can expose an unmapped attribute with a
                // schema-known spelling. Preserve a read projection unchanged;
                // new or edited values still require the raw/structured API.
                let original = metadata.originalCustomFieldProjection.first {
                    $0.key.caseInsensitiveCompare(key) == .orderedSame
                }?.value
                if original != value {
                    throw MetadataValidationError.knownFieldRequiresRawAPI(key)
                }
            }
        }
    }

    nonisolated static func basicProjectionValue(
        for field: MetadataFieldKey,
        metadata: BasicMetadata
    ) -> String? {
        switch field {
        case .title: metadata.title
        case .artist: metadata.artist
        case .album: metadata.album
        case .albumArtist: metadata.albumArtist
        case .year: metadata.year
        case .standaloneDate: metadata.date
        case .releaseDate: metadata.releaseDate
        case .originalReleaseDate: metadata.originalReleaseDate
        case .track: String(metadata.track)
        case .trackTotal: String(metadata.trackTotal)
        case .disc: String(metadata.disc)
        case .discTotal: String(metadata.discTotal)
        case .lyrics: metadata.lyrics
        case .comment: metadata.comment
        case .genre: metadata.genre
        case .composer: metadata.composer
        case .conductor: metadata.conductor
        case .remixer: metadata.remixer
        case .producer: metadata.producer
        case .engineer: metadata.engineer
        case .lyricist: metadata.lyricist
        case .publisher: metadata.publisher
        case .copyright: metadata.copyright
        case .encodedBy: metadata.encodedBy
        case .encoderSettings: metadata.encoderSettings
        case .isrc: metadata.isrc
        case .barcode: metadata.barcode
        case .catalogNumber: metadata.catalogNumber
        case .asin: metadata.asin
        case .releaseType: metadata.releaseType
        case .releaseStatus: metadata.releaseStatus
        case .releaseCountry: metadata.releaseCountry
        case .mediaType: metadata.mediaType
        case .work: metadata.work
        case .movement: metadata.movement
        case .movementNumber: String(metadata.movementNumber)
        case .movementCount: String(metadata.movementCount)
        case .discSubtitle: metadata.discSubtitle
        case .subtitle: metadata.subtitle
        case .grouping: metadata.grouping
        case .contentGroup: metadata.contentGroup
        case .artists: metadata.artists
        case .mood: metadata.mood
        case .language: metadata.language
        case .musicalKey: metadata.musicalKey
        case .bpm: String(metadata.bpm)
        case .compilation: metadata.isCompilation ? "1" : "0"
        case .sortTitle: metadata.sortTitle
        case .sortArtist: metadata.sortArtist
        case .sortAlbum: metadata.sortAlbum
        case .sortAlbumArtist: metadata.sortAlbumArtist
        case .sortComposer: metadata.sortComposer
        case .musicBrainzArtistID: metadata.musicBrainzArtistID
        case .musicBrainzAlbumID: metadata.musicBrainzAlbumID
        case .musicBrainzAlbumArtistID: metadata.musicBrainzAlbumArtistID
        case .musicBrainzTrackID: metadata.musicBrainzTrackID
        case .musicBrainzReleaseGroupID: metadata.musicBrainzReleaseGroupID
        case .musicBrainzReleaseTrackID: metadata.musicBrainzReleaseTrackID
        case .musicBrainzWorkID: metadata.musicBrainzWorkID
        case .acoustID: metadata.acoustID
        case .acoustIDFingerprint: metadata.acoustIDFingerprint
        case .musicIPPUID: metadata.musicIPPUID
        case .replayGainTrackGain: metadata.replayGainTrack
        case .replayGainAlbumGain: metadata.replayGainAlbum
        case .replayGainTrackPeak: metadata.replayGainTrackPeak
        case .replayGainAlbumPeak: metadata.replayGainAlbumPeak
        case .itunesAlbumID: metadata.itunesAlbumID
        case .itunesArtistID: metadata.itunesArtistID
        case .itunesCatalogID: metadata.itunesCatalogID
        case .itunesGenreID: metadata.itunesGenreID
        case .itunesMediaType: metadata.itunesMediaType
        case .itunesPurchaseDate: metadata.itunesPurchaseDate
        case .itunesNorm: metadata.itunesNorm
        case .itunesSMPB: metadata.itunesSMPB
        case .director: metadata.director
        case .itunesAccount: metadata.itunesAccount
        case .itunesComposerID: metadata.itunesComposerID
        case .itunesCountryID: metadata.itunesCountryID
        case .itunesGapless: metadata.itunesGapless ? "1" : "0"
        case .itunesHDVideo: metadata.itunesHDVideo ? "1" : "0"
        case .itunesOwner: metadata.itunesOwner
        case .rate: String(metadata.rate)
        case .showMovement: metadata.showMovement ? "1" : "0"
        case .storeDescription: metadata.storeDescription
        case .tvEpisode: String(metadata.tvEpisode)
        case .tvEpisodeID: metadata.tvEpisodeID
        case .tvNetwork: metadata.tvNetwork
        case .tvSeason: String(metadata.tvSeason)
        case .tvShow: metadata.tvShow
        case .tvShowSort: metadata.tvShowSort
        case .originalAlbum: metadata.originalAlbum
        case .originalArtist: metadata.originalArtist
        case .artistType: metadata.artistType
        case .artwork, .performer, .involvedPeople, .musicianCredits,
             .explicitContent, .trackerName, .custom:
            nil
        }
    }

    /// Low-level bridge entry point. Its parameter type comes from the
    /// `CTagLibBridge` module, so clients must import that module (or use the
    /// `TagLibAudioMetadataLowLevel` product) to name it. Prefer
    /// `replaceBasicMetadata` or `updateBasicMetadata` in facade-only clients.
    public nonisolated static func writeTagMetadata(
        _ metadata: TagLibAudioMetadata,
        to url: URL,
        verification: MetadataWriteVerificationContext = .none,
        expectedVersion: MetadataFileVersion? = nil
    ) throws -> MetadataWriteResult {
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty, TagLibMetadataExtractor.isWritableFormat(ext) else {
            throw TagLibManagerError.unsupportedFormat
        }
        for field in verification.expectedTextFields.keys where !isSupportedTextField(field) {
            throw MetadataValidationError.unsupportedVerificationTextField(field)
        }

        return try MetadataFileTransaction.withAtomicMetadataWriteMutation(at: url, expectedVersion: expectedVersion) { mutationURL in
            let before = try readSnapshot(from: mutationURL)
            if before.structured.id3v2MajorVersion == 3 {
                for (field, value) in [(MetadataFieldKey.year, metadata.year ?? ""), (.standaloneDate, metadata.standaloneDate ?? ""),
                    (.releaseDate, metadata.releaseDate ?? ""), (.originalReleaseDate, metadata.originalReleaseDate ?? "")] {
                    if value != basicProjectionValue(for: field, metadata: before.basic) {
                        throw MetadataPatchValidationError.unsupportedFieldForFormat(field: field, format: "ID3v2.3 independent dates (read-only)")
                    }
                }
                throw TagLibManagerError.unsupportedWritePolicy("Use version-checked Basic updates or typed patches to preserve ID3v2.3 dates.")
            }
            try TagLibMetadataExtractor.writeMetadataInPlace(metadata, to: mutationURL)
            let warnings = metadataWriteWarnings(for: mutationURL, verification: verification)
            try throwOnVerificationFailures(warnings)
            return MetadataWriteResult(warnings: warnings)
        }
    }

    /// Intentionally writes formatted track/disc number text. Unlike an ordinary
    /// Basic numeric edit, the supplied text is the authoritative input.
    ///
    /// Presence is intent: an omitted total resolves from the canonical sibling
    /// or strictly trustworthy legacy evidence, while a slash makes the total
    /// explicit (including zero and an empty component). The selected groups'
    /// exact private provenance is retired in the same staged transaction.
    @discardableResult
    public nonisolated static func writeTrackNumberText(
        _ trackNumberText: String,
        discNumberText: String?,
        to url: URL,
        verifyAfterWrite: Bool = true,
        expectedVersion: MetadataFileVersion? = nil
    ) throws -> MetadataWriteResult {
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty, TagLibMetadataExtractor.isWritableFormat(ext) else {
            throw TagLibManagerError.unsupportedFormat
        }

        // Reject malformed/out-of-range text and unresolved untouched siblings
        // before creating a staging copy, matching the number-text patch path.
        let preflightVersion = try fileVersion(at: url)
        if let expectedVersion, expectedVersion != preflightVersion {
            throw TagLibManagerError.fileChanged
        }
        let preflightSnapshot = try readSnapshot(from: url)
        let numberText = MetadataNumberTextPatch(trackNumberText: trackNumberText, discNumberText: discNumberText)
        _ = try resolveNumberTextPairs(numberText, from: preflightSnapshot, fileURL: url)

        return try MetadataFileTransaction.withAtomicMetadataWriteMutation(
            at: url,
            expectedVersion: expectedVersion,
            validateBeforeStaging: {
                if ext == "wav", normalizedTrimmed(trackNumberText).isEmpty {
                    try rejectWAVTrackClear(infoKeys: TagLibMetadataExtractor.wavInfoPropertyKeys(at: url))
                }
                try validateNumberTextDoesNotEmptyPrimaryID3v2(numberText, at: url)
                if let cleared = clearedNumberTextProperties(numberText) {
                    try validatePrimaryTextRemoval(
                        format: capability(forExtension: ext)?.identifier, propertyKeys: cleared, at: url
                    )
                }
            }
        ) { mutationURL in
            let before = try readSnapshot(from: mutationURL)
            let beforeInventory = numberingInventory(from: before)
            let resolved = try resolveNumberTextPairs(
                numberText, from: before, fileURL: mutationURL
            )

            if resolved.track != nil || resolved.disc != nil {
                try TagLibMetadataExtractor.writeNumberPairsInPlace(
                    trackNumber: resolved.track?.number ?? 0,
                    totalTracks: resolved.track?.total ?? 0,
                    updateTrackPair: resolved.track != nil,
                    discNumber: resolved.disc?.number ?? 0,
                    totalDiscs: resolved.disc?.total ?? 0,
                    updateDiscPair: resolved.disc != nil,
                    movementNumber: 0,
                    movementCount: 0,
                    updateMovementPair: false,
                    to: mutationURL
                )
            }
            try TagLibMetadataExtractor.writeTrackNumberTextInPlace(
                trackNumberText,
                discNumberText: discNumberText,
                to: mutationURL
            )

            var selectedGroups = Set<MetadataNumberGroup>()
            if resolved.track != nil { selectedGroups.insert(.track) }
            if resolved.disc != nil { selectedGroups.insert(.disc) }
            let retiredIdentities = selectedGroups
                .flatMap { ($0 == .track ? beforeInventory.track : beforeInventory.disc).privateTexts.map(\.identity) }
                .sorted()
            if !retiredIdentities.isEmpty {
                let removals = retiredIdentities.map {
                    StructuredMP4Atom(key: $0, type: "stringList", remove: true)
                }
                try TagLibMetadataExtractor.writeStructuredMetadataInPlace(
                    bridgePayload(
                        from: StructuredMetadata(mp4Atoms: removals),
                        includeProperties: false,
                        replacingCollections: [],
                        riffPolicy: .preserveInfo
                    ),
                    to: mutationURL
                )
            }

            guard verifyAfterWrite else { return MetadataWriteResult(warnings: []) }

            let projections = try MetadataProjectionReader.complete(from: mutationURL)
            let afterRaw = rawMetadataDump(fromBridgeDictionary: projections.raw)
            let afterStructured = structuredMetadata(fromBridgeDictionary: projections.structured)
            let afterBasic = basicMetadata(
                fromBridgeMetadata: projections.basic,
                rawDump: afterRaw,
                fileExtension: mutationURL.pathExtension,
                structured: afterStructured
            )
            var warnings: [String] = []
            if let track = resolved.track {
                if afterBasic.track != track.number {
                    warnings.append("Track number differs after save (expected \(track.number), got \(afterBasic.track)).")
                }
                if afterBasic.trackTotal != track.total {
                    warnings.append("Total tracks differs after save (expected \(track.total), got \(afterBasic.trackTotal)).")
                }
            }
            if let disc = resolved.disc {
                if afterBasic.disc != disc.number {
                    warnings.append("Disc number differs after save (expected \(disc.number), got \(afterBasic.disc)).")
                }
                if afterBasic.discTotal != disc.total {
                    warnings.append("Total discs differs after save (expected \(disc.total), got \(afterBasic.discTotal)).")
                }
            }
            for identity in retiredIdentities
                where afterStructured.mp4Atoms.contains(where: { $0.key == identity }) {
                warnings.append("Edited numbering provenance remains after save: \(identity).")
            }
            for group in MetadataNumberGroup.allCases where !selectedGroups.contains(group) {
                let identities = Set((group == .track ? beforeInventory.track : beforeInventory.disc)
                    .privateTexts.map(\.identity))
                if before.structured.mp4Atoms.filter({ identities.contains($0.key) })
                    != afterStructured.mp4Atoms.filter({ identities.contains($0.key) }) {
                    warnings.append("Unedited numbering provenance changed during save.")
                }
            }
            try throwOnVerificationFailures(warnings)
            return MetadataWriteResult(warnings: warnings)
        }
    }

    @discardableResult
    public nonisolated static func writeRawMetadataPropertyMapWithVerification(
        _ properties: [String: String],
        to url: URL,
        mode: RawPropertyMapWriteMode = .replace,
        verifyAfterWrite: Bool = true,
        expectedVersion: MetadataFileVersion? = nil
    ) throws -> MetadataWriteResult {
        try validateRawPropertyMapKeyNames(Array(properties.keys))
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty, TagLibMetadataExtractor.isWritableFormat(ext) else {
            throw TagLibManagerError.unsupportedFormat
        }
        let format = capability(forExtension: ext)?.identifier
        if format == "mp4" {
            try TagLibMetadataExtractor.validateMP4PropertyValues(properties.mapValues { [$0] })
        }

        var trackerProjection: String?
        return try MetadataFileTransaction.withAtomicMetadataWriteMutation(
            at: url, expectedVersion: expectedVersion,
            validateBeforeStaging: {
                if format == "asf" {
                    try validateASFTextWrite(properties.mapValues { [$0] }, at: url)
                }
                trackerProjection = try trackerRawCommentProjection(properties.mapValues { [$0] }, mode: mode, at: url)
                if mode == .replace, properties.isEmpty {
                    try validatePrimaryTextRemoval(format: format, replacingProperties: true, at: url)
                }
            }
        ) { mutationURL in
            switch mode {
            case .replace:
                let verifyMPEGPromotion = try verifyAfterWrite
                    && verifiesMPEGPropertyPromotion(keys: properties.keys, format: format, at: mutationURL)
                do {
                    try TagLibMetadataExtractor.writeRawPropertyMapInPlace(properties, to: mutationURL)
                } catch let error as NSError where error.domain == "TagLibMetadataExtractor" && error.code == 9285 {
                    throw TagLibManagerError.unsupportedWritePolicy(error.localizedDescription)
                }
                let warnings = verifyAfterWrite
                    ? rawPropertyMapReplacementWarnings(
                        expectedProperties: properties.mapValues { [$0] },
                        for: mutationURL,
                        verifyPromotedMPEGProperties: verifyMPEGPromotion,
                        trackerCommentProjection: trackerProjection
                    )
                    : []
                try throwOnVerificationFailures(warnings)
                return MetadataWriteResult(warnings: warnings)
            case .merge:
                var replacements: [String: [String]] = [:]
                var removals: Set<String> = []
                for (rawKey, rawValue) in properties {
                    let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !key.isEmpty else { continue }
                    let normalized = key.uppercased()
                    guard replacements[normalized] == nil, !removals.contains(normalized) else {
                        throw RawMetadataPatchError.conflictingKey(rawKey)
                    }
                    guard !hiddenInternalRawFieldKeys.contains(normalized) else {
                        throw RawMetadataPatchError.invalidKey(rawKey)
                    }
                    guard !key.contains("\0"), !rawValue.contains("\0") else {
                        throw RawMetadataPatchError.embeddedNull(rawKey)
                    }
                    let value = rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
                    if value.isEmpty {
                        removals.insert(normalized)
                    } else {
                        replacements[normalized] = [value]
                    }
                }
                try applyRawMetadataDeltaInPlace(
                    replacements,
                    removingKeys: removals,
                    verify: verifyAfterWrite,
                    to: mutationURL
                )
                return MetadataWriteResult(warnings: [])
            }
        }
    }

    @discardableResult
    /// Writes a complete multi-value PropertyMap replacement by default.
    /// Pass `.merge` to preserve unspecified keys.
    public nonisolated static func writeRawMetadataPropertyMapValuesWithVerification(
        _ properties: [String: [String]],
        to url: URL,
        mode: RawPropertyMapWriteMode = .replace,
        verifyAfterWrite: Bool = true,
        expectedVersion: MetadataFileVersion? = nil
    ) throws -> MetadataWriteResult {
        try validateRawPropertyMapKeyNames(Array(properties.keys))
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty, TagLibMetadataExtractor.isWritableFormat(ext) else {
            throw TagLibManagerError.unsupportedFormat
        }
        let format = capability(forExtension: ext)?.identifier
        if format == "mp4" {
            try TagLibMetadataExtractor.validateMP4PropertyValues(properties)
        }

        var trackerProjection: String?
        return try MetadataFileTransaction.withAtomicMetadataWriteMutation(
            at: url, expectedVersion: expectedVersion,
            validateBeforeStaging: {
                if format == "asf" {
                    try validateASFTextWrite(properties, at: url)
                }
                trackerProjection = try trackerRawCommentProjection(properties, mode: mode, at: url)
                if mode == .replace, properties.isEmpty {
                    try validatePrimaryTextRemoval(format: format, replacingProperties: true, at: url)
                }
            }
        ) { mutationURL in
            switch mode {
            case .replace:
                let verifyMPEGPromotion = try verifyAfterWrite
                    && verifiesMPEGPropertyPromotion(keys: properties.keys, format: format, at: mutationURL)
                do {
                    try TagLibMetadataExtractor.writeRawPropertyMapValuesInPlace(properties, to: mutationURL)
                } catch let error as NSError where error.domain == "TagLibMetadataExtractor" && error.code == 9285 {
                    throw TagLibManagerError.unsupportedWritePolicy(error.localizedDescription)
                }
                let warnings = verifyAfterWrite
                    ? rawPropertyMapReplacementWarnings(
                        expectedProperties: properties,
                        for: mutationURL,
                        verifyPromotedMPEGProperties: verifyMPEGPromotion,
                        trackerCommentProjection: trackerProjection
                    )
                    : []
                try throwOnVerificationFailures(warnings)
                return MetadataWriteResult(warnings: warnings)
            case .merge:
                var replacements: [String: [String]] = [:]
                var removals: Set<String> = []
                for (rawKey, rawValues) in properties {
                    let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !key.isEmpty else { continue }
                    let normalized = key.uppercased()
                    guard replacements[normalized] == nil, !removals.contains(normalized) else {
                        throw RawMetadataPatchError.conflictingKey(rawKey)
                    }
                    guard !hiddenInternalRawFieldKeys.contains(normalized) else {
                        throw RawMetadataPatchError.invalidKey(rawKey)
                    }
                    guard !key.contains("\0"),
                          rawValues.allSatisfy({ !$0.contains("\0") }) else {
                        throw RawMetadataPatchError.embeddedNull(rawKey)
                    }
                    let values = rawValues
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    if values.isEmpty {
                        removals.insert(normalized)
                    } else {
                        replacements[normalized] = values
                    }
                }
                try applyRawMetadataDeltaInPlace(
                    replacements,
                    removingKeys: removals,
                    verify: verifyAfterWrite,
                    to: mutationURL
                )
                return MetadataWriteResult(warnings: [])
            }
        }
    }

    nonisolated private static func trackerRawCommentProjection(
        _ properties: [String: [String]], mode: RawPropertyMapWriteMode, at url: URL
    ) throws -> String? {
        guard TrackerCommentSlots.applies(to: url) else { return nil }
        let values = properties.first { normalizedTrimmed($0.key).uppercased() == "COMMENT" }?.value
        guard let requested = values ?? (mode == .replace ? [] : nil) else { return nil }
        return try TrackerCommentSlots.projectedComment(requested.map(normalizedTrimmed), at: url)
    }

    nonisolated static func isAcceptedXMStructuralResidual(_ entry: RawPropertyEntry, for url: URL) -> Bool {
        guard url.pathExtension.lowercased() == "xm" else { return false }
        let key = entry.key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard ["TITLE", "COMMENT", "TRACKERNAME"].contains(key) else { return false }
        return entry.values.allSatisfy {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    nonisolated private static func isAcceptedTrackerStructuralResidual(_ entry: RawPropertyEntry, for url: URL) -> Bool {
        if isAcceptedXMStructuralResidual(entry, for: url) { return true }
        switch url.pathExtension.lowercased() {
        case "s3m", "it":
            switch entry.key.uppercased() {
            case "TITLE": return entry.values == [""]
            case "COMMENT": return entry.values.allSatisfy { $0.allSatisfy { $0 == "\n" } }
            case "TRACKERNAME":
                return entry.values == [url.pathExtension.lowercased() == "it" ? "Impulse Tracker" : "ScreamTracker III"]
            default: return false
            }
        default: return false
        }
    }

    nonisolated private static func trackerStructuralResidualsAtErase(for url: URL) -> [String] {
        guard TrackerCommentSlots.applies(to: url),
              let rawDump = bestEffortRawMetadata(from: url) else { return [] }
        return rawDump.properties
            .filter { isAcceptedTrackerStructuralResidual($0, for: url) }
            .map(\.key)
            .sorted()
    }

    nonisolated private static func residualWarningsAfterErase(for url: URL) -> [String] {
        var warnings: [String] = []
        let isTracker = TrackerCommentSlots.applies(to: url)

        if let metadata = bestEffortMetadata(from: url) {
            var residualFields: [String] = []
            if !metadata.title.isEmpty && !(isTracker && metadata.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) { residualFields.append("TITLE") }
            if !metadata.artist.isEmpty { residualFields.append("ARTIST") }
            if !metadata.album.isEmpty { residualFields.append("ALBUM") }
            if !metadata.comment.isEmpty && !(isTracker && metadata.comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) { residualFields.append("COMMENT") }
            if !metadata.genre.isEmpty { residualFields.append("GENRE") }
            if !metadata.isrc.isEmpty { residualFields.append("ISRC") }
            if !metadata.barcode.isEmpty { residualFields.append("BARCODE") }
            if !metadata.asin.isEmpty { residualFields.append("ASIN") }
            if !metadata.releaseType.isEmpty { residualFields.append("RELEASETYPE") }
            if !metadata.releaseStatus.isEmpty { residualFields.append("RELEASESTATUS") }
            if !metadata.musicBrainzTrackID.isEmpty { residualFields.append("MUSICBRAINZ_TRACKID") }
            if !metadata.musicBrainzAlbumID.isEmpty { residualFields.append("MUSICBRAINZ_ALBUMID") }
            if !metadata.acoustID.isEmpty { residualFields.append("ACOUSTID_ID") }
            if metadata.track > 0 || metadata.trackTotal > 0 { residualFields.append("TRACK") }
            if metadata.disc > 0 || metadata.discTotal > 0 { residualFields.append("DISC") }
            if !metadata.work.isEmpty || !metadata.movement.isEmpty { residualFields.append("WORK/MOVEMENT") }
            if metadata.artworkData != nil { residualFields.append("ARTWORK") }
            if !metadata.customFields.isEmpty { residualFields.append("CUSTOM") }

            if !residualFields.isEmpty {
                warnings.append(
                    "Some metadata fields still remain after erase: \(residualFields.joined(separator: ", "))."
                )
            }
        } else {
            warnings.append("Could not verify erase result by re-reading metadata.")
        }

        if let rawDump = bestEffortRawMetadata(from: url) {
            let remainingKeys = rawDump.properties
                .filter { !isAcceptedTrackerStructuralResidual($0, for: url) }
                .map(\.key)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !isHiddenInternalRawFieldKey($0) && !$0.isEmpty }
                .sorted()

            if !remainingKeys.isEmpty {
                let preview = remainingKeys.prefix(8).joined(separator: ", ")
                warnings.append(
                    "Raw metadata still contains \(remainingKeys.count) key(s) after erase (\(preview)\(remainingKeys.count > 8 ? ", ..." : ""))."
                )
            }
        }

        return warnings
    }

    @discardableResult
    public nonisolated static func eraseAllMetadataWithVerification(
        from url: URL,
        expectedVersion: MetadataFileVersion? = nil
    ) throws -> MetadataWriteResult {
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty, TagLibMetadataExtractor.isWritableFormat(ext) else {
            throw TagLibManagerError.unsupportedFormat
        }

        var trackerProjection: String?
        return try MetadataFileTransaction.withAtomicMetadataWriteMutation(
            at: url, expectedVersion: expectedVersion, allowLegacyDateRemoval: true,
            validateBeforeStaging: {
                if TrackerCommentSlots.applies(to: url) {
                    trackerProjection = try TrackerCommentSlots.projectedComment([], at: url)
                }
            }
        ) { mutationURL in
            try eraseAllMetadataInPlaceWithVerification(from: mutationURL, trackerCommentProjection: trackerProjection)
        }
    }

    nonisolated private static func eraseAllMetadataInPlaceWithVerification(
        from url: URL,
        trackerCommentProjection: String?
    ) throws -> MetadataWriteResult {
        let meta = TagLibAudioMetadata()
        meta.title = ""
        meta.artist = ""
        meta.album = ""
        meta.composer = ""
        meta.genre = ""
        meta.comment = ""
        meta.albumArtist = ""
        meta.year = ""
        meta.releaseDate = ""
        meta.originalReleaseDate = ""
        meta.label = ""
        meta.isrc = ""
        meta.barcode = ""
        meta.musicBrainzArtistId = ""
        meta.musicBrainzAlbumId = ""
        meta.musicBrainzAlbumArtistId = ""
        meta.musicBrainzTrackId = ""
        meta.musicBrainzReleaseGroupId = ""
        meta.musicBrainzReleaseTrackId = ""
        meta.musicBrainzWorkId = ""
        meta.acoustId = ""
        meta.acoustIdFingerprint = ""
        meta.musicIpPuid = ""
        meta.lyricist = ""
        meta.remixer = ""
        meta.producer = ""
        meta.engineer = ""
        meta.language = ""
        meta.mediaType = ""
        meta.releaseType = ""
        meta.releaseStatus = ""
        meta.catalogNumber = ""
        meta.releaseCountry = ""
        meta.asin = ""
        meta.originalAlbum = ""
        meta.originalArtist = ""
        meta.discSubtitle = ""
        meta.work = ""
        meta.movementNumber = 0
        meta.movementCount = 0
        meta.copyright = ""
        meta.trackNumber = 0
        meta.totalTracks = 0
        meta.discNumber = 0
        meta.totalDiscs = 0
        meta.trackNumberText = nil
        meta.discNumberText = nil
        meta.explicitAdvisory = .unspecified
        meta.removeArtwork = true
        meta.customFields = nil

        var warnings: [String] = []
        let format = capability(forExtension: url.pathExtension)?.identifier
        if ["mp4", "mpeg-id3", "mpeg-aac", "wav", "aiff", "trueaudio", "dsf", "dsdiff", "flac"].contains(format ?? "") {
            // Strip directly when an intermediate edit would normalize or
            // reject metadata the native wipe can remove in one step.
            try TagLibMetadataExtractor.wipeMetadataInPlace(from: url)
        } else if trackerCommentProjection != nil {
            try TagLibMetadataExtractor.writeRawPropertyMapValuesInPlace(
                ["TITLE": [""], "COMMENT": [""], "TRACKERNAME": [""]], to: url
            )
        } else {
            try TagLibMetadataExtractor.writeMetadataInPlace(meta, to: url)
            try TagLibMetadataExtractor.writeRawPropertyMapInPlace([:], to: url)

            if shouldWipeNativeMetadataContainer(for: url) {
                try TagLibMetadataExtractor.wipeMetadataInPlace(from: url)
            }
        }

        warnings.append(
            contentsOf: metadataWriteWarnings(
                for: url,
                verification: MetadataWriteVerificationContext(
                    expectedTrackNumber: nil,
                    expectedTrackTotal: nil,
                    expectedTrackNumberText: nil,
                    expectedDiscNumber: nil,
                    expectedDiscTotal: nil,
                    expectedDiscNumberText: nil,
                    artworkExpectation: .absent,
                    customFieldKeys: [],
                    expectedExplicitAdvisory: .unspecified
                )
            )
        )

        let structured = try readStructuredMetadataResult(from: url)
        if format == "asf", !structured.asfAttributes.isEmpty {
            warnings.append("Native ASF attributes remain after erase.")
        }
        if !structured.id3v2Frames.isEmpty || !structured.artwork.isEmpty ||
            !structured.comments.isEmpty || !structured.lyrics.isEmpty {
            warnings.append("Native frames, artwork, comments, or lyrics remain after erase.")
        }
        if let trackerCommentProjection,
           structured.properties.first(where: { $0.key == "COMMENT" })?.values != [trackerCommentProjection] {
            warnings.append("Tracker comment remains after erase.")
        }
        warnings.append(contentsOf: residualWarningsAfterErase(for: url))
        try throwOnVerificationFailures(warnings)
        if trackerCommentProjection != nil {
            let residuals = trackerStructuralResidualsAtErase(for: url)
            if !residuals.isEmpty {
                let formatName = url.pathExtension.uppercased()
                let slots = formatName == "XM" ? "fixed-size metadata slots" : "metadata slots and derived fields"
                warnings.append(
                    "\(formatName) \(slots) remain as structural placeholders after erase: \(residuals.joined(separator: ", "))."
                )
            }
        }
        return MetadataWriteResult(warnings: warnings)
    }

    nonisolated private static func shouldWipeNativeMetadataContainer(for url: URL) -> Bool {
        switch url.pathExtension.lowercased() {
        case "ape", "wv", "mpc", "wma", "asf":
            return true
        default:
            return false
        }
    }

    /// Diff the normalized model against a versioned snapshot, then use the
    /// same native planner and verification as typed field edits.
    @discardableResult
    public nonisolated static func replaceBasicMetadata(
        _ meta: BasicMetadata,
        to url: URL,
        expectedVersion: MetadataFileVersion? = nil
    ) throws -> MetadataWriteResult {
        guard isWritableExtension(url.pathExtension) else { throw TagLibManagerError.unsupportedFormat }
        guard url.isFileURL, MetadataFileIdentity.read(at: url) != nil else {
            throw TagLibManagerError.operationFailedWithUnderlying(NSError(domain: "TagLibMetadataManager", code: 1003,
                userInfo: [NSLocalizedDescriptionKey: "Metadata mutations require an existing regular file and do not follow symbolic links."]))
        }
        let before = try readSnapshot(from: url)
        if let expectedVersion, expectedVersion != before.fileVersion { throw TagLibManagerError.fileChanged }
        var validation = meta
        if meta.year == before.basic.year { validation.year = "" }
        try validateBasicMetadataForWrite(validation)
        var fields: [MetadataFieldKey: MetadataPatchValue] = [:]
        let scalarNumbers: Set<MetadataFieldKey> = [.track, .trackTotal, .disc, .discTotal, .movementNumber, .movementCount, .bpm, .tvEpisode, .tvSeason, .rate]
        for field in BasicMetadata.editableFieldKeys.subtracting([.artwork, .explicitContent]) {
            guard let value = basicProjectionValue(for: field, metadata: meta),
                  value != basicProjectionValue(for: field, metadata: before.basic),
                  let schema = MetadataFieldRegistry.schema(for: field) else { continue }
            if before.structured.id3v2MajorVersion == 3, basicDateFields.contains(field) {
                throw MetadataPatchValidationError.unsupportedFieldForFormat(field: field, format: "ID3v2.3 independent dates (read-only)")
            }
            if value.isEmpty || value == "0" && scalarNumbers.contains(field) { fields[field] = .remove }
            else if schema.acceptedPatchValueKinds.contains(.boolean) { fields[field] = .boolean(value == "1") }
            else if schema.acceptedPatchValueKinds.contains(.integer), let integer = Int(value) { fields[field] = .integer(integer) }
            else { fields[field] = .text(value) }
        }
        var custom: [String: MetadataPatchValue] = [:]
        for (key, value) in meta.customFields where value != before.basic.customFields[key] {
            custom[key] = value.isEmpty ? .remove : .text(value)
        }
        for (key, values) in meta.customFieldValues where values != before.basic.customFieldValues[key] && custom[key] == nil {
            custom[key] = values.isEmpty ? .remove : .values(values)
        }
        let mime = normalizedArtworkMIMEType(meta.artworkMIMEType, data: meta.artworkData)
        var artwork: MetadataArtworkPatch = meta.artworkData == before.basic.artworkData && mime == before.basic.artworkMIMEType ? .unchanged
            : meta.artworkData.map { .replace([.init(mimeType: mime ?? "image/jpeg", data: $0)]) } ?? .removeAll
        if let data = meta.artworkData, data == before.basic.artworkData, mime != before.basic.artworkMIMEType,
           let index = before.structured.artwork.firstIndex(where: { $0.data == data }) {
            var retained = before.structured.artwork
            retained[index].mimeType = mime ?? retained[index].mimeType
            artwork = .replace(retained)
        }
        if meta.explicitAdvisoryRawValue != before.basic.explicitAdvisoryRawValue, meta.explicitAdvisoryRawValue != nil {
            throw TagLibManagerError.unsupportedWritePolicy("Unknown advisory provenance is read-only; use a raw native edit.")
        }
        let advisory = meta.explicitAdvisory != before.basic.explicitAdvisory || meta.explicitAdvisoryRawValue != before.basic.explicitAdvisoryRawValue
            ? meta.explicitAdvisory : nil
        let isMP4 = capability(forExtension: url.pathExtension)?.identifier == "mp4"
        var trackText: String?
        var discText: String?
        if meta.trackNumberText != before.basic.trackNumberText,
           !meta.trackNumberText.isEmpty {
            let pair = parseNumberPair(meta.trackNumberText)
            guard pair.number == meta.track, pair.total == meta.trackTotal else {
                throw MetadataPatchValidationError.numberTextMismatch(
                    field: "trackNumberText", text: meta.trackNumberText
                )
            }
            if !isMP4 {
                trackText = meta.trackNumberText
                fields.removeValue(forKey: .track)
                fields.removeValue(forKey: .trackTotal)
            }
        }
        if meta.discNumberText != before.basic.discNumberText,
           !meta.discNumberText.isEmpty {
            let pair = parseNumberPair(meta.discNumberText)
            guard pair.number == meta.disc, pair.total == meta.discTotal else {
                throw MetadataPatchValidationError.numberTextMismatch(
                    field: "discNumberText", text: meta.discNumberText
                )
            }
            if !isMP4 {
                discText = meta.discNumberText
                fields.removeValue(forKey: .disc)
                fields.removeValue(forKey: .discTotal)
            }
        }
        let patch = MetadataPatch(fields: fields, customFields: custom, explicitAdvisory: advisory, artwork: artwork,
            numberText: trackText == nil && discText == nil ? nil : .init(trackNumberText: trackText, discNumberText: discText))
        return try applyMetadataPatch(patch, to: url, expectedVersion: expectedVersion ?? before.fileVersion)
    }

    @discardableResult
    public nonisolated static func updateBasicMetadata(
        at url: URL,
        _ update: (inout BasicMetadata) throws -> Void
    ) throws -> MetadataWriteResult {
        let snapshot = try readBasicSnapshot(from: url)
        var metadata = snapshot.metadata
        try update(&metadata)
        return try replaceBasicMetadata(
            metadata,
            to: url,
            expectedVersion: snapshot.fileVersion
        )
    }


}
