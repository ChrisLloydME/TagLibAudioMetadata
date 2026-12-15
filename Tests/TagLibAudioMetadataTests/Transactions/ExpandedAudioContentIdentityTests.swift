import Foundation
import Testing
@testable import TagLibAudioMetadata

struct ExpandedAudioContentIdentityTests {
    enum Format: CaseIterable {
        case prefixedFLAC, mpeg, aac, alac, vorbis, opus

        var fixture: (ext: String, name: String) {
            switch self {
            case .prefixedFLAC: ("flac", "testAudioFile")
            case .mpeg: ("mp3", "testAudioFile")
            case .aac: ("m4a", "identity-faststart-aac")
            case .alac: ("m4a", "identity-faststart-alac")
            case .vorbis: ("ogg", "testAudioFile")
            case .opus: ("opus", "synthetic")
            }
        }

        func withFixture(_ body: (URL) throws -> Void) throws {
            try HardeningFixture.withCopy(fixture.ext, name: fixture.name) { url in
                if self == .prefixedFLAC {
                    let native = try Data(contentsOf: url)
                    let legacy = HardeningFixture.id3(HardeningFixture.frame(
                        "TIT2", Data([3]) + Data("Legacy ID3 title".utf8)
                    ))
                    try (legacy + native).write(to: url)
                }
                try body(url)
            }
        }
    }

    @Test(arguments: Format.allCases)
    func metadataEditsAndArtworkKeepIdentity(_ format: Format) throws {
        try format.withFixture { url in
            let original = try Data(contentsOf: url)
            let snapshot = try TagLibMetadataManager.readSnapshot(from: url, includingAudioContent: true)
            let identity = try #require(snapshot.audioContentIdentity)
            if format == .prefixedFLAC {
                let native = try HardeningFixture.url("flac", name: "testAudioFile")
                #expect(try readIdentity(native) == identity)
            }
            func check() throws {
                let current = try TagLibMetadataManager.readBasicSnapshot(from: url, includingAudioContent: true)
                #expect(current.audioContentIdentity == identity)
                #expect(current.fileVersion != snapshot.fileVersion)
            }
            try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.title: .text("Continuity title")]), to: url)
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).title == "Continuity title")
            try check()
            // Large enough to move fast-start MP4 sample offsets and span Ogg pages.
            let album = String(repeating: "Size-changing metadata ", count: 4_000) + "end"
            try TagLibMetadataManager.applyRawMetadataPatch(.init(valuesToSet: ["ALBUM": [album]]), to: url)
            #expect(try TagLibMetadataManager.readMetadataResult(from: url).album == album)
            try check()
            let grown = try Data(contentsOf: url)
            #expect(grown.count > original.count + 65_536)
            if format == .vorbis || format == .opus {
                #expect(try oggPages(in: grown).count > oggPages(in: original).count)
            }
            if format == .aac || format == .alac {
                let before = try ContractMP4Oracle.atoms(original, 0..<original.count).first { $0.type == "mdat" }
                let after = try ContractMP4Oracle.atoms(grown, 0..<grown.count).first { $0.type == "mdat" }
                #expect(try #require(after).payload.lowerBound > #require(before).payload.lowerBound)
            }

            let cover = try Data(contentsOf: HardeningFixture.url("jpg", name: "testCover"))
            // Insert a valid JPEG comment to make the replacement image bytes distinct.
            let changedCover = Data(cover.prefix(2)) + Data([0xff, 0xfe, 0, 5, 65, 66, 67]) + cover.dropFirst(2)
            for data in [cover, changedCover] {
                try TagLibMetadataManager.applyMetadataPatch(
                    .init(artwork: .replace([.init(mimeType: "image/jpeg", data: data)])), to: url
                )
                #expect(try TagLibMetadataManager.readStructuredMetadataResult(from: url).artwork.map(\.data) == [data])
                try check()
            }
            try TagLibMetadataManager.applyMetadataPatch(.init(artwork: .removeAll), to: url)
            #expect(try TagLibMetadataManager.readStructuredMetadataResult(from: url).artwork.isEmpty)
            try check()
        }
    }

    @Test(arguments: Format.allCases)
    func changedEncodedBytesChangeIdentity(_ format: Format) throws {
        try format.withFixture { url in
            let original = try #require(try readIdentity(url))
            var bytes = try Data(contentsOf: url)
            switch format {
            case .prefixedFLAC:
                let marker = try #require(bytes.range(of: Data("fLaC".utf8)))
                let native = try IndependentFLACProbe.read(Data(bytes[marker.lowerBound...]))
                let frame = bytes.count - native.audio.count
                // The fixture starts with an LPC frame. Byte 8 changes a
                // fixed-width warm-up sample, without changing any boundaries.
                #expect(bytes[frame..<(frame + 7)] == Data([0xff, 0xf8, 0x59, 0x88, 0, 0x8a, 0x4e]))
                bytes[frame + 8] ^= 1
            case .mpeg:
                // The FFmpeg fixture has an audio packet at byte 879 (418
                // bytes), of which the header and side information use 36.
                #expect(bytes[879] == 0xff)
                bytes[980] ^= 1
            case .aac, .alac:
                let atoms = try ContractMP4Oracle.atoms(bytes, 0..<bytes.count)
                let media = try #require(atoms.first { $0.type == "mdat" })
                bytes[media.payload.lowerBound + 50] ^= 1
            case .vorbis, .opus:
                let page = try #require(try oggPages(in: bytes).last)
                bytes[page.upperBound - 1] ^= 1
                replaceOggChecksum(in: &bytes, page: page)
            }
            try bytes.write(to: url)
            #expect(try #require(try readIdentity(url)) != original)
        }
    }

    @Test(arguments: Format.allCases)
    func truncatedOrMalformedIdentityIsUnavailable(_ format: Format) throws {
        try format.withFixture { url in
            let original = try Data(contentsOf: url)
            try original.dropLast().write(to: url)
            #expect(try readIdentity(url) == nil)
            var malformed = original
            switch format {
            case .prefixedFLAC, .mpeg:
                // A nonsynchsafe ID3 header cannot authorize skipping bytes.
                malformed[6] = 0x80
            case .aac, .alac:
                let offsets = try #require(malformed.range(of: Data("stco".utf8)))
                malformed.replaceSubrange((offsets.upperBound + 8)..<(offsets.upperBound + 12),
                                          with: [0, 0, 0, 8])
            case .vorbis, .opus:
                // Same boundary mutation as above, without correcting the CRC.
                malformed[malformed.count - 1] ^= 1
            }
            try malformed.write(to: url)
            #expect(try readIdentity(url) == nil)
        }
    }

    @Test(arguments: [Format.vorbis, .opus])
    func chainedOggIsUnavailable(_ format: Format) throws {
        try format.withFixture { url in
            let bytes = try Data(contentsOf: url)
            try (bytes + bytes).write(to: url)
            #expect(try readIdentity(url) == nil)
        }
    }

    @Test func mpegTrailingTagBoundariesAndMultipleLeadingTags() throws {
        try Format.mpeg.withFixture { url in
            let original = try Data(contentsOf: url)
            let identity = try #require(try readIdentity(url))
            let field = Data("LYR00004Test".utf8)
            let lyrics = Data("LYRICSBEGIN".utf8) + field + Data("000023LYRICS200".utf8)
            let oldLyrics = Data("LYRICSBEGINTestLYRICSEND".utf8)
            let id3v1 = Data("TAG".utf8) + Data(repeating: 0, count: 125)
            let apeItem = Data([4, 0, 0, 0, 0, 0, 0, 0]) + Data("Title\0Test".utf8)
            let apeFooter = Data("APETAGEX".utf8) + HardeningFixture.number(2_000, bytes: 4, little: true)
                + HardeningFixture.number(UInt64(apeItem.count + 32), bytes: 4, little: true)
                + Data([1, 0, 0, 0]) + Data(repeating: 0, count: 12)
            for trailer in [apeItem + apeFooter + lyrics + id3v1, oldLyrics + id3v1] {
                let prefix = HardeningFixture.id3(HardeningFixture.frame("TIT2", Data([3, 88])))
                try (prefix + original + trailer).write(to: url)
                #expect(try readIdentity(url) == identity)
            }
        }
    }

    @Test func mp4RejectsMultipleTracksAndFragments() throws {
        try HardeningFixture.withCopy("m4a", name: "testAudioFile") { url in
            let data = try Data(contentsOf: url)
            let movie = try #require(try ContractMP4Oracle.atoms(data, 0..<data.count).first { $0.type == "moov" })
            let track = try #require(try ContractMP4Oracle.atoms(data, movie.payload).first { $0.type == "trak" })
            var twice = data
            twice.insert(contentsOf: data[track.range], at: movie.range.upperBound)
            twice.replaceSubrange(movie.range.lowerBound..<(movie.range.lowerBound + 4),
                                  with: HardeningFixture.number(UInt64(movie.range.count + track.range.count), bytes: 4))
            try twice.write(to: url)
            #expect(try readIdentity(url) == nil)
            try (data + Data([0, 0, 0, 8]) + Data("moof".utf8)).write(to: url)
            #expect(try readIdentity(url) == nil)
        }
    }

    @Test func mp4Co64AndUnreferencedMediaBytesKeepIdentity() throws {
        try HardeningFixture.withCopy("m4a", name: "testAudioFile") { url in
            let baseline = try #require(try readIdentity(url))
            var data = try Data(contentsOf: url)
            let top = try ContractMP4Oracle.atoms(data, 0..<data.count)
            let media = try #require(top.first { $0.type == "mdat" })
            var parent = 0..<data.count
            var ancestors: [ContractMP4Oracle.Atom] = []
            for type in ["moov", "trak", "mdia", "minf", "stbl", "stco"] {
                let box = try #require(try ContractMP4Oracle.atoms(data, parent).first { $0.type == type })
                ancestors.append(box)
                parent = box.payload
            }
            let table = try #require(ancestors.last)
            #expect(table.payload.count == 12)
            let oldOffset = try HardeningFixture.integer(data, table.payload.lowerBound + 8, 4)
            for box in ancestors {
                let start = box.range.lowerBound
                data.replaceSubrange(start..<(start + 4), with: HardeningFixture.number(UInt64(box.range.count + 4), bytes: 4))
            }
            data.replaceSubrange((table.range.lowerBound + 4)..<table.payload.lowerBound, with: Data("co64".utf8))
            data.replaceSubrange((table.payload.lowerBound + 8)..<table.payload.upperBound,
                                 with: HardeningFixture.number(UInt64(oldOffset), bytes: 8))
            // Extra bytes in mdat between the end of the last sample and moov.
            let unused = Data(repeating: 0x5a, count: 23)
            data.insert(contentsOf: unused, at: media.payload.upperBound)
            let mediaHeader = media.range.lowerBound
            data.replaceSubrange(mediaHeader..<(mediaHeader + 4),
                                 with: HardeningFixture.number(UInt64(media.range.count + unused.count), bytes: 4))
            try data.write(to: url)
            #expect(try readIdentity(url) == baseline)
        }
    }

    @Test func relocatingMP4MovieBeforeMediaKeepsIdentity() throws {
        try HardeningFixture.withCopy("m4a", name: "testAudioFile") { url in
            let baseline = try #require(try readIdentity(url))
            let bytes = try Data(contentsOf: url)
            let atoms = try ContractMP4Oracle.atoms(bytes, 0..<bytes.count)
            let movie = try #require(atoms.last)
            let brand = try #require(atoms.first)
            #expect(movie.type == "moov")
            #expect(brand.type == "ftyp")
            var relocated = Data(bytes[movie.range])
            let offsets = try #require(relocated.range(of: Data("stco".utf8)))
            #expect(try HardeningFixture.integer(relocated, offsets.upperBound + 4, 4) == 1)
            let offset = offsets.upperBound + 8
            let before = try HardeningFixture.integer(relocated, offset, 4)
            relocated.replaceSubrange(offset..<(offset + 4),
                                      with: HardeningFixture.number(UInt64(before + movie.range.count), bytes: 4))
            try (bytes[brand.range] + relocated + bytes[brand.range.upperBound..<movie.range.lowerBound]).write(to: url)
            #expect(try readIdentity(url) == baseline)
        }
    }

    private func readIdentity(_ url: URL) throws -> MetadataAudioContentIdentity? {
        try TagLibMetadataManager.audioContentIdentity(at: url, version: TagLibMetadataManager.fileVersion(at: url))
    }

    private func oggPages(in bytes: Data) throws -> [Range<Int>] {
        var result: [Range<Int>] = []
        var offset = 0
        while offset < bytes.count {
            guard bytes.count - offset >= 27 else { throw HardeningFixture.Invalid.container }
            let lacing = Int(bytes[offset + 26])
            let payload = offset + 27 + lacing
            guard payload <= bytes.count else { throw HardeningFixture.Invalid.container }
            let end = payload + bytes[(offset + 27)..<payload].reduce(0) { $0 + Int($1) }
            guard end <= bytes.count else { throw HardeningFixture.Invalid.container }
            result.append(offset..<end)
            offset = end
        }
        return result
    }

    private func replaceOggChecksum(in bytes: inout Data, page: Range<Int>) {
        let checksum = (page.lowerBound + 22)..<(page.lowerBound + 26)
        bytes.replaceSubrange(checksum, with: [0, 0, 0, 0])
        var crc: UInt32 = 0
        for byte in bytes[page] {
            crc ^= UInt32(byte) << 24
            for _ in 0..<8 { crc = (crc << 1) ^ (crc >> 31 == 1 ? 0x04c1_1db7 : 0) }
        }
        bytes.replaceSubrange(checksum, with: HardeningFixture.number(UInt64(crc), bytes: 4, little: true))
    }
}
