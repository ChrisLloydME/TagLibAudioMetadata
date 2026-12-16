import Foundation
import CryptoKit

extension AudioContentReader {
    mutating func skipLeadingID3() throws -> UInt64 {
        var offset: UInt64 = 0
        while size - offset >= 3, try bytes(at: offset, count: 3) == Data("ID3".utf8) {
            let header = try bytes(at: offset, count: 10)
            let version = header[3]
            let allowedFlags: UInt8
            switch version {
            case 2: allowedFlags = 0xc0
            case 3: allowedFlags = 0xe0
            case 4: allowedFlags = 0xf0
            default: throw MetadataAudioContentError.unavailable
            }
            let sizeBytes = header[6..<10]
            guard header[4] != 0xff, header[5] & ~allowedFlags == 0,
                  sizeBytes.allSatisfy({ $0 < 0x80 }) else {
                throw MetadataAudioContentError.unavailable
            }
            let length = sizeBytes.reduce(UInt64(0)) { ($0 << 7) | UInt64($1) }
            offset += 10
            guard length <= size - offset else { throw MetadataAudioContentError.unavailable }
            offset += length
            if header[5] & 0x10 != 0 {
                let footer = try bytes(at: offset, count: 10)
                guard footer.prefix(3) == Data("3DI".utf8), footer.dropFirst(3) == header.dropFirst(3) else {
                    throw MetadataAudioContentError.unavailable
                }
                offset += 10
            }
        }
        return offset
    }

    mutating func mpeg(at start: UInt64) throws {
        let end = try mpegTagBoundary(after: start)
        var offset = start
        var stream: MPEGFrame?
        var frames = 0
        while offset < end {
            guard end - offset >= 4 else { throw MetadataAudioContentError.unavailable }
            let header = try MPEGFrame(bytes(at: offset, count: 4))
            guard header.length <= end - offset else { throw MetadataAudioContentError.unavailable }
            if let stream {
                guard stream.version == header.version, stream.layer == header.layer,
                      stream.sampleRate == header.sampleRate, stream.mono == header.mono else {
                    throw MetadataAudioContentError.unavailable
                }
            } else {
                stream = header
            }
            offset += header.length
            frames += 1
        }
        // Reject isolated apparent sync words and unframed bytes.
        guard frames >= 2 else { throw MetadataAudioContentError.unavailable }
        // Include whole verified MPEG frames, including any first-frame seek
        // header and encoder delay/padding fields embedded inside that frame.
        try appendRange(start, end - start, kind: Data("mpeg".utf8))
    }

    private mutating func mpegTagBoundary(after start: UInt64) throws -> UInt64 {
        var end = size
        var id3 = false
        var ape = false
        var lyrics = false
        while end > start {
            let remaining = end - start
            if !id3, remaining >= 128, try bytes(at: end - 128, count: 3) == Data("TAG".utf8) {
                end -= 128
                id3 = true
            } else if !ape, remaining >= 32, try bytes(at: end - 32, count: 8) == Data("APETAGEX".utf8) {
                end = try apeTagStart(footer: end - 32, lowerBound: start)
                ape = true
            } else if !lyrics, remaining >= 9, let boundary = try lyricsTagStart(end: end, lowerBound: start) {
                end = boundary
                lyrics = true
            } else {
                break
            }
        }
        return end
    }

    private mutating func apeTagStart(footer: UInt64, lowerBound: UInt64) throws -> UInt64 {
        let record = try bytes(at: footer, count: 32)
        let version = integer(record[8..<12], littleEndian: true)
        let length = integer(record[12..<16], littleEndian: true)
        let items = integer(record[16..<20], littleEndian: true)
        let flags = integer(record[20..<24], littleEndian: true)
        guard version == 1_000 || version == 2_000, length >= 32,
              length - 32 <= footer - lowerBound, items <= (length - 32) / 10,
              flags & 0x7fff_fffe == 0, record.suffix(8).allSatisfy({ $0 == 0 }) else {
            throw MetadataAudioContentError.unavailable
        }
        let start = footer - (length - 32)
        var item = start
        for _ in 0..<items {
            guard footer - item >= 10 else { throw MetadataAudioContentError.unavailable }
            let valueLength = try number(at: item, count: 4, littleEndian: true)
            let key = try bytes(at: item + 8, count: Int(min(256, footer - item - 8)))
            guard let terminator = key.firstIndex(of: 0), terminator >= 2,
                  key[..<terminator].allSatisfy({ (0x20...0x7e).contains($0) }),
                  valueLength <= footer - item - 9 - UInt64(terminator) else {
                throw MetadataAudioContentError.unavailable
            }
            item += 9 + UInt64(terminator) + valueLength
        }
        guard item == footer else { throw MetadataAudioContentError.unavailable }
        if flags & 0x8000_0000 == 0 { return start }
        guard version == 2_000, start - lowerBound >= 32 else { throw MetadataAudioContentError.unavailable }
        let header = try bytes(at: start - 32, count: 32)
        guard header.prefix(20) == record.prefix(20),
              integer(header[20..<24], littleEndian: true) == flags | 0x2000_0000,
              header.suffix(8) == record.suffix(8) else { throw MetadataAudioContentError.unavailable }
        return start - 32
    }

    private mutating func lyricsTagStart(end: UInt64, lowerBound: UInt64) throws -> UInt64? {
        let marker = try bytes(at: end - 9, count: 9)
        let begin = Data("LYRICSBEGIN".utf8)
        if marker == Data("LYRICS200".utf8) {
            guard end - lowerBound >= 26 else { throw MetadataAudioContentError.unavailable }
            let field = try bytes(at: end - 15, count: 6)
            guard field.allSatisfy({ (48...57).contains($0) }),
                  let length = UInt64(String(decoding: field, as: UTF8.self)),
                  length >= 11, length <= end - 15 - lowerBound else {
                throw MetadataAudioContentError.unavailable
            }
            let start = end - 15 - length
            guard try bytes(at: start, count: 11) == begin else { throw MetadataAudioContentError.unavailable }
            var cursor = start + 11
            while cursor < end - 15 {
                guard end - 15 - cursor >= 8 else { throw MetadataAudioContentError.unavailable }
                let header = try bytes(at: cursor, count: 8)
                guard header.prefix(3).allSatisfy({ (65...90).contains($0) }),
                      header.suffix(5).allSatisfy({ (48...57).contains($0) }),
                      let fieldLength = UInt64(String(decoding: header.suffix(5), as: UTF8.self)),
                      fieldLength <= end - 15 - cursor - 8 else { throw MetadataAudioContentError.unavailable }
                cursor += 8 + fieldLength
            }
            return start
        }
        if marker == Data("LYRICSEND".utf8) {
            let length = min(5_111, end - 9 - lowerBound)
            let start = end - 9 - length
            let contents = try bytes(at: start, count: Int(length))
            guard let range = contents.range(of: begin),
                  contents.range(of: begin, in: range.upperBound..<contents.count) == nil else {
                throw MetadataAudioContentError.unavailable
            }
            return start + UInt64(range.lowerBound)
        }
        return nil
    }
}

private struct MPEGFrame {
    let version: UInt8
    let layer: UInt8
    let sampleRate: UInt64
    let mono: Bool
    let length: UInt64

    private static let mpeg1Rates: [[UInt64]] = [
        [32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448], // Layer I
        [32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384],
        [32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320],
    ]
    private static let lowRates: [[UInt64]] = [
        [32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256],
        [8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160],
    ]

    init(_ bytes: Data) throws {
        version = (bytes[1] >> 3) & 3
        layer = (bytes[1] >> 1) & 3
        let rateIndex = Int(bytes[2] >> 4)
        let sampleRateIndex = Int((bytes[2] >> 2) & 3)
        mono = bytes[3] >> 6 == 3
        guard bytes[0] == 0xff, bytes[1] & 0xe0 == 0xe0, version != 1, layer != 0,
              (1...14).contains(rateIndex), sampleRateIndex < 3, bytes[3] & 3 != 2 else {
            throw MetadataAudioContentError.unavailable
        }
        let divisor: UInt64 = version == 3 ? 1 : version == 2 ? 2 : 4
        sampleRate = [44_100, 48_000, 32_000][sampleRateIndex] / divisor
        let table = version == 3 ? Self.mpeg1Rates[3 - Int(layer)] : Self.lowRates[layer == 3 ? 0 : 1]
        let bitRate = table[rateIndex - 1] * 1_000
        let padding = UInt64((bytes[2] >> 1) & 1)
        let coefficient: UInt64 = layer == 3 ? 12 : layer == 1 && version != 3 ? 72 : 144
        length = (coefficient * bitRate / sampleRate + padding) * (layer == 3 ? 4 : 1)
        let crcLength = bytes[1] & 1 == 0 ? 2 : 0
        let sideInfoLength = layer == 1 ? (version == 3 ? (mono ? 17 : 32) : (mono ? 9 : 17)) : 0
        guard length > UInt64(4 + crcLength + sideInfoLength) else { throw MetadataAudioContentError.unavailable }
    }
}
