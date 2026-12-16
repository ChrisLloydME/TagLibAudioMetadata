import Foundation
import CryptoKit

extension AudioContentReader {
    mutating func flac(at start: UInt64) throws {
        var offset = start + 4
        let firstBlock = try bytes(at: offset, count: 4)
        guard firstBlock[0] & 0x7f == 0, integer(firstBlock[1..<4]) == 34 else {
            throw MetadataAudioContentError.unavailable
        }
        let info = try bytes(at: offset + 4, count: 34)
        let parameters = integer(info[10..<18])
        let sampleRate = parameters >> 44
        let channels = Int((parameters >> 41) & 7) + 1
        let depth = Int((parameters >> 36) & 31) + 1
        let declaredSamples = parameters & 0xf_ffff_ffff
        let minimumBlockSize = integer(info[0..<2])
        let maximumBlockSize = integer(info[2..<4])
        guard sampleRate > 0, depth >= 4, minimumBlockSize >= 16, maximumBlockSize >= minimumBlockSize else {
            throw MetadataAudioContentError.unavailable
        }
        offset += 38
        var last = firstBlock[0] & 0x80 != 0
        while !last {
            let header = try bytes(at: offset, count: 4)
            let kind = header[0] & 0x7f
            let length = integer(header[1..<4])
            offset += 4
            guard (1...6).contains(kind), length <= size - offset else { throw MetadataAudioContentError.unavailable }
            last = header[0] & 0x80 != 0
            offset += length
        }

        var frame = FLACBits(byte: offset, end: size)
        var total: UInt64 = 0
        var frameNumber: UInt64 = 0
        var variable: Bool?
        while frame.byte < size {
            if size - frame.byte == 128, try bytes(at: frame.byte, count: 3) == Data("TAG".utf8) { break }
            let frameStart = frame.byte
            let header = try bytes(at: frameStart, count: 4)
            let variableBlock = header[1] & 1 != 0
            let blockCode = Int(header[2] >> 4)
            let rateCode = header[2] & 15
            let assignment = Int(header[3] >> 4)
            let depthCode = Int((header[3] >> 1) & 7)
            guard header[0] == 0xff, header[1] & 0xfe == 0xf8, rateCode != 15,
                  assignment <= 10, header[3] & 1 == 0,
                  (assignment <= 7 ? assignment + 1 : 2) == channels,
                  depthCode == 0 || [0, 8, 12, 0, 16, 20, 24, 32][depthCode] == depth,
                  variable == nil || variable == variableBlock else { throw MetadataAudioContentError.unavailable }
            variable = variableBlock
            try frame.skip(32)
            let sequence = try frame.codedNumber(reader: &self)
            guard sequence == (variableBlock ? total : frameNumber) else { throw MetadataAudioContentError.unavailable }
            let blockSize: Int
            switch blockCode {
            case 0: throw MetadataAudioContentError.unavailable
            case 1: blockSize = 192
            case 2...5: blockSize = 576 << (blockCode - 2)
            case 6: blockSize = try frame.bits(8, reader: &self) + 1
            case 7: blockSize = try frame.bits(16, reader: &self) + 1
            default: blockSize = 256 << (blockCode - 8)
            }
            guard UInt64(blockSize) <= maximumBlockSize else { throw MetadataAudioContentError.unavailable }
            let frameRate: UInt64
            switch rateCode {
            case 0: frameRate = sampleRate
            case 12: frameRate = UInt64(try frame.bits(8, reader: &self)) * 1_000
            case 13: frameRate = UInt64(try frame.bits(16, reader: &self))
            case 14: frameRate = UInt64(try frame.bits(16, reader: &self)) * 10
            default: frameRate = Self.flacSampleRates[Int(rateCode)]
            }
            guard frameRate == sampleRate else { throw MetadataAudioContentError.unavailable }
            try frame.skip(8)
            let headerBytes = try bytes(at: frameStart, count: Int(frame.byte - frameStart))
            guard Self.flacHeaderCRC(headerBytes) == 0 else { throw MetadataAudioContentError.unavailable }
            for channel in 0..<channels {
                let side = assignment == 9 ? channel == 0 : assignment >= 8 && channel == 1
                try frame.subframe(samples: blockSize, depth: depth + (side ? 1 : 0), reader: &self)
            }
            if frame.bit != 0 {
                let padding = 8 - frame.bit
                guard try frame.bits(padding, reader: &self) == 0 else { throw MetadataAudioContentError.unavailable }
            }
            try frame.skip(16) // Preserve the footer bytes in the hash.
            let (nextTotal, overflow) = total.addingReportingOverflow(UInt64(blockSize))
            guard !overflow else { throw MetadataAudioContentError.unavailable }
            total = nextTotal
            frameNumber += 1
        }

        guard frame.bit == 0, frameNumber > 0,
              declaredSamples == 0 || declaredSamples == total else { throw MetadataAudioContentError.unavailable }
        hash.update(data: Data("fLaC".utf8))
        appendNumber(parameters >> 36) // Sample rate, channel count and bit depth.
        try appendRange(offset, frame.byte - offset, kind: Data("frames".utf8))
    }

    private static let flacSampleRates: [UInt64] = [
        0, 88_200, 176_400, 192_000, 8_000, 16_000, 22_050, 24_000, 32_000, 44_100, 48_000, 96_000,
    ]

    private static func flacHeaderCRC(_ bytes: Data) -> UInt8 {
        bytes.reduce(0) { crc, byte in
            var value = crc ^ byte
            for _ in 0..<8 { value = (value << 1) ^ (value & 0x80 != 0 ? 7 : 0) }
            return value
        }
    }
}

/// Walk the encoded FLAC grammar to locate frame boundaries without storing
/// samples or reconstructing residuals. A stored checksum never stands in for
/// encoded bytes, and changing CRC bytes also changes the identity.
private struct FLACBits {
    var byte: UInt64
    let end: UInt64
    var bit = 0

    mutating func skip(_ count: Int) throws {
        guard count >= 0 else { throw MetadataAudioContentError.unavailable }
        let position = bit + count
        let whole = UInt64(position / 8)
        let remainder = position % 8
        guard whole < end - byte || (whole == end - byte && remainder == 0) else {
            throw MetadataAudioContentError.unavailable
        }
        byte += whole
        bit = remainder
    }

    mutating func bits(_ count: Int, reader: inout AudioContentReader) throws -> Int {
        var value = 0
        var remaining = count
        while remaining > 0 {
            guard byte < end else { throw MetadataAudioContentError.unavailable }
            let take = min(8 - bit, remaining)
            let chunk = try reader.byte(at: byte) >> (8 - bit - take)
            value = (value << take) | Int(chunk & UInt8(truncatingIfNeeded: (1 << take) - 1))
            try skip(take)
            remaining -= take
        }
        return value
    }

    mutating func unary(maximum: Int, reader: inout AudioContentReader) throws -> Int {
        var zeros = 0
        while byte < end {
            let value = try reader.byte(at: byte) << bit
            let count = value.leadingZeroBitCount
            if count < 8 - bit {
                guard zeros + count <= maximum else { throw MetadataAudioContentError.unavailable }
                try skip(count + 1)
                return zeros + count
            }
            zeros += 8 - bit
            guard zeros <= maximum else { throw MetadataAudioContentError.unavailable }
            try skip(8 - bit)
        }
        throw MetadataAudioContentError.unavailable
    }

    mutating func codedNumber(reader: inout AudioContentReader) throws -> UInt64 {
        let first = UInt8(try bits(8, reader: &reader))
        if first < 128 { return UInt64(first) }
        let count = (~first).leadingZeroBitCount
        guard (2...7).contains(count) else { throw MetadataAudioContentError.unavailable }
        var value = UInt64(first & (0x7f >> count))
        for _ in 1..<count {
            let next = try bits(8, reader: &reader)
            guard next & 0xc0 == 0x80 else { throw MetadataAudioContentError.unavailable }
            value = (value << 6) | UInt64(next & 63)
        }
        guard value >= UInt64(1) << [0, 0, 7, 11, 16, 21, 26, 31][count] else {
            throw MetadataAudioContentError.unavailable
        }
        return value
    }

    mutating func subframe(samples: Int, depth: Int, reader: inout AudioContentReader) throws {
        let header = try bits(8, reader: &reader)
        guard header < 128 else { throw MetadataAudioContentError.unavailable }
        let wasted = header & 1 == 0 ? 0 : try unary(maximum: depth - 2, reader: &reader) + 1
        let width = depth - wasted
        guard width > 0 else { throw MetadataAudioContentError.unavailable }
        let type = header >> 1
        switch type {
        case 0: try skip(width)
        case 1: try skip(samples * width)
        case 8...12, 32...63:
            let order = type >= 32 ? type - 31 : type - 8
            guard order <= samples else { throw MetadataAudioContentError.unavailable }
            try skip(order * width)
            if type >= 32 {
                let precision = try bits(4, reader: &reader) + 1
                guard precision < 16 else { throw MetadataAudioContentError.unavailable }
                try skip(5 + precision * order)
            }
            try residual(samples: samples, order: order, reader: &reader)
        default: throw MetadataAudioContentError.unavailable
        }
    }

    private mutating func residual(samples: Int, order: Int, reader: inout AudioContentReader) throws {
        let method = try bits(2, reader: &reader)
        guard method <= 1 else { throw MetadataAudioContentError.unavailable }
        let partitions = 1 << (try bits(4, reader: &reader))
        let perPartition = samples / partitions
        guard samples % partitions == 0, perPartition >= order else { throw MetadataAudioContentError.unavailable }
        let parameterBits = 4 + method
        for partition in 0..<partitions {
            let count = perPartition - (partition == 0 ? order : 0)
            let parameter = try bits(parameterBits, reader: &reader)
            if parameter == (1 << parameterBits) - 1 {
                let width = try bits(5, reader: &reader)
                try skip(count * width)
            } else {
                for _ in 0..<count {
                    _ = try unary(maximum: Int(UInt32.max) >> parameter, reader: &reader)
                    try skip(parameter)
                }
            }
        }
    }
}
