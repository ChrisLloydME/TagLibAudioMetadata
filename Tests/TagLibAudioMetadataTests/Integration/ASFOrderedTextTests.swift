import Foundation
import Testing
import CTagLibBridge
@testable import TagLibAudioMetadata

struct ASFOrderedTextTests {
    private final class StageFlag: @unchecked Sendable {
        var staged = false
    }

    @Test(arguments: [false, true])
    func typedAndRawArraysKeepNativeOrderAndDuplicates(extensionFirst: Bool) throws {
        try ContractFixture.withCopy("wma") { url in
            let kept = IndependentASF.Attribute(name: "TEST_UNRELATED", type: 0, language: 2, stream: 3,
                                                value: IndependentASF.text("Qualified"))
            try IndependentASF.seed([kept], at: url)
            var state = try IndependentASF.headerState(Data(contentsOf: url))
            let extended = try #require(state.children.firstIndex { $0.id == IndependentASF.extended })
            let headerExtension = try #require(state.children.firstIndex { $0.id == IndependentASF.extensionID })
            if (headerExtension < extended) != extensionFirst {
                state.children.swapAt(extended, headerExtension)
                let original = try Data(contentsOf: url)
                let header = Data(original.prefix(30))
                try (header + state.children.reduce(into: Data()) { $0 += $1.bytes } + state.tail).write(to: url)
            }
            let values = ["first", "first", "last", "middle"]
            let owners: [(MetadataFieldKey, String)] = [
                (.artists, "WM/ARTISTS"), (.genre, "WM/Genre"), (.albumArtist, "WM/AlbumArtist"),
                (.composer, "WM/Composer"), (.conductor, "WM/Conductor"), (.remixer, "WM/ModifiedBy"),
                (.producer, "WM/Producer"), (.lyricist, "WM/Writer"), (.originalArtist, "WM/OriginalArtist"),
                (.mood, "WM/Mood"), (.language, "WM/Language"),
            ]
            try TagLibMetadataManager.applyMetadataPatch(
                .init(fields: Dictionary(uniqueKeysWithValues: owners.map { ($0.0, .values(values)) }),
                      customFields: ["TEST_ORDERED": .values(values)]), to: url
            )
            func check(_ names: [String]) throws {
                let bytes = try Data(contentsOf: url)
                let attributes = try IndependentASF.attributes(bytes)
                for name in names {
                    let actual = attributes.filter { $0.name == name }
                    #expect(actual.map(\.value) == values.map(IndependentASF.text))
                    #expect(actual.allSatisfy { $0.language == 0 && $0.stream == 0 && $0.type == 0 })
                }
                #expect(attributes.filter { $0.name == kept.name } == [kept])
                #expect(try IndependentASF.headerState(bytes).tail == state.tail)
            }
            try check(owners.map(\.1) + ["TEST_ORDERED"])
            try TagLibMetadataManager.applyRawMetadataPatch(.init(valuesToSet: ["ALBUM": values]), to: url)
            try check(owners.map(\.1) + ["WM/AlbumTitle", "TEST_ORDERED"])
            try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(["ALBUM": Array(values.reversed())], to: url)
            try check(["TEST_ORDERED"])
            let bytes = try Data(contentsOf: url)
            let albums = try IndependentASF.attributes(bytes).filter { $0.name == "WM/AlbumTitle" }
            #expect(albums.map(\.value) == values.reversed().map(IndependentASF.text))
            #expect(try TagLibMetadataManager.rawMetadataResult(from: url).properties.first { $0.key == "ALBUM" }?.values == Array(values.reversed()))

            let tooLargeForExtended = String(repeating: "x", count: 32767)
            let representable = extensionFirst ? [tooLargeForExtended, "short"] : ["short", tooLargeForExtended]
            try TagLibMetadataManager.applyRawMetadataPatch(.init(valuesToSet: ["ALBUM": representable]), to: url)
            let before = try Data(contentsOf: url)
            let largeAlbums = try IndependentASF.attributes(before).filter { $0.name == "WM/AlbumTitle" }
            #expect(largeAlbums.map(\.value) == representable.map(IndependentASF.text))
            let stage = StageFlag()
            try MetadataFileTransaction.$willStageForTesting.withValue({ _ in stage.staged = true }) {
                do {
                    try TagLibMetadataManager.applyRawMetadataPatch(
                        .init(valuesToSet: ["ALBUM": Array(representable.reversed())]), to: url
                    )
                    Issue.record("Unrepresentable mixed-size ASF order was accepted")
                } catch TagLibManagerError.unsupportedWritePolicy {}
            }
            #expect(!stage.staged)
            #expect(try Data(contentsOf: url) == before)
        }
    }

    @Test(arguments: [false, true])
    func unrelatedSavesAndMixedArtworkPreserveAttributes(extensionFirst: Bool) throws {
        try ContractFixture.withCopy("wma") { url in
            let seed = ["A", "B", "B", "C"].map {
                IndependentASF.Attribute(name: "WM/AlbumTitle", type: 0, language: 0, stream: 0,
                                         value: IndependentASF.text($0))
            }
            try IndependentASF.seed(seed, at: url)
            var state = try IndependentASF.headerState(Data(contentsOf: url))
            let extended = try #require(state.children.firstIndex { $0.id == IndependentASF.extended })
            let headerExtension = try #require(state.children.firstIndex { $0.id == IndependentASF.extensionID })
            if (headerExtension < extended) != extensionFirst {
                state.children.swapAt(extended, headerExtension)
                let header = Data(try Data(contentsOf: url).prefix(30))
                try (header + state.children.reduce(into: Data()) { $0 += $1.bytes } + state.tail).write(to: url)
            }
            let original = try Data(contentsOf: url)
            let albums = try IndependentASF.attributes(original).filter { $0.name == "WM/AlbumTitle" }
            #expect(albums.map(\.value) == seed.map(\.value))
            func check() throws {
                let bytes = try Data(contentsOf: url)
                #expect(try IndependentASF.attributes(bytes).filter { $0.name == "WM/AlbumTitle" } == albums)
                #expect(try IndependentASF.headerState(bytes).tail == state.tail)
            }

            try TagLibMetadataManager.updateBasicMetadata(at: url) { $0.title = "Basic title" }
            try check()
            let model = try TagLibMetadataExtractor.extractMetadata(from: url)
            model.title = "Low-Level title"
            try TagLibMetadataExtractor.writeMetadata(model, to: url)
            try check()

            for values in [["First", "Second"], ["Left", "Right"]] {
                let attrs = values.map {
                    StructuredASFAttribute(key: "X-REPEATED", type: "string", value: $0, language: 2, stream: 3)
                }
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(.init(
                    properties: [.init(key: "TITLE", values: ["Structured title"])], asfAttributes: attrs
                ), to: url, includeProperties: true)
                try check()
                let reread = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
                #expect(reread.asfAttributes.filter { $0.key == "X-REPEATED" } == attrs)
            }

            let small = StructuredArtwork(container: "asf", mimeType: "image/jpeg", data: Data([1, 2, 3]))
            let large = StructuredArtwork(container: "asf", mimeType: "image/jpeg", data: Data(repeating: 4, count: 65_536))
            let images = extensionFirst ? [large, small] : [small, large]
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(.init(artwork: images), to: url)
            try check()
            #expect(try TagLibMetadataManager.readStructuredMetadataResult(from: url).artwork.map(\.data) == images.map(\.data))

            let before = try Data(contentsOf: url)
            let stage = StageFlag()
            try MetadataFileTransaction.$willStageForTesting.withValue({ _ in stage.staged = true }) {
                do {
                    try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                        .init(artwork: Array(images.reversed())), to: url, verifyAfterWrite: false
                    )
                    Issue.record("Unrepresentable ASF artwork order was accepted")
                } catch TagLibManagerError.unsupportedWritePolicy {}
            }
            #expect(!stage.staged)
            #expect(try Data(contentsOf: url) == before)
        }
    }

    @Test func contentDescriptionRejectsArraysBeforeStaging() throws {
        try ContractFixture.withCopy("wma") { url in
            let original = try Data(contentsOf: url)
            let stage = StageFlag()
            let values = ["First", "Second"]
            try MetadataFileTransaction.$willStageForTesting.withValue({ _ in stage.staged = true }) {
                let tooLong = String(repeating: "x", count: 32_767)
                let edits: [() throws -> Void] = [
                    { _ = try TagLibMetadataManager.writeRawMetadataPropertyMapWithVerification(
                        ["TITLE": tooLong], to: url, verifyAfterWrite: false) },
                    { _ = try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                        .init(properties: [.init(key: "ARTIST", values: values)]), to: url,
                        includeProperties: true, verifyAfterWrite: false) },
                    { _ = try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.artist: .values(values)]), to: url) },
                    { _ = try TagLibMetadataManager.applyRawMetadataPatch(.init(valuesToSet: ["COMMENT": values]), to: url) },
                    { _ = try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
                        ["COPYRIGHT": values], to: url, verifyAfterWrite: false) },
                ]
                for edit in edits {
                    do {
                        try edit()
                        Issue.record("Content Description cannot store an array")
                    } catch TagLibManagerError.unsupportedWritePolicy {}
                }
            }
            #expect(!stage.staged)
            #expect(throws: (any Error).self) {
                try TagLibMetadataExtractor.writeRawPropertyMapValues(["TITLE": values], to: url)
            }
            #expect(try Data(contentsOf: url) == original)
        }
    }

    @Test func unrelatedEditKeepsMixedLanguageOccurrencesWithDuplicateASFObjects() throws {
        try ContractFixture.withCopy("wma") { url in
            let key = "X-DUPLICATE-OBJECTS"
            let seed = [(1, "first qualified"), (0, "plain"), (1, "second qualified")].map { language, value in
                IndependentASF.Attribute(
                    name: key, type: 0, language: language, stream: 0, value: IndependentASF.text(value)
                )
            }
            try IndependentASF.seed(seed, at: url)
            let original = try Data(contentsOf: url)
            var state = try IndependentASF.headerState(original)
            let extendedIndex = try #require(state.children.firstIndex { $0.id == IndependentASF.extended })
            state.children.insert(.init(id: IndependentASF.extended, payload: Data([0, 0])), at: extendedIndex)
            let objects = state.children.reduce(into: Data()) { $0 += $1.bytes }
            let header = IndependentASF.header
                + HardeningFixture.number(UInt64(objects.count + 30), bytes: 8, little: true)
                + HardeningFixture.number(UInt64(state.children.count), bytes: 4, little: true) + Data([1, 2])
            try (header + objects + state.tail).write(to: url)

            try TagLibMetadataManager.applyMetadataPatch(.init(fields: [.title: .text("Unrelated title")]), to: url)
            let saved = try Data(contentsOf: url)
            let actual = try IndependentASF.attributes(saved).filter { $0.name == key }
            #expect(actual.filter { $0.language == 0 } == seed.filter { $0.language == 0 })
            #expect(actual.filter { $0.language == 1 } == seed.filter { $0.language == 1 })
            #expect(try IndependentASF.headerState(saved).tail == state.tail)
        }
    }
}
