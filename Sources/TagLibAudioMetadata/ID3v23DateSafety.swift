import CTagLibBridgeInternalAPI
import Foundation

/// Rules for preserving ID3v2.3 date frames across structured/raw writes.
///
/// TagLib 2.3.1 normalizes a v2.3 tag on save: standalone TDAT can disappear,
/// TDRL/TDOR/TDRC can be dropped or rewritten, and conflicting TORY/TDOR
/// owners can be collapsed. These paths are intentionally conservative: they
/// replay a standalone TDAT when doing so is known to preserve it, and reject
/// layouts whose date owners cannot be preserved byte-for-byte.
enum ID3v23DateSafety {
    static let owners: Set<String> = ["TYER", "TDAT", "TORY", "TDRL", "TDOR", "TDRC"]
    static let dateDescriptions: Set<String> = ["DATE", "YEAR", "RELEASEDATE", "ORIGINALDATE", "ORIGINALYEAR", "ORIGINAL YEAR"]
    static let datePropertyKeys: Set<String> = [
        "YEAR", "DATE", "RELEASEDATE", "ORIGINALDATE", "ORIGINAL YEAR", "ORIGINALYEAR",
        "TYER", "TDAT", "TORY", "TDRL", "TDOR", "TDRC",
    ]

    static func isDateFrame(_ frame: StructuredID3v2Frame) -> Bool {
        if owners.contains(frame.frameID.uppercased()) { return true }
        if frame.frameID.uppercased() == "TXXX",
           let description = frame.description?.uppercased(),
           dateDescriptions.contains(description) { return true }
        let versionedIDs = [frame.v23ID, frame.v24ID].compactMap { $0?.uppercased() }
        if versionedIDs.contains(where: owners.contains) { return true }
        let versionedDescriptions = [frame.v23Description, frame.v24Description]
            .compactMap { $0?.uppercased() }
        return versionedDescriptions.contains(where: dateDescriptions.contains)
    }

    static func dateFrames(in structured: StructuredMetadata) -> [StructuredID3v2Frame] {
        structured.id3v2Frames.filter(isDateFrame)
    }

    static func dateFrames(in frames: [StructuredID3v2Frame]) -> [StructuredID3v2Frame] {
        frames.filter(isDateFrame)
    }

    static func isDateEdit(_ metadata: StructuredMetadata, includeProperties: Bool) -> Bool {
        if dateFrames(in: metadata).isEmpty == false { return true }
        guard includeProperties else { return false }
        return metadata.properties.contains {
            datePropertyKeys.contains($0.key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased())
        }
    }

    static func hasUnpreservableFrameFlags(_ frame: StructuredID3v2Frame) -> Bool {
        func flagIsSet(_ key: String) -> Bool {
            guard let raw = frame.fields[key] else { return false }
            return (Int(raw) ?? 1) != 0
        }
        return flagIsSet("statusFlags") || flagIsSet("formatFlags") ||
            frame.fields["groupIdentifier"] != nil
    }

    /// Returns a reason when TagLib's v2.3 save cannot be trusted to retain the
    /// tag's existing date owners exactly.
    static func unpreservableReason(in frames: [StructuredID3v2Frame]) -> String? {
        let dates = dateFrames(in: frames)
        guard dates.isEmpty == false else { return nil }
        if dates.contains(where: hasUnpreservableFrameFlags) {
            return "ID3v2.3 date frames with status, format, or grouping flags cannot be preserved on save."
        }
        let ids = dates.map { $0.frameID.uppercased() }
        if ids.contains(where: { ["TDRL", "TDOR", "TDRC"].contains($0) }) {
            return "ID3v2.3 contains a date owner (TDRL/TDOR/TDRC) that TagLib cannot preserve on save."
        }
        let identities = dates.map { $0.frameID.uppercased() == "TXXX"
            ? "TXXX:" + ($0.description?.uppercased() ?? "") : $0.frameID.uppercased() }
        for identity in Set(identities) where identities.filter({ $0 == identity }).count > 1 {
            return "ID3v2.3 contains duplicate \(identity) date owners."
        }
        if ids.contains("TORY") && ids.contains("TDOR") {
            return "ID3v2.3 contains conflicting TORY and TDOR owners."
        }
        return nil
    }

    /// Frames that must be replayed so an unrelated v2.3 write does not lose a
    /// standalone DATE. Canonical TYER+TDAT layouts already survive TagLib.
    static func preservationFrames(
        in frames: [StructuredID3v2Frame]
    ) -> [StructuredID3v2Frame] {
        let dates = dateFrames(in: frames)
        let hasTYER = dates.contains { $0.frameID.uppercased() == "TYER" }
        guard !hasTYER else { return [] }
        guard let tdat = dates.first(where: { $0.frameID.uppercased() == "TDAT" }) else {
            return []
        }
        let values = tdat.values.isEmpty && !tdat.value.isEmpty ? [tdat.value] : tdat.values
        guard !values.isEmpty else { return [] }
        return [StructuredID3v2Frame(frameID: "TDAT", type: "text", values: values)]
    }

    struct DateOwner: Hashable {
        let id: String
        let description: String?
        let values: [String]
        let statusFlags: String?
        let formatFlags: String?
        let groupIdentifier: String?
    }

    static func signature(of frames: [StructuredID3v2Frame]) -> [DateOwner: Int] {
        dateFrames(in: frames).reduce(into: [:]) { result, frame in
            let values = frame.values.isEmpty && !frame.value.isEmpty ? [frame.value] : frame.values
            result[DateOwner(id: frame.frameID, description: frame.description, values: values,
                statusFlags: frame.fields["statusFlags"], formatFlags: frame.fields["formatFlags"],
                groupIdentifier: frame.fields["groupIdentifier"]), default: 0] += 1
        }
    }

    /// Inspect the primary tag without projecting structured artwork. FLAC
    /// uses Xiph for writes and can skip the parser when no legacy prefix exists.
    static func baseline(at url: URL) throws -> [StructuredID3v2Frame]? {
        try baseline(at: url, readStructured: {
            try TagLibMetadataManager.readStructuredMetadataResult(from: $0)
        })
    }

    static func baseline(
        at url: URL,
        readStructured: (URL) throws -> StructuredMetadata
    ) throws -> [StructuredID3v2Frame]? {
        guard TagLibMetadataManager.capability(forExtension: url.pathExtension)?.metadataFieldFormats.contains(.id3v2) == true else { return nil }
        let ext = url.pathExtension.lowercased()
        if ext == "flac" {
            let file = try FileHandle(forReadingFrom: url)
            defer { try? file.close() }
            guard try file.read(upToCount: 4) == Data([0x49, 0x44, 0x33, 3]) else { return nil }
        } else {
            let version = try TagLibMetadataExtractor.primaryID3v2Version(at: url).intValue
            if version == 2 {
                throw TagLibManagerError.unsupportedWritePolicy(
                    "Ordinary writes cannot preserve existing ID3v2.2 frames. Use explicit erase to remove the tag."
                )
            }
            guard version == 3 else { return nil }
        }
        if ext == "tta" {
            throw TagLibManagerError.unsupportedWritePolicy(
                "TrueAudio does not support saving existing ID3v2.3 tags without upgrading them."
            )
        }
        let structured = try readStructured(url)
        guard structured.id3v2MajorVersion == 3 else { return nil }
        if let reason = unpreservableReason(in: structured.id3v2Frames) {
            throw TagLibManagerError.unsupportedWritePolicy(reason)
        }
        return structured.id3v2Frames
    }

    static func unexpectedChanges(
        before: [StructuredID3v2Frame],
        after: [StructuredID3v2Frame]
    ) -> [String] {
        let old = signature(of: before)
        let new = signature(of: after)
        guard old != new else { return [] }
        return ["ID3v2.3 date frames changed during a write that did not request a date edit."]
    }
}
