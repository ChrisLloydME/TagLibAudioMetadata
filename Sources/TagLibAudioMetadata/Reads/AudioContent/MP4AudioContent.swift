import Foundation
import CryptoKit

extension AudioContentReader {
    private struct Box {
        let type: String
        let start: UInt64
        let payload: Range<UInt64>
    }

    private struct Table {
        let start: UInt64
        let count: UInt64
    }

    mutating func mp4() throws {
        let top = try boxes(in: 0..<size, selecting: ["ftyp", "moov", "mdat", "moof", "mfra"])
        guard let brand = top["ftyp"], brand.payload.count >= 8, brand.payload.count % 4 == 0,
              let movie = top["moov"], let media = top["mdat"], !media.payload.isEmpty,
              top["moof"] == nil, top["mfra"] == nil else { throw MetadataAudioContentError.unavailable }
        let movieBoxes = try boxes(in: movie.payload, selecting: ["trak", "mvhd", "mvex"])
        guard let track = movieBoxes["trak"], let movieHeader = movieBoxes["mvhd"], movieBoxes["mvex"] == nil else {
            throw MetadataAudioContentError.unavailable
        }
        let trackBoxes = try boxes(in: track.payload, selecting: ["mdia", "edts"])
        let mediaBoxes = try boxes(in: try requireBox("mdia", in: trackBoxes).payload,
                                   selecting: ["hdlr", "minf", "mdhd"])
        let handler = try requireBox("hdlr", in: mediaBoxes).payload
        guard handler.count >= 24, try number(at: handler.lowerBound, count: 4) == 0,
              try bytes(at: handler.lowerBound + 8, count: 4) == Data("soun".utf8) else {
            throw MetadataAudioContentError.unavailable
        }
        let info = try boxes(in: try requireBox("minf", in: mediaBoxes).payload, selecting: ["stbl", "dinf"])
        try verifyLocalDataReference(in: try requireBox("dinf", in: info))
        let sampleBoxes = try boxes(in: try requireBox("stbl", in: info).payload, selecting: [
            "stsd", "stts", "ctts", "stsz", "stz2", "stsc", "stco", "co64",
            "senc", "saiz", "saio", "sgpd", "sbgp",
        ])
        guard sampleBoxes["stz2"] == nil, sampleBoxes["senc"] == nil, sampleBoxes["saiz"] == nil,
              sampleBoxes["saio"] == nil, (sampleBoxes["stco"] != nil) != (sampleBoxes["co64"] != nil) else {
            throw MetadataAudioContentError.unavailable
        }
        hash.update(data: Data("mp4".utf8))
        let movieTimeScale = try timescale(in: movieHeader)
        let mediaTimeScale = try timescale(in: requireBox("mdhd", in: mediaBoxes))
        appendNumber(movieTimeScale)
        appendNumber(mediaTimeScale)
        if let edits = trackBoxes["edts"] {
            let children = try boxes(in: edits.payload, selecting: ["elst"])
            let list = try requireBox("elst", in: children)
            let version = try fullBoxVersion(list, max: 1)
            _ = try table(list, stride: version == 0 ? 12 : 20, maximumVersion: 1)
            try appendRange(list.payload.lowerBound, UInt64(list.payload.count), kind: Data("elst".utf8))
        }

        try hashSampleDescription(try requireBox("stsd", in: sampleBoxes))
        let sizes = try requireBox("stsz", in: sampleBoxes).payload
        guard sizes.count >= 12, try number(at: sizes.lowerBound, count: 4) == 0 else {
            throw MetadataAudioContentError.unavailable
        }
        let fixedSize = try number(at: sizes.lowerBound + 4, count: 4)
        let sampleCount = try number(at: sizes.lowerBound + 8, count: 4)
        guard sampleCount > 0, sampleCount <= UInt64(media.payload.count),
              UInt64(sizes.count) == 12 + (fixedSize == 0 ? sampleCount * 4 : 0) else {
            throw MetadataAudioContentError.unavailable
        }
        try hashTiming(try requireBox("stts", in: sampleBoxes), sampleCount: sampleCount)
        if let composition = sampleBoxes["ctts"] {
            try hashTiming(composition, sampleCount: sampleCount)
        }
        if sampleBoxes["sgpd"] != nil || sampleBoxes["sbgp"] != nil {
            try hashRollRecovery(try requireBox("sgpd", in: sampleBoxes),
                                 mapping: try requireBox("sbgp", in: sampleBoxes), sampleCount: sampleCount)
        }

        let offsetWidth = sampleBoxes["stco"] == nil ? 8 : 4
        let chunks = try table(try requireBox(offsetWidth == 4 ? "stco" : "co64", in: sampleBoxes), stride: offsetWidth)
        let mapping = try table(try requireBox("stsc", in: sampleBoxes), stride: 12)
        guard chunks.count <= sampleCount, mapping.count <= chunks.count else {
            throw MetadataAudioContentError.unavailable
        }
        try hashSamples(media: media.payload, chunks: chunks, offsetWidth: offsetWidth,
                        mapping: mapping, sizes: sizes.lowerBound + 12, fixedSize: fixedSize, sampleCount: sampleCount)
    }

    private mutating func hashSamples(
        media: Range<UInt64>, chunks: Table, offsetWidth: Int, mapping: Table,
        sizes: UInt64, fixedSize: UInt64, sampleCount: UInt64
    ) throws {
        var sample: UInt64 = 0
        var previousEnd = media.lowerBound
        var firstChunk = try number(at: mapping.start, count: 4)
        guard firstChunk == 1 else { throw MetadataAudioContentError.unavailable }
        for run in 0..<mapping.count {
            let entry = mapping.start + run * 12
            let nextChunk: UInt64
            if run + 1 == mapping.count {
                nextChunk = chunks.count + 1
            } else {
                nextChunk = try number(at: entry + 12, count: 4)
                guard nextChunk <= chunks.count else { throw MetadataAudioContentError.unavailable }
            }
            let samplesInChunk = try number(at: entry + 4, count: 4)
            guard nextChunk > firstChunk, samplesInChunk > 0,
                  nextChunk - firstChunk <= (sampleCount - sample) / samplesInChunk,
                  try number(at: entry + 8, count: 4) == 1 else {
                throw MetadataAudioContentError.unavailable
            }
            for chunk in firstChunk..<nextChunk {
                var position = try number(at: chunks.start + (chunk - 1) * UInt64(offsetWidth), count: offsetWidth)
                guard position >= previousEnd, position < media.upperBound else {
                    throw MetadataAudioContentError.unavailable
                }
                for _ in 0..<samplesInChunk {
                    let length = fixedSize == 0 ? try number(at: sizes + sample * 4, count: 4) : fixedSize
                    guard length > 0, length <= media.upperBound - position else {
                        throw MetadataAudioContentError.unavailable
                    }
                    try appendRange(position, length, kind: Data())
                    position += length
                    sample += 1
                }
                previousEnd = position
            }
            firstChunk = nextChunk
        }
        guard sample == sampleCount else { throw MetadataAudioContentError.unavailable }
    }

    private mutating func hashSampleDescription(_ box: Box) throws {
        guard box.payload.count >= 16, try fullBoxVersion(box, max: 0) == 0,
              try number(at: box.payload.lowerBound + 4, count: 4) == 1 else {
            throw MetadataAudioContentError.unavailable
        }
        let entries = try boxes(in: (box.payload.lowerBound + 8)..<box.payload.upperBound, selecting: ["mp4a", "alac"])
        guard entries.count == 1, let entry = entries.values.first,
              entry.start == box.payload.lowerBound + 8, entry.payload.upperBound == box.payload.upperBound,
              entry.payload.count > 28,
              try number(at: entry.payload.lowerBound + 6, count: 2) == 1,
              try number(at: entry.payload.lowerBound + 8, count: 2) == 0 else {
            throw MetadataAudioContentError.unavailable
        }
        let children = try boxes(in: (entry.payload.lowerBound + 28)..<entry.payload.upperBound,
                                 selecting: ["esds", "alac", "chan"], ignoring: ["btrt", "free", "skip"])
        let configuration = try requireBox(entry.type == "mp4a" ? "esds" : "alac", in: children)
        guard configuration.payload.count >= (entry.type == "alac" ? 28 : 8),
              children[entry.type == "mp4a" ? "alac" : "esds"] == nil,
              try fullBoxVersion(configuration, max: 0) == 0 else { throw MetadataAudioContentError.unavailable }
        try appendRange(entry.payload.lowerBound, 28, kind: Data(entry.type.utf8))
        try appendRange(configuration.payload.lowerBound, UInt64(configuration.payload.count), kind: Data(configuration.type.utf8))
        if let layout = children["chan"] {
            guard layout.payload.count >= 16, try fullBoxVersion(layout, max: 0) == 0 else {
                throw MetadataAudioContentError.unavailable
            }
            try appendRange(layout.payload.lowerBound, UInt64(layout.payload.count), kind: Data("chan".utf8))
        }
    }

    private mutating func hashRollRecovery(_ descriptions: Box, mapping: Box, sampleCount: UInt64) throws {
        let start = descriptions.payload.lowerBound
        let map = mapping.payload.lowerBound
        let expectedGroup = Data("roll".utf8)
        guard descriptions.payload.count >= 16, mapping.payload.count >= 12,
              try fullBoxVersion(descriptions, max: 1) == 1, try fullBoxVersion(mapping, max: 0) == 0,
              try bytes(at: start + 4, count: 4) == expectedGroup, try bytes(at: map + 4, count: 4) == expectedGroup,
              try number(at: start + 8, count: 4) == 2 else { throw MetadataAudioContentError.unavailable }
        let descriptionCount = try number(at: start + 12, count: 4)
        let runCount = try number(at: map + 8, count: 4)
        guard UInt64(descriptions.payload.count) == 16 + 2 * descriptionCount,
              UInt64(mapping.payload.count) == 12 + 8 * runCount else { throw MetadataAudioContentError.unavailable }
        var remaining = sampleCount
        for run in 0..<runCount {
            let entry = map + 12 + 8 * run
            let count = try number(at: entry, count: 4)
            let description = try number(at: entry + 4, count: 4)
            guard count > 0, count <= remaining, description <= descriptionCount else {
                throw MetadataAudioContentError.unavailable
            }
            remaining -= count
        }
        guard remaining == 0 else { throw MetadataAudioContentError.unavailable }
        try appendRange(start, UInt64(descriptions.payload.count), kind: Data("sgpd".utf8))
        try appendRange(map, UInt64(mapping.payload.count), kind: Data("sbgp".utf8))
    }

    private mutating func verifyLocalDataReference(in information: Box) throws {
        let references = try boxes(in: information.payload, selecting: ["dref"])
        let data = try requireBox("dref", in: references)
        guard data.payload.count == 20, try fullBoxVersion(data, max: 0) == 0,
              try number(at: data.payload.lowerBound + 4, count: 4) == 1 else {
            throw MetadataAudioContentError.unavailable
        }
        let urls = try boxes(in: (data.payload.lowerBound + 8)..<data.payload.upperBound, selecting: ["url "])
        let url = try requireBox("url ", in: urls)
        guard url.payload.count == 4, try number(at: url.payload.lowerBound, count: 4) == 1 else {
            throw MetadataAudioContentError.unavailable
        }
    }

    private mutating func timescale(in box: Box) throws -> UInt64 {
        let version = try fullBoxVersion(box, max: 1)
        let offset: UInt64 = version == 0 ? 12 : 20
        guard UInt64(box.payload.count) >= offset + 4 else { throw MetadataAudioContentError.unavailable }
        let value = try number(at: box.payload.lowerBound + offset, count: 4)
        guard value > 0 else { throw MetadataAudioContentError.unavailable }
        return value
    }

    private mutating func hashTiming(_ box: Box, sampleCount: UInt64) throws {
        let entries = try table(box, stride: 8, maximumVersion: box.type == "ctts" ? 1 : 0)
        var remaining = sampleCount
        for index in 0..<entries.count {
            let count = try number(at: entries.start + index * 8, count: 4)
            guard count > 0, count <= remaining else { throw MetadataAudioContentError.unavailable }
            remaining -= count
        }
        guard remaining == 0 else { throw MetadataAudioContentError.unavailable }
        try appendRange(box.payload.lowerBound, UInt64(box.payload.count), kind: Data(box.type.utf8))
    }

    private mutating func fullBoxVersion(_ box: Box, max: UInt64) throws -> UInt64 {
        guard box.payload.count >= 4 else { throw MetadataAudioContentError.unavailable }
        let field = try number(at: box.payload.lowerBound, count: 4)
        guard field & 0xff_ffff == 0, field >> 24 <= max else { throw MetadataAudioContentError.unavailable }
        return field >> 24
    }

    private mutating func table(_ box: Box, stride: Int, maximumVersion: UInt64 = 0) throws -> Table {
        guard box.payload.count >= 8 else { throw MetadataAudioContentError.unavailable }
        _ = try fullBoxVersion(box, max: maximumVersion)
        let count = try number(at: box.payload.lowerBound + 4, count: 4)
        guard count > 0, UInt64(box.payload.count) == 8 + count * UInt64(stride) else {
            throw MetadataAudioContentError.unavailable
        }
        return Table(start: box.payload.lowerBound + 8, count: count)
    }

    private func requireBox(_ type: String, in boxes: [String: Box]) throws -> Box {
        guard let box = boxes[type] else { throw MetadataAudioContentError.unavailable }
        return box
    }

    /// Store only the requested box types. Table entries are walked separately,
    /// so neither atom count nor sample count grows the resident data.
    private mutating func boxes(
        in parent: Range<UInt64>, selecting types: Set<String>, ignoring allowedOtherTypes: Set<String>? = nil
    ) throws -> [String: Box] {
        var result: [String: Box] = [:]
        var offset = parent.lowerBound
        while offset < parent.upperBound {
            let available = parent.upperBound - offset
            guard available >= 8 else { throw MetadataAudioContentError.unavailable }
            let header = try bytes(at: offset, count: 8)
            let type = String(decoding: header[4..<8], as: UTF8.self)
            let shortSize = integer(header[0..<4])
            let headerLength: UInt64 = shortSize == 1 ? 16 : 8
            guard available >= headerLength else { throw MetadataAudioContentError.unavailable }
            let length: UInt64
            switch shortSize {
            case 0:
                guard parent == 0..<size else { throw MetadataAudioContentError.unavailable }
                length = available
            case 1: length = try number(at: offset + 8, count: 8)
            default: length = shortSize
            }
            guard length >= headerLength, length <= available else { throw MetadataAudioContentError.unavailable }
            if types.contains(type) {
                guard result[type] == nil else { throw MetadataAudioContentError.unavailable }
                result[type] = Box(type: type, start: offset, payload: (offset + headerLength)..<(offset + length))
            } else if let allowedOtherTypes, !allowedOtherTypes.contains(type) {
                throw MetadataAudioContentError.unavailable
            }
            offset += length
        }
        return result
    }
}
