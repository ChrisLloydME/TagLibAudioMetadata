import Foundation
import Testing
import CTagLibBridge
@testable import TagLibAudioMetadata

/// R17/F-06: XM title/comment/tracker fields live in fixed module storage.
/// Verified erase clears their values, removes the tracker-name field, and
/// accepts only the empty structural title/comment placeholders as residual.
struct F06XMEraseTests {
    @Test func verifiedEraseClearsXMUserFieldsAndAcceptsStructuralPlaceholders() throws {
        try HardeningFixture.withCopy("xm", name: "testAudioFile") { url in
            func rawValues(_ key: String, in dump: RawMetadataDump) -> [String] {
                dump.properties.first { $0.key.caseInsensitiveCompare(key) == .orderedSame }?.values ?? []
            }
            let before = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(before.basic.title == "title of song")
            #expect(before.basic.comment.hasPrefix("Instrument names"))
            #expect(rawValues("TRACKERNAME", in: before.raw).map {
                $0.trimmingCharacters(in: .whitespaces)
            } == ["MilkyTracker"])
            let duration = before.basic.duration
            let channels = before.basic.channels

            let result = try TagLibMetadataManager.eraseAllMetadataWithVerification(from: url)

            #expect(result.warnings.contains { $0.contains("XM fixed-size metadata slots") })
            let after = try TagLibMetadataManager.readSnapshot(from: url)
            #expect(after.basic.title.isEmpty)
            #expect(after.basic.comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(rawValues("TRACKERNAME", in: after.raw).isEmpty)
            #expect(rawValues("TITLE", in: after.raw).allSatisfy {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            })
            #expect(rawValues("COMMENT", in: after.raw).allSatisfy {
                $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            })
            #expect(after.structured.artwork.isEmpty)
            #expect(after.basic.duration == duration)
            #expect(after.basic.channels == channels)
        }
    }

    @Test func xmStructuralExceptionDoesNotApplyToOtherFormatsOrFields() {
        let xm = URL(fileURLWithPath: "/tmp/erase.xm")
        let mp3 = URL(fileURLWithPath: "/tmp/erase.mp3")
        let emptyTitle = RawPropertyEntry(key: "TITLE", value: "", values: [""], count: 1)
        let nonemptyTitle = RawPropertyEntry(key: "TITLE", value: "leftover", values: ["leftover"], count: 1)
        let emptyArtist = RawPropertyEntry(key: "ARTIST", value: "", values: [""], count: 1)

        #expect(TagLibMetadataManager.isAcceptedXMStructuralResidual(emptyTitle, for: xm))
        #expect(!TagLibMetadataManager.isAcceptedXMStructuralResidual(emptyTitle, for: mp3))
        #expect(!TagLibMetadataManager.isAcceptedXMStructuralResidual(nonemptyTitle, for: xm))
        #expect(!TagLibMetadataManager.isAcceptedXMStructuralResidual(emptyArtist, for: xm))
    }
}
