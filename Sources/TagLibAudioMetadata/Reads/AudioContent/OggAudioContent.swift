import Foundation
import CryptoKit

extension AudioContentReader {
    mutating func ogg() throws {
        var offset: UInt64 = 0
        var sequence: UInt32 = 0
        var serial: UInt64?
        var pending = false
        var terminal = false
        var audioGranule: UInt64 = 0
        var stream = OggPacketStream()

        while offset < size {
            let page = try bytes(at: offset, count: 27)
            let flags = page[5]
            let granule = integer(page[6..<14], littleEndian: true)
            let streamSerial = integer(page[14..<18], littleEndian: true)
            let segmentCount = Int(page[26])
            guard page.prefix(4) == Data("OggS".utf8), page[4] == 0, flags & 0xf8 == 0,
                  !terminal, (flags & 1 != 0) == pending,
                  (flags & 2 != 0) == (serial == nil), serial == nil || serial == streamSerial,
                  integer(page[18..<22], littleEndian: true) == UInt64(sequence), segmentCount > 0 else {
                throw MetadataAudioContentError.unavailable
            }

            let lacing = try bytes(at: offset + 27, count: segmentCount)
            let payloadCount = lacing.reduce(0) { $0 + Int($1) }
            var bytes = try bytes(at: offset, count: 27 + segmentCount + payloadCount)
            let checksum = integer(page[22..<26], littleEndian: true)
            bytes.replaceSubrange(22..<26, with: [0, 0, 0, 0])
            guard UInt64(Self.oggCRC(bytes)) == checksum else { throw MetadataAudioContentError.unavailable }

            if serial == nil {
                guard lacing.dropLast().allSatisfy({ $0 == 255 }), lacing.last != 255,
                      granule == 0 else { throw MetadataAudioContentError.unavailable }
                serial = streamSerial
            }

            let audioPacketsBeforePage = stream.audioPacketCount
            let packetsBeforePage = stream.packetCount
            var cursor = 27 + segmentCount
            for length in lacing {
                let end = cursor + Int(length)
                try stream.append(bytes[cursor..<end])
                cursor = end
                if length < 255 { try stream.finishPacket(hash: &hash) }
            }
            pending = lacing.last == 255
            if stream.audioPacketCount > audioPacketsBeforePage {
                guard granule <= UInt64(Int64.max), granule >= audioGranule else {
                    throw MetadataAudioContentError.unavailable
                }
                audioGranule = granule
            } else if stream.packetCount > packetsBeforePage {
                guard granule == 0 else { throw MetadataAudioContentError.unavailable }
            } else {
                // Some writers set zero on nonterminating header-only pages.
                // Lacing still unambiguously identifies the comment bytes.
                guard granule == UInt64.max || (granule == 0 && stream.isReadingHeader) else {
                    throw MetadataAudioContentError.unavailable
                }
            }
            terminal = flags & 4 != 0
            if terminal {
                guard !pending, stream.audioPacketCount > audioPacketsBeforePage else {
                    throw MetadataAudioContentError.unavailable
                }
            }
            offset += UInt64(bytes.count)
            sequence &+= 1
        }
        guard terminal, stream.audioPacketCount > 0, audioGranule > 0 else { throw MetadataAudioContentError.unavailable }
        appendNumber(audioGranule)
    }

    private static let oggCRCtable: [UInt32] = (0..<256).map { byte in
        var crc = UInt32(byte) << 24
        for _ in 0..<8 {
            crc = (crc << 1) ^ (crc & 0x8000_0000 == 0 ? 0 : 0x04c1_1db7)
        }
        return crc
    }

    private static func oggCRC(_ data: Data) -> UInt32 {
        data.reduce(0) { crc, byte in
            (crc << 8) ^ oggCRCtable[Int(UInt8(truncatingIfNeeded: crc >> 24) ^ byte)]
        }
    }
}

/// The packet digest keeps memory bounded even when a comment or codec header
/// spans arbitrarily many pages. Page lacing affects neither digest nor length.
private struct OggPacketStream {
    private enum Codec {
        case vorbis, opus
        var headerCount: UInt64 { self == .vorbis ? 3 : 2 }
    }

    private var codec: Codec?
    private var packet = SHA256()
    private var length: UInt64 = 0
    private var prefix = Data()
    private var comment: OggComment?
    private(set) var packetCount: UInt64 = 0
    private(set) var audioPacketCount: UInt64 = 0
    var isReadingHeader: Bool { packetCount < (codec?.headerCount ?? 1) }

    mutating func append(_ segment: Data) throws {
        length += UInt64(segment.count)
        if packetCount == 1 {
            if comment == nil {
                comment = OggComment(codec == .vorbis ? Data([3]) + Data("vorbis".utf8) : Data("OpusTags".utf8),
                                     vorbis: codec == .vorbis)
            }
            try comment?.append(segment)
        } else {
            packet.update(data: segment)
            // The largest supported Opus identification packet is 276 bytes.
            if prefix.count < 276 { prefix.append(contentsOf: segment.prefix(276 - prefix.count)) }
        }
    }

    mutating func finishPacket(hash: inout SHA256) throws {
        guard length > 0 else { throw MetadataAudioContentError.unavailable }
        if packetCount == 0 {
            if prefix.starts(with: Data([1]) + Data("vorbis".utf8)) {
                try validateVorbisIdentification()
                codec = .vorbis
                hash.update(data: Data("vorbis".utf8))
            } else if prefix.starts(with: Data("OpusHead".utf8)) {
                try validateOpusIdentification()
                codec = .opus
                hash.update(data: Data("opus".utf8))
            } else {
                throw MetadataAudioContentError.unavailable
            }
        } else if packetCount == 1 {
            guard comment?.isComplete == true else { throw MetadataAudioContentError.unavailable }
            comment = nil
        } else if codec == .vorbis && packetCount == 2 {
            guard length > 7, prefix.starts(with: Data([5]) + Data("vorbis".utf8)) else {
                throw MetadataAudioContentError.unavailable
            }
        } else {
            if codec == .vorbis && prefix[0] & 1 != 0 { throw MetadataAudioContentError.unavailable }
            audioPacketCount += 1
        }

        if packetCount != 1 {
            var size = length.bigEndian
            withUnsafeBytes(of: &size) { hash.update(bufferPointer: $0) }
            hash.update(data: Data(packet.finalize()))
        }
        packetCount += 1
        packet = SHA256()
        prefix.removeAll(keepingCapacity: true)
        length = 0
    }

    private func validateVorbisIdentification() throws {
        guard length == 30, prefix[7..<11].allSatisfy({ $0 == 0 }), prefix[11] != 0,
              prefix[12..<16].contains(where: { $0 != 0 }),
              prefix[28] & 15 >= 6, prefix[28] >> 4 <= 13,
              prefix[28] & 15 <= prefix[28] >> 4, prefix[29] == 1 else {
            throw MetadataAudioContentError.unavailable
        }
    }

    private func validateOpusIdentification() throws {
        guard length >= 19, prefix[8] == 1, prefix[9] != 0 else {
            throw MetadataAudioContentError.unavailable
        }
        let channels = Int(prefix[9])
        switch prefix[18] {
        case 0:
            guard length == 19, channels <= 2 else { throw MetadataAudioContentError.unavailable }
        case 1:
            guard channels <= 8, length == UInt64(21 + channels) else { throw MetadataAudioContentError.unavailable }
            let streams = Int(prefix[19])
            let coupled = Int(prefix[20])
            guard streams > 0, coupled <= streams, streams + coupled == channels,
                  prefix[21..<(21 + channels)].allSatisfy({ $0 == 255 || Int($0) < channels }) else {
                throw MetadataAudioContentError.unavailable
            }
        default: throw MetadataAudioContentError.unavailable
        }
    }
}

/// Validates the length vector while skipping the vendor and comments. Opus
/// allows padding or binary metadata after the vector. Vorbis ends in one bit
/// stored in the final framing byte.
private struct OggComment {
    private enum State { case signature, vendorLength, vendor, count, fieldLength, field, suffix, finished }

    let signature: Data
    let vorbis: Bool
    private var state = State.signature
    private var signatureIndex = 0
    private var number: UInt32 = 0
    private var numberBytes = 0
    private var remaining: UInt32 = 0
    private var fields: UInt32 = 0

    init(_ signature: Data, vorbis: Bool) {
        self.signature = signature
        self.vorbis = vorbis
    }

    var isComplete: Bool { state == .finished || (!vorbis && state == .suffix) }

    mutating func append(_ bytes: Data) throws {
        var cursor = bytes.startIndex
        while cursor < bytes.endIndex {
            switch state {
            case .signature:
                guard bytes[cursor] == signature[signatureIndex] else { throw MetadataAudioContentError.unavailable }
                signatureIndex += 1
                cursor += 1
                if signatureIndex == signature.count { state = .vendorLength }
            case .vendorLength, .count, .fieldLength:
                number |= UInt32(bytes[cursor]) << (8 * numberBytes)
                numberBytes += 1
                cursor += 1
                if numberBytes == 4 {
                    if state == .count {
                        fields = number
                        state = fields == 0 ? .suffix : .fieldLength
                    } else {
                        remaining = number
                        if state == .vendorLength {
                            state = remaining == 0 ? .count : .vendor
                        } else {
                            state = .field
                            if remaining == 0 { finishField() }
                        }
                    }
                    numberBytes = 0
                    number = 0
                }
            case .vendor, .field:
                let skip = min(Int(remaining), bytes.endIndex - cursor)
                cursor += skip
                remaining -= UInt32(skip)
                if remaining == 0 {
                    if state == .vendor { state = .count } else { finishField() }
                }
            case .suffix:
                if !vorbis { return }
                guard bytes[cursor] == 1 else { throw MetadataAudioContentError.unavailable }
                cursor += 1
                state = .finished
            case .finished:
                throw MetadataAudioContentError.unavailable
            }
        }
    }

    private mutating func finishField() {
        fields -= 1
        state = fields == 0 ? .suffix : .fieldLength
    }
}
