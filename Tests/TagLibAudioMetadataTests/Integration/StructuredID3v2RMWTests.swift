import Foundation
import Testing
import CTagLibBridge
import TagLibAudioMetadata

/// F-02 regression coverage. A frame read from disk is edited through its typed
/// properties and written back without manually clearing `fields`. Identity
/// changes are upserts: the old identity stays, the new identity is created,
/// and unrelated frames are untouched.
struct StructuredID3v2RMWTests {
    @Test(arguments: [true, false])
    func clearingReadBackArraysRemovesTextAndUserText(_ verify: Bool) throws {
        try withSeededMP3 { url in
            let before = try IndependentID3Probe.read(url)
            var frames = try TagLibMetadataManager.readSnapshot(from: url).structured.id3v2Frames
                .filter { $0.frameID == "TIT3" || $0.description == Self.oldUserDescription }
            #expect(frames.count == 2)
            for index in frames.indices { frames[index].values = [] }
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                .init(id3v2Frames: frames), to: url, verifyAfterWrite: verify
            )
            let after = try IndependentID3Probe.read(url)
            #expect(after.texts["TIT3"] == nil)
            #expect(after.texts["TXXX:" + Self.oldUserDescription] == nil)
            #expect(after.texts["TCOM"] == before.texts["TCOM"])
            #expect(after.audio == before.audio)
        }
    }

    @Test(arguments: [true, false])
    func scalarClearClearsValuesEvenWhenConstructedWithValuesOnly(_ verify: Bool) throws {
        try withSeededMP3 { url in
            let before = try IndependentID3Probe.read(url)

            var textFrame = StructuredID3v2Frame(frameID: "TIT3", type: "text", values: ["Old Subtitle"])
            #expect(textFrame.value.isEmpty)
            #expect(textFrame.values == ["Old Subtitle"])
            textFrame.value = ""
            #expect(textFrame.value.isEmpty)
            #expect(textFrame.values.isEmpty)

            var userTextFrame = StructuredID3v2Frame(
                frameID: "TXXX",
                type: "userText",
                values: ["Old User"],
                description: Self.oldUserDescription
            )
            #expect(userTextFrame.value.isEmpty)
            #expect(userTextFrame.values == ["Old User"])
            userTextFrame.value = ""
            #expect(userTextFrame.value.isEmpty)
            #expect(userTextFrame.values.isEmpty)

            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                .init(id3v2Frames: [textFrame, userTextFrame]),
                to: url,
                verifyAfterWrite: verify
            )
            let after = try IndependentID3Probe.read(url)
            #expect(after.texts["TIT3"] == nil)
            #expect(after.texts["TXXX:" + Self.oldUserDescription] == nil)
            #expect(after.texts["TCOM"] == before.texts["TCOM"])
            #expect(after.audio == before.audio)
        }
    }

    @Test func scalarReassigningSameDisplayPreservesMultiValueAndTXXXPayload() throws {
        try withSeededMP3 { url in
            let seed = StructuredMetadata(id3v2Frames: [
                .init(frameID: "TPE1", type: "text", values: ["Alpha", "Beta"]),
                .init(frameID: "TXXX", type: "userText", values: ["One", "Two"], description: "MULTI_TXXX"),
                .init(frameID: "TIT2", type: "text", value: "Scalar Constructed"),
            ])
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(seed, to: url)

            var read = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            let artistIndex = try #require(read.id3v2Frames.firstIndex { $0.frameID == "TPE1" })
            let txxxIndex = try #require(read.id3v2Frames.firstIndex {
                $0.frameID == "TXXX" && $0.description == "MULTI_TXXX"
            })
            let titleIndex = try #require(read.id3v2Frames.firstIndex { $0.frameID == "TIT2" })
            #expect(read.id3v2Frames[titleIndex].values == ["Scalar Constructed"])

            // Assigning back the unchanged display summary must not collapse multi-value arrays
            // or copy a TXXX display string into the real payload.
            let artistDisplay = read.id3v2Frames[artistIndex].value
            let txxxDisplay = read.id3v2Frames[txxxIndex].value
            #expect(!artistDisplay.isEmpty)
            #expect(!txxxDisplay.isEmpty)
            #expect(txxxDisplay != "One")
            read.id3v2Frames[artistIndex].value = artistDisplay
            read.id3v2Frames[txxxIndex].value = txxxDisplay
            #expect(read.id3v2Frames[artistIndex].values == ["Alpha", "Beta"])
            #expect(read.id3v2Frames[txxxIndex].values == ["One", "Two"])

            // Write back and verify arrays survived untouched on disk.
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                .init(id3v2Frames: [read.id3v2Frames[artistIndex], read.id3v2Frames[txxxIndex]]),
                to: url
            )
            let preserved = try IndependentID3Probe.read(url)
            #expect(preserved.texts["TPE1"] == ["Alpha", "Beta"])
            #expect(preserved.texts["TXXX:MULTI_TXXX"] == ["One", "Two"])

            // Explicit collapse to a single string matching the display summary goes through `values`.
            read.id3v2Frames[artistIndex].values = [artistDisplay]
            #expect(read.id3v2Frames[artistIndex].values == [artistDisplay])
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                .init(id3v2Frames: [read.id3v2Frames[artistIndex]]),
                to: url
            )
            let collapsed = try IndependentID3Probe.read(url)
            #expect(collapsed.texts["TPE1"] == [artistDisplay])
        }
    }

    @Test(arguments: [true, false])
    func scalarEditReplacesReadBackList(_ verify: Bool) throws {
        try withSeededMP3 { url in
            let before = try IndependentID3Probe.read(url)
            var frames = try TagLibMetadataManager.readSnapshot(from: url).structured.id3v2Frames
                .filter { $0.frameID == "TIT3" || $0.description == Self.oldUserDescription }
            #expect(frames.count == 2)
            for index in frames.indices { frames[index].value = "New scalar" }
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                .init(id3v2Frames: frames), to: url, verifyAfterWrite: verify
            )
            let after = try IndependentID3Probe.read(url)
            #expect(after.texts["TIT3"] == ["New scalar"])
            #expect(after.texts["TXXX:" + Self.oldUserDescription] == ["New scalar"])
            #expect(after.audio == before.audio)
        }
    }

    @Test(arguments: [true, false])
    func changingOnlyTheTypeCannotCorruptUserText(_ verify: Bool) throws {
        try withSeededMP3 { url in
            let original = try Data(contentsOf: url)
            let read = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            var edited = try frame(read, type: "userText", frameID: "TXXX", description: Self.oldUserDescription)
            edited.type = "text"
            #expect(throws: (any Error).self) {
                try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                    .init(id3v2Frames: [edited]), to: url, verifyAfterWrite: verify
                )
            }
            #expect(try Data(contentsOf: url) == original)
            #expect(throws: (any Error).self) {
                try TagLibMetadataExtractor.writeStructuredMetadata(
                    ["id3v2Frames": [["id": "TXXX", "type": "text", "values": ["New scalar"]]] as NSArray],
                    to: url
                )
            }
            #expect(try Data(contentsOf: url) == original)
        }
    }

    private static let oldWCOM = "https://old.example/wcom"
    private static let newWCOM = "https://new.example/wcom"
    private static let oldWXXX = "https://old.example/wxxx"
    private static let newWXXX = "https://new.example/wxxx"
    private static let oldOwner = "https://old.example/owner"
    private static let newOwner = "https://new.example/owner"
    private static let oldUFID = Data("old-ufid".utf8)
    private static let newUFID = Data("new-ufid".utf8)
    private static let oldDescription = "OLD_DESC"
    private static let newDescription = "NEW_DESC"
    private static let oldUserDescription = "OLD_USER"
    private static let newUserDescription = "NEW_USER"

    private static let seedFrames: [StructuredID3v2Frame] = [
        .init(frameID: "WCOM", type: "url", url: oldWCOM),
        .init(frameID: "WXXX", type: "url", description: oldDescription, url: oldWXXX),
        .init(frameID: "UFID", type: "ufid", owner: oldOwner, data: oldUFID),
        .init(frameID: "TIT3", type: "text", values: ["Old Subtitle"]),
        .init(frameID: "TXXX", type: "userText", values: ["Old User"], description: oldUserDescription),
        .init(frameID: "TCOM", type: "text", values: ["Other Composer"]),
    ]

    private func withSeededMP3(_ body: (URL) throws -> Void) throws {
        try ContractFixture.withCopy("mp3") { url in
            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                StructuredMetadata(id3v2Frames: Self.seedFrames),
                to: url
            )
            try body(url)
        }
    }

    private func frame(
        _ metadata: StructuredMetadata,
        type: String,
        frameID: String,
        description: String? = nil,
        owner: String? = nil
    ) throws -> StructuredID3v2Frame {
        try #require(metadata.id3v2Frames.first {
            $0.type == type && $0.frameID == frameID &&
                (description == nil || $0.description == description) &&
                (owner == nil || $0.owner == owner)
        })
    }

    private func expectNoReservedFields(_ frame: StructuredID3v2Frame) {
        for key in ["id", "type", "value", "values", "description", "language", "url", "owner", "data"] {
            #expect(frame.fields[key] == nil, "fields unexpectedly contains \(key)")
        }
    }

    private func expectUnrelatedFrames(_ metadata: StructuredMetadata) throws {
        let wxxx = try frame(metadata, type: "url", frameID: "WXXX", description: Self.oldDescription)
        #expect(wxxx.url == Self.oldWXXX)
        let ufid = try frame(metadata, type: "ufid", frameID: "UFID", owner: Self.oldOwner)
        #expect(ufid.data == Self.oldUFID)
        let subtitle = try frame(metadata, type: "text", frameID: "TIT3")
        #expect(subtitle.values == ["Old Subtitle"])
        let userText = try frame(metadata, type: "userText", frameID: "TXXX", description: Self.oldUserDescription)
        #expect(userText.values == ["Old User"])
        let composer = try frame(metadata, type: "text", frameID: "TCOM")
        #expect(composer.values == ["Other Composer"])
    }

    @Test(arguments: [true, false])
    func urlValueEditSurvivesRMW(_ verifyAfterWrite: Bool) throws {
        try withSeededMP3 { url in
            var metadata = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            metadata.properties = []
            let index = try #require(metadata.id3v2Frames.firstIndex(where: {
                $0.type == "url" && $0.frameID == "WCOM"
            }))
            #expect(metadata.id3v2Frames[index].fields.isEmpty)
            metadata.id3v2Frames[index].url = Self.newWCOM

            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                metadata, to: url, verifyAfterWrite: verifyAfterWrite
            )

            let after = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            let wcomFrames = after.id3v2Frames.filter({ frame in
                frame.type == "url" && frame.frameID == "WCOM"
            })
            #expect(wcomFrames.count == 1)
            #expect(wcomFrames.first?.url == Self.newWCOM)
            #expect(wcomFrames.first?.fields["url"] == nil)
            try expectUnrelatedFrames(after)
        }
    }

    @Test(arguments: [true, false])
    func wxxxDescriptionChangeUpsertsWithoutClobbering(_ verifyAfterWrite: Bool) throws {
        try withSeededMP3 { url in
            var metadata = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            metadata.properties = []
            let index = try #require(metadata.id3v2Frames.firstIndex(where: {
                $0.type == "url" && $0.frameID == "WXXX" && $0.description == Self.oldDescription
            }))
            metadata.id3v2Frames[index].description = Self.newDescription
            metadata.id3v2Frames[index].url = Self.newWXXX

            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                metadata, to: url, verifyAfterWrite: verifyAfterWrite
            )

            let after = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            let old = try frame(after, type: "url", frameID: "WXXX", description: Self.oldDescription)
            #expect(old.url == Self.oldWXXX)
            let new = try frame(after, type: "url", frameID: "WXXX", description: Self.newDescription)
            #expect(new.url == Self.newWXXX)
            let wcom = try frame(after, type: "url", frameID: "WCOM")
            #expect(wcom.url == Self.oldWCOM)
            let ufid = try frame(after, type: "ufid", frameID: "UFID", owner: Self.oldOwner)
            #expect(ufid.data == Self.oldUFID)
            let composer = try frame(after, type: "text", frameID: "TCOM")
            #expect(composer.values == ["Other Composer"])
        }
    }

    @Test(arguments: [true, false])
    func ufidOwnerChangeUpsertsWithoutClobbering(_ verifyAfterWrite: Bool) throws {
        try withSeededMP3 { url in
            var metadata = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            metadata.properties = []
            let index = try #require(metadata.id3v2Frames.firstIndex(where: {
                $0.type == "ufid" && $0.owner == Self.oldOwner
            }))
            metadata.id3v2Frames[index].owner = Self.newOwner
            metadata.id3v2Frames[index].data = Self.newUFID

            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                metadata, to: url, verifyAfterWrite: verifyAfterWrite
            )

            let after = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            let old = try frame(after, type: "ufid", frameID: "UFID", owner: Self.oldOwner)
            #expect(old.data == Self.oldUFID)
            let new = try frame(after, type: "ufid", frameID: "UFID", owner: Self.newOwner)
            #expect(new.data == Self.newUFID)
            let wcom = try frame(after, type: "url", frameID: "WCOM")
            #expect(wcom.url == Self.oldWCOM)
            let subtitle = try frame(after, type: "text", frameID: "TIT3")
            #expect(subtitle.values == ["Old Subtitle"])
            let composer = try frame(after, type: "text", frameID: "TCOM")
            #expect(composer.values == ["Other Composer"])
        }
    }

    @Test(arguments: [true, false])
    func frameIDChangeUpsertsWithoutClobbering(_ verifyAfterWrite: Bool) throws {
        try withSeededMP3 { url in
            var metadata = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            metadata.properties = []
            let index = try #require(metadata.id3v2Frames.firstIndex(where: {
                $0.type == "text" && $0.frameID == "TIT3"
            }))
            metadata.id3v2Frames[index].frameID = "TSST"

            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                metadata, to: url, verifyAfterWrite: verifyAfterWrite
            )

            let after = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            let old = try frame(after, type: "text", frameID: "TIT3")
            #expect(old.values == ["Old Subtitle"])
            let new = try frame(after, type: "text", frameID: "TSST")
            #expect(new.values == ["Old Subtitle"])
            let wcom = try frame(after, type: "url", frameID: "WCOM")
            #expect(wcom.url == Self.oldWCOM)
            let ufid = try frame(after, type: "ufid", frameID: "UFID", owner: Self.oldOwner)
            #expect(ufid.data == Self.oldUFID)
            let composer = try frame(after, type: "text", frameID: "TCOM")
            #expect(composer.values == ["Other Composer"])
        }
    }

    @Test(arguments: [true, false])
    func userTextDescriptionChangeUpsertsWithoutClobbering(_ verifyAfterWrite: Bool) throws {
        try withSeededMP3 { url in
            var metadata = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            metadata.properties = []
            let index = try #require(metadata.id3v2Frames.firstIndex(where: {
                $0.type == "userText" && $0.frameID == "TXXX" &&
                    $0.description == Self.oldUserDescription
            }))
            metadata.id3v2Frames[index].description = Self.newUserDescription
            metadata.id3v2Frames[index].values = ["New User"]

            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                metadata, to: url, verifyAfterWrite: verifyAfterWrite
            )

            let after = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            let old = try frame(after, type: "userText", frameID: "TXXX", description: Self.oldUserDescription)
            #expect(old.values == ["Old User"])
            let new = try frame(after, type: "userText", frameID: "TXXX", description: Self.newUserDescription)
            #expect(new.values == ["New User"])
            let wxxx = try frame(after, type: "url", frameID: "WXXX", description: Self.oldDescription)
            #expect(wxxx.url == Self.oldWXXX)
            let composer = try frame(after, type: "text", frameID: "TCOM")
            #expect(composer.values == ["Other Composer"])
        }
    }

    @Test
    func snapshotStructuredReadStillAllowsTypedURLRewrite() throws {
        try withSeededMP3 { url in
            var structured = try TagLibMetadataManager.readSnapshot(from: url).structured
            structured.properties = []
            let index = try #require(structured.id3v2Frames.firstIndex(where: {
                $0.type == "url" && $0.frameID == "WCOM"
            }))
            #expect(structured.id3v2Frames[index].fields.isEmpty)
            structured.id3v2Frames[index].url = Self.newWCOM

            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                structured, to: url, verifyAfterWrite: true
            )

            let after = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            let wcom = try frame(after, type: "url", frameID: "WCOM")
            #expect(wcom.url == Self.newWCOM)
            let composer = try frame(after, type: "text", frameID: "TCOM")
            #expect(composer.values == ["Other Composer"])
        }
    }

    @Test
    func staleReservedFieldsCannotOverrideTypedEdits() throws {
        try withSeededMP3 { url in
            var metadata = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            metadata.properties = []
            let index = try #require(metadata.id3v2Frames.firstIndex(where: {
                $0.type == "url" && $0.frameID == "WCOM"
            }))
            metadata.id3v2Frames[index].url = Self.newWCOM
            metadata.id3v2Frames[index].fields["url"] = Self.oldWCOM
            metadata.id3v2Frames[index].fields["id"] = "WXXX"
            metadata.id3v2Frames[index].fields["description"] = "STALE_DESC"
            metadata.id3v2Frames[index].fields["value"] = Self.oldWCOM

            try TagLibMetadataManager.writeStructuredMetadataWithVerification(
                metadata, to: url, verifyAfterWrite: true
            )

            let after = try TagLibMetadataManager.readStructuredMetadataResult(from: url)
            let wcom = try frame(after, type: "url", frameID: "WCOM")
            #expect(wcom.url == Self.newWCOM)
            #expect(after.id3v2Frames.contains(where: {
                $0.type == "url" && $0.frameID == "WXXX" && $0.description == "STALE_DESC"
            }) == false)
            let originalWXXX = try frame(after, type: "url", frameID: "WXXX", description: Self.oldDescription)
            #expect(originalWXXX.url == Self.oldWXXX)
            let composer = try frame(after, type: "text", frameID: "TCOM")
            #expect(composer.values == ["Other Composer"])
        }
    }
}
