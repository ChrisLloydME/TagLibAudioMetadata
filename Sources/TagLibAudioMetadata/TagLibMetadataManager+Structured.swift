//
//  TagLibMetadataManager+Structured.swift
//  TagLibAudioMetadata
//

import Foundation
import CTagLibBridge
import CTagLibBridgeInternalAPI

private extension String {
    var nilIfEmpty: String? {
        let trimmed = trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}

/// Bridge payload keys that are represented by a typed `StructuredID3v2Frame`
/// property. They must never be read into `fields` or override a typed edit.
/// Auxiliary keys such as ID3v2.3 `statusFlags`, `formatFlags` and
/// `groupIdentifier` are intentionally not listed here.
private let structuredID3v2TypedFieldKeys: Set<String> = [
    "id", "frameID", "type", "value", "values", "description", "language",
    "url", "owner", "data", "elementID", "startTimeMilliseconds",
    "endTimeMilliseconds", "startOffset", "endOffset", "isTopLevel",
    "isOrdered", "children", "embeddedFrameCount", "v23Id", "v24Id",
    "v23Description", "v24Description",
]

extension TagLibMetadataManager {
    nonisolated static func stringValue(_ dict: [String: Any], _ key: String) -> String {
        if let value = dict[key] as? String { return value }
        if let value = dict[key] as? NSNumber { return value.stringValue }
        return ""
    }

    nonisolated static func intValue(_ dict: [String: Any], _ key: String) -> Int? {
        if let value = dict[key] as? Int { return value }
        if let value = dict[key] as? NSNumber { return value.intValue }
        if let value = dict[key] as? String { return Int(value) }
        return nil
    }

    nonisolated static func boolValue(_ dict: [String: Any], _ key: String) -> Bool? {
        if let value = dict[key] as? Bool { return value }
        if let value = dict[key] as? NSNumber { return value.boolValue }
        if let value = dict[key] as? String { return structuredBoolean(value) }
        return nil
    }

    nonisolated static func stringArrayValue(_ dict: [String: Any], _ key: String) -> [String] {
        (dict[key] as? [String]) ?? []
    }

    nonisolated static func dictionaryArray(_ dict: [String: NSObject], _ key: String) -> [[String: Any]] {
        (dict[key] as? [[String: Any]]) ?? []
    }

    nonisolated static func bridgePayload(
        from metadata: StructuredMetadata,
        includeProperties: Bool,
        replacingCollections: Set<StructuredMetadataReplaceableCollection>,
        riffPolicy: RIFFMetadataWritePolicy
    ) -> [String: NSObject] {
        var payload: [String: NSObject] = [:]

        if includeProperties {
            payload["properties"] = metadata.properties.map { entry in
                ["key": entry.key, "values": entry.values] as NSDictionary
            } as NSArray
        }

        if !metadata.id3v2Frames.isEmpty {
            payload["id3v2Frames"] = metadata.id3v2Frames.map { frame in
                var dict: [String: Any] = [:]
                // Auxiliary fields are merged first. Typed properties below
                // always win, and reserved keys are never accepted from the
                // caller-controlled dictionary.
                for (key, value) in frame.fields
                    where !structuredID3v2TypedFieldKeys.contains(key) {
                    dict[key] = value
                }
                dict["id"] = frame.frameID
                dict["type"] = frame.type
                dict["value"] = frame.value
                dict["values"] = frame.values
                dict["v23Id"] = frame.v23ID
                dict["v24Id"] = frame.v24ID
                dict["v23Description"] = frame.v23Description
                dict["v24Description"] = frame.v24Description
                dict["description"] = frame.description
                dict["language"] = frame.language
                dict["url"] = frame.url
                dict["owner"] = frame.owner
                dict["data"] = frame.data
                dict["elementID"] = frame.elementID
                dict["startTimeMilliseconds"] = frame.startTimeMilliseconds
                dict["endTimeMilliseconds"] = frame.endTimeMilliseconds
                dict["startOffset"] = frame.startOffset
                dict["endOffset"] = frame.endOffset
                dict["isTopLevel"] = frame.isTopLevel
                dict["isOrdered"] = frame.isOrdered
                dict["children"] = frame.children
                dict["embeddedFrameCount"] = frame.embeddedFrameCount
                return dict as NSDictionary
            } as NSArray
        }

        if !metadata.mp4Atoms.isEmpty {
            payload["mp4Atoms"] = metadata.mp4Atoms.map { atom in
                var dict: [String: Any] = [
                    "key": atom.key,
                    "type": atom.type,
                    "value": atom.value,
                    "values": atom.values
                ]
                dict["first"] = atom.first
                dict["second"] = atom.second
                dict["freeformDescription"] = atom.freeformDescription
                dict["remove"] = atom.remove
                return dict as NSDictionary
            } as NSArray
        }

        if !metadata.asfAttributes.isEmpty {
            payload["asfAttributes"] = metadata.asfAttributes.map { attribute in
                var dict: [String: Any] = [
                    "key": attribute.key,
                    "type": attribute.type,
                    "value": attribute.value,
                    "language": attribute.language,
                    "stream": attribute.stream
                ]
                dict["data"] = attribute.data
                dict["pictureType"] = attribute.pictureType
                dict["mimeType"] = attribute.mimeType
                dict["description"] = attribute.description
                return dict as NSDictionary
            } as NSArray
        }

        if !metadata.artwork.isEmpty || replacingCollections.contains(.artwork) {
            payload["artwork"] = metadata.artwork.map { artwork in
                var dict: [String: Any] = [
                    "container": artwork.container,
                    "mimeType": artwork.mimeType,
                    "data": artwork.data
                ]
                dict["pictureType"] = artwork.pictureType
                dict["pictureTypeCode"] = artwork.pictureTypeCode
                dict["description"] = artwork.description
                return dict as NSDictionary
            } as NSArray
        }

        if !metadata.lyrics.isEmpty || replacingCollections.contains(.lyrics) {
            payload["lyrics"] = metadata.lyrics.map {
                ["language": $0.language, "description": $0.description, "text": $0.text] as NSDictionary
            } as NSArray
        }

        if !metadata.comments.isEmpty || replacingCollections.contains(.comments) {
            payload["comments"] = metadata.comments.map {
                ["language": $0.language, "description": $0.description, "text": $0.text] as NSDictionary
            } as NSArray
        }

        payload["riffPolicy"] = riffPolicy.rawValue as NSString
        return payload
    }

    nonisolated static func structuredBoolean(_ value: String) -> Bool? {
        let normalized = normalizedTrimmed(value).lowercased()
        return switch normalized {
        case "1", "true", "yes", "on": true
        case "0", "false", "no", "off": false
        default: Int(normalized).map { $0 != 0 }
        }
    }

    nonisolated static func unorderedCollectionMatches<Expected, Actual>(
        _ expected: [Expected],
        _ actual: [Actual],
        requireEqualCount: Bool = true,
        matching: (Expected, Actual) -> Bool
    ) -> Bool {
        if requireEqualCount, expected.count != actual.count { return false }
        if expected.count > actual.count { return false }

        var remaining = actual
        for expectedValue in expected {
            guard let index = remaining.firstIndex(where: { matching(expectedValue, $0) }) else {
                return false
            }
            remaining.remove(at: index)
        }
        return true
    }

    nonisolated static func structuredID3v2FrameMatches(
        _ expected: StructuredID3v2Frame,
        _ actual: StructuredID3v2Frame
    ) -> Bool {
        func identity(_ id: String) -> String { id == "TYER" ? "TDRC" : id == "TORY" ? "TDOR" : id }
        guard identity(expected.frameID) == identity(actual.frameID), expected.type == actual.type else { return false }

        let expectedValues = expected.values.isEmpty && !expected.value.isEmpty
            ? [expected.value]
            : expected.values
        let actualValues = actual.values.isEmpty && !actual.value.isEmpty
            ? [actual.value]
            : actual.values

        switch expected.type {
        case "ufid":
            return expected.owner == actual.owner && expected.data == actual.data
        case "url":
            return expected.url == actual.url &&
                (expected.frameID != "WXXX" || expected.description == actual.description)
        case "userText":
            return expected.description == actual.description &&
                expectedValues == actualValues
        case "text":
            return expectedValues == actualValues
        case "chapter":
            return expected.elementID == actual.elementID &&
                expected.startTimeMilliseconds == actual.startTimeMilliseconds &&
                expected.endTimeMilliseconds == actual.endTimeMilliseconds &&
                expected.startOffset == actual.startOffset &&
                expected.endOffset == actual.endOffset
        case "tableOfContents":
            return expected.elementID == actual.elementID &&
                expected.isTopLevel == actual.isTopLevel &&
                expected.isOrdered == actual.isOrdered &&
                expected.children == actual.children
        case "podcast":
            return true
        default:
            return false
        }
    }

    nonisolated static func validateAPEArtwork(_ artwork: [StructuredArtwork], family: String?) throws {
        guard ["ape", "wavpack", "musepack"].contains(family ?? "") else { return }
        guard artwork.count <= 1, artwork.allSatisfy({ image in
            let type = image.pictureType?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (image.pictureTypeCode ?? 3) == 3
                && (type == nil || type?.caseInsensitiveCompare("Front Cover") == .orderedSame)
                && !image.data.isEmpty
                && image.data.count + (image.description?.utf8.count ?? 0) < UInt32.max
        }) else {
            throw TagLibManagerError.unsupportedWritePolicy("APE-family artwork accepts one non-empty Front Cover that fits an APE item.")
        }
        if artwork.first?.description?.contains("\0") == true {
            throw MetadataValidationError.embeddedNull(location: "artwork description")
        }
    }

    nonisolated static func validateASFStructuredWrite(_ payload: [String: NSObject], at url: URL) throws {
        do {
            try TagLibMetadataExtractor.validateASFStructuredWrite(payload, at: url)
        } catch let error as NSError where error.domain == "TagLibMetadataExtractor" && error.code == 9291 {
            throw TagLibManagerError.unsupportedWritePolicy(error.localizedDescription)
        }
    }

    nonisolated static func structuredArtworkMatches(
        _ expected: StructuredArtwork,
        _ actual: StructuredArtwork
    ) -> Bool {
        // The writer selects the destination container from the file format;
        // callers cannot reliably predict it (ID3v2, APE, ASF, MP4). Treat the
        // value as informational and compare the payload itself.
        guard expected.mimeType == actual.mimeType,
              expected.data == actual.data else {
            return false
        }

        // MP4 `covr` items do not serialize ID3/ASF picture type or description fields.
        if actual.container == "mp4" { return true }
        if actual.container == "ape" {
            return actual.pictureTypeCode == 3 && (expected.description ?? "") == (actual.description ?? "")
        }
        let pictureTypeMatches: Bool
        if let expectedCode = expected.pictureTypeCode, let actualCode = actual.pictureTypeCode {
            pictureTypeMatches = expectedCode == actualCode
        } else {
            pictureTypeMatches = (expected.pictureType ?? "Front Cover") ==
                (actual.pictureType ?? "Front Cover")
        }
        return pictureTypeMatches && expected.description == actual.description
    }

    nonisolated static func structuredASFAttributeMatches(
        _ expected: StructuredASFAttribute,
        _ actual: StructuredASFAttribute
    ) -> Bool {
        guard expected.key == actual.key,
              expected.type == actual.type,
              expected.language == actual.language,
              expected.stream == actual.stream else {
            return false
        }

        switch expected.type {
        case "bool":
            return structuredBoolean(expected.value) == structuredBoolean(actual.value)
        case "binary", "guid":
            return expected.data == actual.data
        default:
            return normalizedTrimmed(expected.value) == normalizedTrimmed(actual.value)
        }
    }

    nonisolated static func structuredWriteVerification(
        expected: StructuredMetadata,
        before: StructuredMetadata? = nil,
        formatFamily: String? = nil,
        includeProperties: Bool,
        replacingCollections: Set<StructuredMetadataReplaceableCollection>,
        for url: URL,
        verifyPromotedMPEGProperties: Bool = false,
        trackerCommentProjection: String? = nil
    ) -> (failures: [String], advisories: [String]) {
        guard let after = try? readStructuredMetadataResult(from: url) else {
            return (["Could not verify structured metadata after save."], [])
        }

        var warnings: [String] = []
        let promotedValues = verifyPromotedMPEGProperties ? promotedMPEGNativeValues(after) : [:]

        if includeProperties {
            for property in expected.properties {
                let key = property.key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                let actualValues = verifyPromotedMPEGProperties && mpegPromotionPropertyKeys.contains(key)
                    ? promotedValues[key] : after.properties.first {
                    $0.key.caseInsensitiveCompare(property.key) == .orderedSame
                }?.values
                if key == "COMMENT", let trackerCommentProjection {
                    if actualValues != [trackerCommentProjection] {
                        warnings.append("Structured tracker comment differs from its native-slot readback.")
                    }
                } else if property.values.isEmpty {
                    if actualValues != nil {
                        warnings.append("Structured property \(property.key) was expected to be removed after save.")
                    }
                } else if actualValues != property.values {
                    warnings.append("Structured property \(property.key) differs after save.")
                }
            }
        }

        if formatFamily == "mp4", let before {
            var touchedPropertyKeys: Set<String> = []
            if includeProperties {
                for property in expected.properties {
                    let key = property.key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                    if !key.isEmpty { touchedPropertyKeys.insert(key) }
                }
            }
            for atom in expected.mp4Atoms {
                if let projected = TagLibMetadataExtractor.mp4PropertyKey(forAtomKey: atom.key) {
                    touchedPropertyKeys.insert(projected.uppercased())
                }
            }
            let beforeProperties = before.properties.reduce(into: [String: [String]]()) { result, entry in
                let key = entry.key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                guard !key.isEmpty, !isHiddenInternalRawFieldKey(key) else { return }
                result[key, default: []].append(contentsOf: entry.values)
            }
            let afterProperties = after.properties.reduce(into: [String: [String]]()) { result, entry in
                let key = entry.key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                guard !key.isEmpty, !isHiddenInternalRawFieldKey(key) else { return }
                result[key, default: []].append(contentsOf: entry.values)
            }
            for key in Set(beforeProperties.keys).union(afterProperties.keys).sorted()
                where !touchedPropertyKeys.contains(key) {
                if beforeProperties[key] != afterProperties[key] {
                    warnings.append("Untouched structured property \(key) changed after save.")
                }
            }
        }

        var unmatchedFrames = after.id3v2Frames
        for input in expected.id3v2Frames {
            var frame = input
            if frame.type == "versionedText" {
                let v3 = after.id3v2MajorVersion == 3
                frame.frameID = (v3 ? frame.v23ID : frame.v24ID) ?? frame.frameID
                if let description = v3 ? frame.v23Description : frame.v24Description {
                    frame.frameID = "TXXX"
                    frame.description = description
                    frame.type = "userText"
                } else { frame.type = "text" }
            }
            // TagLib canonicalizes these legacy frame identities on extraction.
            if frame.frameID == "TYER" { frame.frameID = "TDRC" }
            if frame.frameID == "TORY" { frame.frameID = "TDOR" }

            // Empty text is the structured removal operation. Verify absence,
            // rather than searching for a frame the writer correctly removed.
            if ["text", "userText"].contains(frame.type), frame.values.isEmpty, frame.value.isEmpty {
                let remains = after.id3v2Frames.contains {
                    ([$0.frameID, $0.frameID == "TYER" ? "TDRC" : $0.frameID == "TORY" ? "TDOR" : $0.frameID].contains(frame.frameID)) && (frame.type != "userText" || $0.description == frame.description)
                }
                if remains { warnings.append("ID3v2 frame \(frame.frameID) remains after removal.") }
                continue
            }
            if let index = unmatchedFrames.firstIndex(where: { structuredID3v2FrameMatches(frame, $0) }) {
                unmatchedFrames.remove(at: index)
            } else {
                warnings.append("ID3v2 frame \(frame.frameID) could not be confirmed after save.")
            }
        }

        let commentsWereWritten = !expected.comments.isEmpty || replacingCollections.contains(.comments)
        if commentsWereWritten, !unorderedCollectionMatches(expected.comments, after.comments, matching: {
            $0.language == $1.language && $0.description == $1.description && $0.text == $1.text
        }) {
            warnings.append("Not all structured comments could be confirmed after save.")
        }

        let lyricsWereWritten = !expected.lyrics.isEmpty || replacingCollections.contains(.lyrics)
        if lyricsWereWritten, !unorderedCollectionMatches(expected.lyrics, after.lyrics, matching: {
            $0.language == $1.language && $0.description == $1.description && $0.text == $1.text
        }) {
            warnings.append("Not all structured lyrics could be confirmed after save.")
        }

        let artworkWasWritten = !expected.artwork.isEmpty || replacingCollections.contains(.artwork)
        if artworkWasWritten, !unorderedCollectionMatches(expected.artwork, after.artwork, matching: {
            structuredArtworkMatches($0, $1)
        }) {
            warnings.append("Not all artwork entries could be confirmed after save.")
        }
        for atom in expected.mp4Atoms {
            guard let actual = after.mp4Atoms.first(where: { $0.key == atom.key }) else {
                if atom.remove {
                    continue
                }
                warnings.append("MP4 atom \(atom.key) could not be confirmed after save.")
                continue
            }
            if atom.remove {
                warnings.append("MP4 atom \(atom.key) was expected to be removed after save.")
                continue
            }
            if atom.type == "bool" {
                if structuredBoolean(atom.value) != structuredBoolean(actual.value) {
                    warnings.append("MP4 atom \(atom.key) value differs after save.")
                }
            } else if atom.type == "intPair" {
                if atom.first != actual.first || atom.second != actual.second {
                    warnings.append("MP4 atom \(atom.key) value differs after save.")
                }
            } else if atom.type == "stringList" {
                if atom.values != actual.values {
                    warnings.append("MP4 atom \(atom.key) values differ after save.")
                }
            } else if let expectedInteger = Int(atom.value), let actualInteger = Int(actual.value) {
                if expectedInteger != actualInteger {
                    warnings.append("MP4 atom \(atom.key) value differs after save.")
                }
            } else if normalizedTrimmed(atom.value) != normalizedTrimmed(actual.value) {
                warnings.append("MP4 atom \(atom.key) value differs after save.")
            }
        }
        var unmatchedAttributes = after.asfAttributes
        for attribute in expected.asfAttributes {
            if let index = unmatchedAttributes.firstIndex(where: { structuredASFAttributeMatches(attribute, $0) }) {
                unmatchedAttributes.remove(at: index)
            } else {
                warnings.append("ASF attribute \(attribute.key) could not be confirmed after save.")
            }
        }
        return (warnings, after.warnings)
    }

    nonisolated static func structuredMetadata(fromBridgeDictionary dict: [String: NSObject]) -> StructuredMetadata {
        let properties = dictionaryArray(dict, "properties").map {
            StructuredPropertyEntry(key: stringValue($0, "key"), values: stringArrayValue($0, "values"))
        }

        let frames = dictionaryArray(dict, "id3v2Frames").map {
            StructuredID3v2Frame(
                frameID: stringValue($0, "id"),
                type: stringValue($0, "type"),
                value: stringValue($0, "value"),
                values: stringArrayValue($0, "values"),
                description: stringValue($0, "description").nilIfEmpty,
                language: stringValue($0, "language").nilIfEmpty,
                url: stringValue($0, "url").nilIfEmpty,
                owner: stringValue($0, "owner").nilIfEmpty,
                data: $0["data"] as? Data,
                fields: $0.reduce(into: [String: String]()) { fields, entry in
                    guard !structuredID3v2TypedFieldKeys.contains(entry.key),
                          let value = entry.value as? String else { return }
                    fields[entry.key] = value
                },
                elementID: stringValue($0, "elementID").nilIfEmpty,
                startTimeMilliseconds: intValue($0, "startTimeMilliseconds"),
                endTimeMilliseconds: intValue($0, "endTimeMilliseconds"),
                startOffset: intValue($0, "startOffset"),
                endOffset: intValue($0, "endOffset"),
                isTopLevel: boolValue($0, "isTopLevel"),
                isOrdered: boolValue($0, "isOrdered"),
                children: stringArrayValue($0, "children"),
                embeddedFrameCount: intValue($0, "embeddedFrameCount")
            )
        }

        let atoms = dictionaryArray(dict, "mp4Atoms").map {
            StructuredMP4Atom(
                key: stringValue($0, "key"),
                type: stringValue($0, "type"),
                value: stringValue($0, "value"),
                values: stringArrayValue($0, "values"),
                first: intValue($0, "first"),
                second: intValue($0, "second"),
                freeformDescription: stringValue($0, "freeformDescription").nilIfEmpty,
                remove: boolValue($0, "remove") ?? false
            )
        }

        let attributes = dictionaryArray(dict, "asfAttributes").map {
            StructuredASFAttribute(
                key: stringValue($0, "key"),
                type: stringValue($0, "type"),
                value: stringValue($0, "value"),
                data: $0["data"] as? Data,
                pictureType: stringValue($0, "pictureType").nilIfEmpty,
                mimeType: stringValue($0, "mimeType").nilIfEmpty,
                description: stringValue($0, "description").nilIfEmpty,
                language: intValue($0, "language") ?? 0,
                stream: intValue($0, "stream") ?? 0
            )
        }

        let artwork = dictionaryArray(dict, "artwork").compactMap { entry -> StructuredArtwork? in
            guard let data = entry["data"] as? Data else { return nil }
            return StructuredArtwork(
                container: stringValue(entry, "container"),
                pictureType: stringValue(entry, "pictureType").nilIfEmpty,
                pictureTypeCode: intValue(entry, "pictureTypeCode"),
                mimeType: stringValue(entry, "mimeType").nilIfEmpty ?? "application/octet-stream",
                description: stringValue(entry, "description").nilIfEmpty,
                data: data
            )
        }

        let lyrics = dictionaryArray(dict, "lyrics").map {
            StructuredLyrics(
                language: stringValue($0, "language").nilIfEmpty ?? "eng",
                description: stringValue($0, "description"),
                text: stringValue($0, "text")
            )
        }

        let comments = dictionaryArray(dict, "comments").map {
            StructuredComment(
                language: stringValue($0, "language").nilIfEmpty ?? "eng",
                description: stringValue($0, "description"),
                text: stringValue($0, "text")
            )
        }

        let warnings = (dict["warnings"] as? [String]) ?? []

        return StructuredMetadata(
            properties: properties,
            id3v2Frames: frames,
            mp4Atoms: atoms,
            asfAttributes: attributes,
            artwork: artwork,
            lyrics: lyrics,
            comments: comments,
            warnings: warnings,
            id3v2MajorVersion: (dict["id3v2MajorVersion"] as? NSNumber).flatMap { $0.intValue > 0 ? $0.intValue : nil }
        )
    }

    public nonisolated static func bestEffortStructuredMetadata(from url: URL) -> StructuredMetadata? {
        try? readStructuredMetadataResult(from: url)
    }

    public nonisolated static func readStructuredMetadataResult(from url: URL) throws -> StructuredMetadata {
        try readStructuredMetadataResult(from: url, afterExtraction: {})
    }

    nonisolated static func readStructuredMetadataResult(
        from url: URL,
        afterExtraction: () throws -> Void
    ) throws -> StructuredMetadata {
        guard let identityBeforeRead = MetadataFileIdentity.read(at: url) else {
            throw TagLibManagerError.invalidFile
        }
        let projections = try MetadataProjectionReader.extract(from: url, options: .structured)
        try afterExtraction()
        guard identityBeforeRead.hasSameReadableContents(as: MetadataFileIdentity.read(at: url)) == true else {
            throw TagLibManagerError.fileChanged
        }
        guard let bridgeStructured = projections["structured"] as? [String: NSObject] else {
            throw TagLibManagerError.failedToReadWithUnderlying(
                "The bridge returned an incomplete structured metadata projection set."
            )
        }
        return structuredMetadata(fromBridgeDictionary: bridgeStructured)
    }

    nonisolated static func validateStructuredMetadataForWrite(
        _ metadata: StructuredMetadata,
        includeProperties: Bool
    ) throws {
        func check(_ value: String?, _ location: String) throws {
            if let value, value.contains("\0") {
                throw MetadataValidationError.embeddedNull(location: location)
            }
        }

        if !includeProperties && !metadata.properties.isEmpty {
            throw MetadataValidationError.propertiesRequireIncludeProperties
        }

        var seenPropertyKeys: Set<String> = []
        for (index, property) in metadata.properties.enumerated() {
            try check(property.key, "properties[\(index)].key")
            let normalizedKey = property.key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if !normalizedKey.isEmpty, !seenPropertyKeys.insert(normalizedKey).inserted {
                throw RawMetadataPatchError.conflictingKey(normalizedKey)
            }
            for (valueIndex, value) in property.values.enumerated() {
                try check(value, "properties[\(index)].values[\(valueIndex)]")
            }
        }

        let supportedFrameTypes: Set<String> = [
            "text", "versionedText", "userText", "url", "ufid", "chapter", "tableOfContents", "podcast"
        ]
        for (index, frame) in metadata.id3v2Frames.enumerated() {
            if !supportedFrameTypes.contains(frame.type) {
                throw MetadataValidationError.unsupportedID3v2FrameType(frame.type)
            }
            try check(frame.frameID, "id3v2Frames[\(index)].frameID")
            try check(frame.type, "id3v2Frames[\(index)].type")
            try check(frame.value, "id3v2Frames[\(index)].value")
            for (valueIndex, value) in frame.values.enumerated() {
                try check(value, "id3v2Frames[\(index)].values[\(valueIndex)]")
            }
            try check(frame.description, "id3v2Frames[\(index)].description")
            try check(frame.language, "id3v2Frames[\(index)].language")
            try check(frame.url, "id3v2Frames[\(index)].url")
            try check(frame.owner, "id3v2Frames[\(index)].owner")
            try check(frame.elementID, "id3v2Frames[\(index)].elementID")
            for (childIndex, child) in frame.children.enumerated() {
                try check(child, "id3v2Frames[\(index)].children[\(childIndex)]")
            }
            for (key, value) in frame.fields {
                try check(key, "id3v2Frames[\(index)].fields key")
                try check(value, "id3v2Frames[\(index)].fields value")
            }
        }

        for (index, atom) in metadata.mp4Atoms.enumerated() {
            try check(atom.key, "mp4Atoms[\(index)].key")
            try check(atom.type, "mp4Atoms[\(index)].type")
            try check(atom.value, "mp4Atoms[\(index)].value")
            for (valueIndex, value) in atom.values.enumerated() {
                try check(value, "mp4Atoms[\(index)].values[\(valueIndex)]")
            }
            try check(atom.freeformDescription, "mp4Atoms[\(index)].freeformDescription")
        }

        for (index, attribute) in metadata.asfAttributes.enumerated() {
            try check(attribute.key, "asfAttributes[\(index)].key")
            try check(attribute.type, "asfAttributes[\(index)].type")
            try check(attribute.value, "asfAttributes[\(index)].value")
            try check(attribute.pictureType, "asfAttributes[\(index)].pictureType")
            try check(attribute.mimeType, "asfAttributes[\(index)].mimeType")
            try check(attribute.description, "asfAttributes[\(index)].description")
        }

        for (index, artwork) in metadata.artwork.enumerated() {
            try check(artwork.container, "artwork[\(index)].container")
            try check(artwork.pictureType, "artwork[\(index)].pictureType")
            try check(artwork.mimeType, "artwork[\(index)].mimeType")
            try check(artwork.description, "artwork[\(index)].description")
        }

        for (index, lyrics) in metadata.lyrics.enumerated() {
            try check(lyrics.language, "lyrics[\(index)].language")
            try check(lyrics.description, "lyrics[\(index)].description")
            try check(lyrics.text, "lyrics[\(index)].text")
        }
        for (index, comment) in metadata.comments.enumerated() {
            try check(comment.language, "comments[\(index)].language")
            try check(comment.description, "comments[\(index)].description")
            try check(comment.text, "comments[\(index)].text")
        }
    }

    @discardableResult
    public nonisolated static func writeStructuredMetadataWithVerification(
        _ metadata: StructuredMetadata,
        to url: URL,
        riffPolicy: RIFFMetadataWritePolicy = .preserveInfo,
        includeProperties: Bool = false,
        replacingCollections: Set<StructuredMetadataReplaceableCollection> = [],
        verifyAfterWrite: Bool = true,
        expectedVersion: MetadataFileVersion? = nil
    ) throws -> MetadataWriteResult {
        let ext = url.pathExtension.lowercased()
        guard !ext.isEmpty, TagLibMetadataExtractor.isWritableFormat(ext) else {
            throw TagLibManagerError.unsupportedFormat
        }

        if ["wav", "aiff", "aif", "aifc", "afc"].contains(ext),
           riffPolicy == .syncBasicFieldsToInfo {
            throw TagLibManagerError.unsupportedWritePolicy(
                "syncBasicFieldsToInfo is not implemented; use preserveInfo or id3v2Only."
            )
        }

        let family = capability(forExtension: ext)?.identifier
        if ["mp4", "asf"].contains(family ?? ""),
           !metadata.comments.isEmpty || !metadata.lyrics.isEmpty ||
           replacingCollections.contains(.comments) || replacingCollections.contains(.lyrics) {
            throw TagLibManagerError.unsupportedWritePolicy("This format requires semantic Comment/Lyrics fields, not ID3 comment/lyric collections.")
        }
        try validateStructuredMetadataForWrite(metadata, includeProperties: includeProperties)
        try validateAPEArtwork(metadata.artwork, family: family)
        if family == "mp4", includeProperties {
            let properties = metadata.properties.reduce(into: [String: [String]]()) {
                $0[$1.key.trimmingCharacters(in: .whitespacesAndNewlines)] = $1.values
            }
            try TagLibMetadataExtractor.validateMP4PropertyValues(properties)
        }
        if family == "asf", includeProperties, metadata.properties.contains(where: {
            let key = $0.key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            return key == "YEAR" || key == "DATE"
        }) {
            throw TagLibManagerError.unsupportedWritePolicy(
                "ASF structured YEAR and DATE properties are not safely representable; use typed date fields or asfAttributes"
            )
        }
        if metadata.id3v2Frames.isEmpty && metadata.mp4Atoms.isEmpty && metadata.asfAttributes.isEmpty &&
            metadata.artwork.isEmpty && metadata.comments.isEmpty && metadata.lyrics.isEmpty &&
            (!includeProperties || metadata.properties.isEmpty) && replacingCollections.isEmpty && riffPolicy == .preserveInfo {
            let version = try fileVersion(at: url)
            if let expectedVersion, version != expectedVersion { throw TagLibManagerError.fileChanged }
            try MetadataProjectionReader.validateReadableAudioFile(at: url)
            guard version == (try? fileVersion(at: url)) else { throw TagLibManagerError.fileChanged }
            return MetadataWriteResult(warnings: [])
        }
        let observedVersion = try fileVersion(at: url)
        if let expectedVersion, expectedVersion != observedVersion { throw TagLibManagerError.fileChanged }
        let beforeStructured = try readStructuredMetadataResult(from: url)
        guard observedVersion == (try? fileVersion(at: url)) else { throw TagLibManagerError.fileChanged }
        let isID3v23 = beforeStructured.id3v2MajorVersion == 3
        if isID3v23 {
            if ID3v23DateSafety.isDateEdit(metadata, includeProperties: includeProperties) {
                throw TagLibManagerError.unsupportedWritePolicy(
                    "ID3v2.3 date frames are read-only through structured writes."
                )
            }
            if let reason = ID3v23DateSafety.unpreservableReason(in: beforeStructured.id3v2Frames) {
                throw TagLibManagerError.unsupportedWritePolicy(reason)
            }
        }
        var effectiveMetadata = metadata
        if isID3v23 {
            effectiveMetadata.id3v2Frames.append(
                contentsOf: ID3v23DateSafety.preservationFrames(in: beforeStructured.id3v2Frames)
            )
        }
        for atom in metadata.mp4Atoms where !atom.remove {
            if let value = Int(atom.value), atom.key == "©mvi" || atom.key == "©mvc" {
                try validateNativeMovement(value, field: atom.key == "©mvi" ? .movementNumber : .movementCount, for: url)
            }
        }

        let payload = bridgePayload(
            from: effectiveMetadata,
            includeProperties: includeProperties,
            replacingCollections: replacingCollections,
            riffPolicy: riffPolicy
        )

        var trackerCommentProjection: String?
        return try MetadataFileTransaction.withAtomicMetadataWriteMutation(
            at: url, expectedVersion: expectedVersion ?? observedVersion,
            promotesLegacyFLACText: includeProperties && !effectiveMetadata.properties.isEmpty,
            validateBeforeStaging: {
                if includeProperties, TrackerCommentSlots.applies(to: url),
                   let comment = effectiveMetadata.properties.first(where: {
                       $0.key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() == "COMMENT"
                   }) {
                    trackerCommentProjection = try TrackerCommentSlots.projectedComment(
                        comment.values.map(normalizedTrimmed), at: url
                    )
                }
                if family == "asf" {
                    try validateASFStructuredWrite(payload, at: url)
                }
                if hasNativeTextPrimary(family), effectiveMetadata.artwork.isEmpty,
                   effectiveMetadata.properties.allSatisfy({ $0.values.isEmpty }) {
                    let removesArtwork = family != "flac" && replacingCollections.contains(.artwork)
                    try validatePrimaryTextRemoval(
                        format: family,
                        nativeKeys: removesArtwork ? ["COVER ART (FRONT)", "COVER ART (BACK)"] : [],
                        propertyKeys: Set(effectiveMetadata.properties.map {
                            $0.key.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                        }),
                        at: url
                    )
                }
            }
        ) { mutationURL in
            var warnings: [String] = []
            var verificationFailures: [String] = []
            let verifyMPEGPromotion = try verifyAfterWrite && includeProperties && verifiesMPEGPropertyPromotion(
                keys: effectiveMetadata.properties.map(\.key), format: family, at: mutationURL
            )

            try TagLibMetadataExtractor.writeStructuredMetadataInPlace(payload, to: mutationURL)

            if isID3v23 {
                let afterStructured = try readStructuredMetadataResult(from: mutationURL)
                verificationFailures.append(contentsOf: ID3v23DateSafety.unexpectedChanges(
                    before: beforeStructured.id3v2Frames,
                    after: afterStructured.id3v2Frames
                ))
            }

            if verifyAfterWrite {
                let verification = structuredWriteVerification(
                    expected: effectiveMetadata,
                    before: beforeStructured,
                    formatFamily: family,
                    includeProperties: includeProperties,
                    replacingCollections: replacingCollections,
                    for: mutationURL,
                    verifyPromotedMPEGProperties: verifyMPEGPromotion,
                    trackerCommentProjection: trackerCommentProjection
                )
                verificationFailures.append(contentsOf: verification.failures)
                warnings.append(contentsOf: verification.failures)
                warnings.append(contentsOf: verification.advisories)
            }
            try throwOnVerificationFailures(verificationFailures)
            return MetadataWriteResult(warnings: warnings)
        }
    }

}
