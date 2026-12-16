import Foundation
import CryptoKit
import Darwin

/// An opaque SHA-256 identity of encoded audio and its interpretation parameters.
/// Known metadata is excluded, including WAVE `bext` / `iXML` and BWF time
/// references; other ancillary changes can change the identity. It is not a
/// perceptual fingerprint, a filesystem revision, or a cross-format recording identifier.
///
/// Request it with `readSnapshot(from:includingAudioContent:)` or
/// `readBasicSnapshot(from:includingAudioContent:)`. Supported layouts include
/// FLAC, MPEG audio, MP4, Ogg Vorbis/Opus, WAVE and AIFF.
/// Do not infer continuity from two missing identities. Tokens are for in-memory
/// comparison within this package version, not persistent identifiers.
public struct MetadataAudioContentIdentity: Hashable, Sendable {
    private let digest: Data

    nonisolated fileprivate init(digest: Data) {
        self.digest = digest
    }
}

public enum MetadataAudioContentError: Error, Equatable, Sendable, LocalizedError {
    /// No supported, unambiguous audio layout was available. Require explicit reload.
    case unavailable
    /// The encoded audio or its interpretation parameters differ from the baseline.
    case changed

    public var errorDescription: String? {
        switch self {
        case .unavailable: "Audio-content continuity is unavailable; explicitly reload before editing."
        case .changed: "The audio content changed; explicitly reload before editing."
        }
    }
}

/// A bounded-memory reader. Chunk payloads are streamed; tag payloads are skipped.
/// Unknown WAVE/AIFF chunks are retained conservatively, so some ancillary edits
/// can require reload rather than accidentally granting continuity.
nonisolated struct AudioContentReader {
    private struct Window {
        var offset: UInt64 = 0
        var data = Data()

        func contains(offset start: UInt64, count: Int) -> Bool {
            start >= offset && start + UInt64(count) <= offset + UInt64(data.count)
        }
    }

    let handle: FileHandle
    let size: UInt64
    var hash = SHA256()

    private var window = Window()
    // MP4 walks sample tables and sample data in tandem, often at distant
    // offsets. Retain the other hot region without buffering either table.
    private var alternate = Window()

    init(handle: FileHandle, size: UInt64) {
        self.handle = handle
        self.size = size
    }

    mutating func bytes(at offset: UInt64, count: Int) throws -> Data {
        guard count >= 0, count <= 65_536, offset <= size,
              UInt64(count) <= size - offset else { throw MetadataAudioContentError.unavailable }
        if count == 0 { return Data() }
        if !window.contains(offset: offset, count: count) {
            let previous = window
            if alternate.contains(offset: offset, count: count) {
                window = alternate
            } else {
                try handle.seek(toOffset: offset)
                window = Window(offset: offset)
                let windowSize = Int(min(size - offset, 65_536))
                while window.data.count < windowSize {
                    let part = try handle.read(upToCount: windowSize - window.data.count) ?? Data()
                    guard !part.isEmpty else { throw MetadataAudioContentError.unavailable }
                    window.data.append(part)
                }
            }
            alternate = previous
        }
        let start = Int(offset - window.offset)
        return window.data.subdata(in: start..<(start + count))
    }

    mutating func byte(at offset: UInt64) throws -> UInt8 {
        guard offset >= window.offset, offset - window.offset < UInt64(window.data.count) else {
            return try bytes(at: offset, count: 1)[0]
        }
        return window.data[Int(offset - window.offset)]
    }

    func integer(_ bytes: Data, littleEndian: Bool = false) -> UInt64 {
        if littleEndian { return bytes.reversed().reduce(0) { ($0 << 8) | UInt64($1) } }
        return bytes.reduce(0) { ($0 << 8) | UInt64($1) }
    }

    mutating func number(at offset: UInt64, count: Int, littleEndian: Bool = false) throws -> UInt64 {
        integer(try bytes(at: offset, count: count), littleEndian: littleEndian)
    }

    mutating func appendNumber(_ number: UInt64) {
        var length = number.bigEndian
        withUnsafeBytes(of: &length) { hash.update(bufferPointer: $0) }
    }

    /// Length framing and a domain marker prevent ambiguous concatenations.
    mutating func appendRange(_ offset: UInt64, _ count: UInt64, kind: Data) throws {
        guard offset <= size, count <= size - offset else { throw MetadataAudioContentError.unavailable }
        hash.update(data: kind)
        appendNumber(count)
        var position = offset
        var remaining = count
        while remaining > 0 {
            let part = try bytes(at: position, count: Int(min(remaining, 65_536)))
            hash.update(data: part)
            position += UInt64(part.count)
            remaining -= UInt64(part.count)
        }
    }

    mutating func identity() throws -> MetadataAudioContentIdentity {
        hash.update(data: Data("TagLibAudioMetadata.audio.v2".utf8))
        let start = try skipLeadingID3()
        let magic = try bytes(at: start, count: 4)
        switch String(decoding: magic, as: UTF8.self) {
        case "fLaC":
            try flac(at: start)
        case "RIFF" where start == 0, "FORM" where start == 0:
            try chunked(littleEndian: magic == Data("RIFF".utf8))
        case "OggS" where start == 0:
            try ogg()
        default:
            if magic[0] == 0xff && magic[1] & 0xe0 == 0xe0 {
                try mpeg(at: start)
            } else if start == 0 {
                try mp4()
            } else {
                throw MetadataAudioContentError.unavailable
            }
        }
        return MetadataAudioContentIdentity(digest: Data(hash.finalize()))
    }

    private mutating func chunked(littleEndian: Bool) throws {
        let header = try bytes(at: 0, count: 12)
        let form = String(decoding: header[8..<12], as: UTF8.self)
        guard (littleEndian && form == "WAVE") || (!littleEndian && ["AIFF", "AIFC"].contains(form)),
              integer(Data(header[4..<8]), littleEndian: littleEndian) == size - 8 else {
            throw MetadataAudioContentError.unavailable
        }
        hash.update(data: Data(form.utf8))
        var offset: UInt64 = 12
        var formatCount = 0
        var audioCount = 0
        while offset < size {
            let chunk = try bytes(at: offset, count: 8)
            let name = String(decoding: chunk.prefix(4), as: UTF8.self)
            let length = integer(Data(chunk[4..<8]), littleEndian: littleEndian)
            let start = offset + 8
            guard length <= size - start, length % 2 <= size - start - length else {
                throw MetadataAudioContentError.unavailable
            }
            if name == (littleEndian ? "fmt " : "COMM") {
                formatCount += 1
                guard length >= (littleEndian ? 16 : (form == "AIFC" ? 22 : 18)) else {
                    throw MetadataAudioContentError.unavailable
                }
            }
            if name == (littleEndian ? "data" : "SSND") {
                audioCount += 1
                guard length > (littleEndian ? 0 : 8) else { throw MetadataAudioContentError.unavailable }
                if !littleEndian {
                    let soundHeader = try bytes(at: start, count: 8)
                    guard integer(Data(soundHeader.prefix(4)), littleEndian: false) < length - 8 else {
                        throw MetadataAudioContentError.unavailable
                    }
                }
            }
            var isMetadata: Bool
            if littleEndian {
                // TagLib can move BWF/iXML metadata across data during a tag save.
                // Their contents (including BWF time references) are outside audio identity.
                isMetadata = ["id3 ", "ID3 ", "JUNK", "PAD ", "bext", "iXML"].contains(name)
                if name == "LIST" {
                    guard length >= 4 else { throw MetadataAudioContentError.unavailable }
                    isMetadata = try bytes(at: start, count: 4) == Data("INFO".utf8)
                }
                // Nested wave-data lists and alternate data layouts are not supported.
                if name == "LIST", !isMetadata { throw MetadataAudioContentError.unavailable }
            } else {
                isMetadata = ["ID3 ", "NAME", "AUTH", "(c) ", "ANNO"].contains(name)
            }
            if !isMetadata {
                try appendRange(start, length, kind: Data(chunk.prefix(4)))
            }
            offset = start + length + length % 2
        }
        guard offset == size, formatCount == 1, audioCount == 1 else {
            throw MetadataAudioContentError.unavailable
        }
    }
}

extension TagLibMetadataManager {
    /// Called inside the snapshot's outer exact-version checks. Descriptor and path
    /// checks also bind the streamed bytes to that same observed file revision.
    nonisolated static func audioContentIdentity(
        at url: URL, version: MetadataFileVersion, afterAudioRead: () throws -> Void = {}
    ) throws -> MetadataAudioContentIdentity? {
        let descriptor = url.path.withCString { Darwin.open($0, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC) }
        guard descriptor >= 0 else { throw TagLibManagerError.invalidFile }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? handle.close() }

        func descriptorVersion() throws -> MetadataFileVersion {
            guard let identity = MetadataFileIdentity.read(descriptor: descriptor) else {
                throw TagLibManagerError.invalidFile
            }
            return identity.version
        }

        guard try descriptorVersion() == version else { throw TagLibManagerError.fileChanged }
        let size = try handle.seekToEnd()
        var reader = AudioContentReader(handle: handle, size: size)
        let identity: MetadataAudioContentIdentity?
        do {
            identity = try reader.identity()
        } catch MetadataAudioContentError.unavailable {
            identity = nil
        }
        // Per-call seam used to exercise a replacement during the streaming interval.
        try afterAudioRead()
        guard try descriptorVersion() == version, version == (try? fileVersion(at: url)) else {
            throw TagLibManagerError.fileChanged
        }
        return identity
    }

    nonisolated static func requireAudioContent(
        at url: URL, matching expected: MetadataAudioContentIdentity
    ) throws {
        let version = try fileVersion(at: url)
        guard let actual = try audioContentIdentity(at: url, version: version) else {
            throw MetadataAudioContentError.unavailable
        }
        guard actual == expected else { throw MetadataAudioContentError.changed }
    }
}
