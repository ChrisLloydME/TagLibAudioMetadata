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
                #expect(try IndependentOggProbe.pages(in: grown).count > IndependentOggProbe.pages(in: original).count)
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
                let page = try #require(try IndependentOggProbe.pages(in: bytes).last)
                bytes[page.upperBound - 1] ^= 1
                IndependentOggProbe.replaceChecksum(in: &bytes, page: page)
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

    @Test(arguments: [Format.vorbis, .opus])
    func multiplexedOggIsUnavailable(_ format: Format) throws {
        try format.withFixture { url in
            let original = try Data(contentsOf: url)
            let identity = try #require(try readIdentity(url))
            let pages = try IndependentOggProbe.pages(in: original)
            try #require(pages.count > 1)
            var secondStream = original
            var multiplexed = Data()
            for page in pages {
                // Give the second stream a distinct serial and keep the CRCs valid.
                secondStream[page.lowerBound + 14] ^= 1
                IndependentOggProbe.replaceChecksum(in: &secondStream, page: page)
                multiplexed += original[page]
                multiplexed += secondStream[page]
            }
            try secondStream.write(to: url)
            #expect(try readIdentity(url) == identity)
            try multiplexed.write(to: url)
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
            let apeRecord = Data("APETAGEX".utf8) + HardeningFixture.number(2_000, bytes: 4, little: true)
                + HardeningFixture.number(UInt64(apeItem.count + 32), bytes: 4, little: true)
                + Data([1, 0, 0, 0])
            func apeRecordWithFlags(_ flags: UInt64) -> Data {
                apeRecord + HardeningFixture.number(flags, bytes: 4, little: true) + Data(repeating: 0, count: 8)
            }
            let prefix = HardeningFixture.id3(HardeningFixture.frame("TIT2", Data([3, 88])))
            var withFooter = prefix
            withFooter[5] = 0x10
            withFooter += Data("3DI".utf8) + withFooter[3..<10]
            let apeWithHeader = apeRecordWithFlags(0xa000_0000) + apeItem + apeRecordWithFlags(0x8000_0000)
            for (prefix, trailer) in [
                (prefix, apeItem + apeRecordWithFlags(0) + lyrics + id3v1),
                (prefix, oldLyrics + id3v1),
                (withFooter, apeWithHeader + lyrics + id3v1),
            ] {
                try (prefix + original + trailer).write(to: url)
                #expect(try readIdentity(url) == identity)
            }
            var brokenFooter = withFooter
            brokenFooter[withFooter.count - 5] = 0
            try (brokenFooter + original).write(to: url)
            #expect(try readIdentity(url) == nil)
            let badAPEHeader = apeRecordWithFlags(0x8000_0000) + apeItem + apeRecordWithFlags(0x8000_0000)
            try (original + badAPEHeader).write(to: url)
            #expect(try readIdentity(url) == nil)
        }
    }

    @Test func mp4RejectsMultipleTracksAndFragments() throws {
        try HardeningFixture.withCopy("m4a", name: "testAudioFile") { url in
            let data = try Data(contentsOf: url)
            _ = try #require(try readIdentity(url))
            let movie = try #require(try ContractMP4Oracle.atoms(data, 0..<data.count).first { $0.type == "moov" })
            let track = try #require(try ContractMP4Oracle.atoms(data, movie.payload).first { $0.type == "trak" })
            for child in [Data(data[track.range]), mp4Box("mvex")] {
                try addingMP4Child(child, to: [movie], in: data).write(to: url)
                #expect(try readIdentity(url) == nil)
            }
            try (data + mp4Box("moof")).write(to: url)
            #expect(try readIdentity(url) == nil)
        }
    }

    @Test func mp4RejectsCompactSampleSizesAndNonAudioHandlers() throws {
        try HardeningFixture.withCopy("m4a", name: "testAudioFile") { url in
            let data = try Data(contentsOf: url)
            _ = try #require(try readIdentity(url))
            var ancestors: [ContractMP4Oracle.Atom] = []
            for type in ["moov", "trak", "mdia", "minf", "stbl"] {
                let children = try ContractMP4Oracle.atoms(data, ancestors.last?.payload ?? 0..<data.count)
                ancestors.append(try #require(children.first { $0.type == type }))
            }
            let media = ancestors[2]
            let handler = try #require(try ContractMP4Oracle.atoms(data, media.payload).first { $0.type == "hdlr" })
            let kind = (handler.payload.lowerBound + 8)..<(handler.payload.lowerBound + 12)
            try #require(data[kind] == Data("soun".utf8))
            var video = data
            video.replaceSubrange(kind, with: Data("vide".utf8))
            try video.write(to: url)
            #expect(try readIdentity(url) == nil)

            let table = ancestors[4]
            let stsz = try #require(try ContractMP4Oracle.atoms(data, table.payload).first { $0.type == "stsz" })
            let start = stsz.payload.lowerBound
            let fixedSize = try HardeningFixture.integer(data, start + 4, 4)
            let sampleCount = try HardeningFixture.integer(data, start + 8, 4)
            var compact = Data([0, 0, 0, 0, 0, 0, 0, 16]) + HardeningFixture.number(UInt64(sampleCount), bytes: 4)
            for index in 0..<sampleCount {
                let size = fixedSize == 0 ? try HardeningFixture.integer(data, start + 12 + index * 4, 4) : fixedSize
                try #require(size <= UInt16.max)
                compact += HardeningFixture.number(UInt64(size), bytes: 2)
            }
            // Retain the usable stsz to exercise the explicit rejection of stz2.
            try addingMP4Child(mp4Box("stz2", compact), to: ancestors, in: data).write(to: url)
            #expect(try readIdentity(url) == nil)
        }
    }

    private func mp4Box(_ type: String, _ payload: Data = Data()) -> Data {
        HardeningFixture.number(UInt64(payload.count + 8), bytes: 4) + Data(type.utf8) + payload
    }

    private func addingMP4Child(_ child: Data, to ancestors: [ContractMP4Oracle.Atom], in data: Data) throws -> Data {
        var modified = data
        let parent = try #require(ancestors.last)
        modified.insert(contentsOf: child, at: parent.payload.upperBound)
        for box in ancestors {
            let start = box.range.lowerBound
            modified.replaceSubrange(start..<(start + 4),
                                     with: HardeningFixture.number(UInt64(box.range.count + child.count), bytes: 4))
        }
        return modified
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
}
