import Foundation
import Testing
import CTagLibBridge
import TagLibAudioMetadata

/// R24/F-16: expectedTextFields uses the exact camel-case Low-Level/Basic
/// projection vocabulary. Supported values verify; unknown or Basic-only MP4
/// keys fail before staging and leave the file unchanged.
struct F16ExpectedTextFieldsTests {
    @Test func supportedArtistsPeaksAndEmptyValuesVerify() throws {
        try HardeningFixture.withCopy("mp3", name: "testAudioFile") { url in
            let metadata = try TagLibMetadataExtractor.extractMetadata(from: url)
            metadata.title = "Verified title"
            metadata.artists = "Alice; Bob"
            metadata.replayGainTrackPeak = "0.987"
            metadata.replayGainAlbumPeak = "0.876"
            metadata.comment = ""

            var verification = TagLibMetadataManager.MetadataWriteVerificationContext.none
            verification.expectedTextFields = [
                "title": "Verified title",
                "artists": "Alice; Bob",
                "replayGainTrackPeak": "0.987",
                "replayGainAlbumPeak": "0.876",
                "comment": "",
            ]
            let result = try TagLibMetadataManager.writeTagMetadata(
                metadata, to: url, verification: verification
            )
            #expect(result.warnings.isEmpty)

            let after = try TagLibMetadataManager.readMetadataResult(from: url)
            #expect(after.title == "Verified title")
            #expect(after.artists == "Alice; Bob")
            #expect(after.replayGainTrackPeak == "0.987")
            #expect(after.replayGainAlbumPeak == "0.876")
            #expect(after.comment.isEmpty)
        }
    }

    @Test func unknownAndBasicOnlyMP4KeysFailBeforeStaging() throws {
        try HardeningFixture.withCopy("mp3", name: "testAudioFile") { url in
            let original = try Data(contentsOf: url)
            for key in ["TITLE", "notAField", "director"] {
                let metadata = try TagLibMetadataExtractor.extractMetadata(from: url)
                metadata.title = "Must not be written"
                var verification = TagLibMetadataManager.MetadataWriteVerificationContext.none
                verification.expectedTextFields = [key: ""]
                do {
                    _ = try TagLibMetadataManager.writeTagMetadata(
                        metadata, to: url, verification: verification
                    )
                    Issue.record("Expected unsupported verification key \(key) to throw")
                } catch let error as MetadataValidationError {
                    #expect(error == .unsupportedVerificationTextField(key))
                } catch {
                    Issue.record("Unexpected error for \(key): \(error)")
                }
                #expect(try Data(contentsOf: url) == original)
            }
        }
    }
}
