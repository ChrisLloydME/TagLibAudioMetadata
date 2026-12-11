import Foundation

/// XM has no comment field. TagLib stores the lines in instrument names,
/// followed by sample names. Each concrete header determines its slot width.
enum XMCommentSlots {
    nonisolated static func projectedComment(_ text: String, at url: URL) throws -> String {
        let file = try FileHandle(forReadingFrom: url)
        defer { try? file.close() }
        let end = try file.seekToEnd()
        let invalidLayout = TagLibManagerError.unsupportedWritePolicy("Unable to determine the XM comment slots.")
        func read(_ offset: UInt64, _ count: Int) throws -> Data {
            guard offset <= end, UInt64(count) <= end - offset else { throw invalidLayout }
            try file.seek(toOffset: offset)
            guard let bytes = try file.read(upToCount: count), bytes.count == count else { throw invalidLayout }
            return bytes
        }
        func number(_ bytes: Data, _ offset: Int, _ count: Int) -> UInt64 {
            bytes[offset..<(offset + count)].reversed().reduce(0) { ($0 << 8) | UInt64($1) }
        }
        let header = try read(0, 74)
        guard header.prefix(17) == Data("Extended Module: ".utf8)
            || header.prefix(17) == Data(repeating: 0, count: 17) else { throw invalidLayout }
        var position = 60 + number(header, 60, 4)
        guard position <= end else { throw invalidLayout }

        for _ in 0..<number(header, 70, 2) {
            let pattern = try read(position, 9)
            let width = number(pattern, 0, 4)
            guard width >= 9 else { throw invalidLayout }
            position += width + number(pattern, 7, 2)
            guard position <= end else { throw invalidLayout }
        }

        var instruments: [UInt64] = []
        var samples: [UInt64] = []
        for _ in 0..<number(header, 72, 2) {
            let width = number(try read(position, 4), 0, 4)
            guard width >= 4, width <= end - position else { throw invalidLayout }
            instruments.append(min(22, width - 4))
            let instrument = try read(position, Int(min(width, 33)))
            let count = width >= 29 ? number(instrument, 27, 2) : 0
            position += width
            guard count > 0 else { continue }
            guard width >= 33 else { throw invalidLayout }
            let sampleWidth = number(instrument, 29, 4)
            var audioBytes: UInt64 = 0
            for _ in 0..<count {
                guard sampleWidth <= end - position else { throw invalidLayout }
                let sample = try read(position, Int(min(sampleWidth, 4)))
                let length = sampleWidth >= 4 ? number(sample, 0, 4) : 0
                guard sampleWidth > 4 || length == 0 else { throw invalidLayout }
                audioBytes += length
                samples.append(sampleWidth > 18 ? min(22, sampleWidth - 18) : 0)
                position += sampleWidth
            }
            guard audioBytes <= end - position else { throw invalidLayout }
            position += audioBytes
        }

        let lines = text.isEmpty ? [] : text.components(separatedBy: "\n")
        // TagLib does not consume a line for a sample without a name slot.
        // A comment that reaches this gap cannot guarantee line placement.
        let writable = instruments + samples.prefix { $0 > 0 }
        guard lines.count <= writable.count else {
            throw TagLibManagerError.unsupportedWritePolicy("The XM comment has more lines than its writable name slots.")
        }
        for (line, width) in zip(lines, writable) {
            let scalars = line.unicodeScalars
            // The reader interprets byte FF as a space.
            guard scalars.count <= width, scalars.allSatisfy({ (1...254).contains($0.value) }) else {
                throw TagLibManagerError.unsupportedWritePolicy("An XM comment line exceeds its name slot or cannot round-trip as Latin-1.")
            }
        }
        // The read projection includes every unused slot as an empty line.
        // Leave the stored line content intact and verify the exact padding.
        let slotCount = instruments.count + samples.count
        return text + String(repeating: "\n", count: max(0, slotCount - max(1, lines.count)))
    }
}
