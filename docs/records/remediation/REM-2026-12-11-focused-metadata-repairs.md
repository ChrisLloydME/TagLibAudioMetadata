# Focused metadata repairs on the December 11 baseline

| Field | Value |
| --- | --- |
| Record ID | `REM-2026-12-11-focused-metadata-repairs` |
| Type | Remediation and focused verification |
| Date | `2026-12-11` |
| Status | Final record of focused checks. Candidate pending independent acceptance. |
| Examined revision | From `a50145562e8b5dd3a3e219d3ae8e6bd9feb1bb68` through `1f3590f` |
| Branch | `fix-and-rework` |
| Environment | arm64 macOS 27.2.1 (26B131), Xcode 27.2 (27B52), Swift 6.4.2, TagLib 2.3.1-r3 |
| Supersedes | none |
| Superseded by | none |
| Related records | [Maintainer decisions](../reviews/REV-2026-12-08-gemini-0.8.4-disposition.md#maintainer-decisions-for-repair-and-acceptance) |
| Scope | C-01 through C-05 and the multi-slot S3M and IT portion of U-02 |

## Summary

The repair branch has focused regression evidence for ASF attribute order, authoritative legacy date migration, and tracker comment writes and erasure. Independent acceptance remains pending.

## Scope and revision

The initial HEAD matched the audit baseline and the working tree was clean. All work used the same branch and binary dependency. The finding identifiers here follow the repair assignment.

## Method

Trace the public Facade and Low-Level writes to bridge save and validation paths. Use the committed WMA, MPEG, FLAC and XM samples and three locally constructed tracker modules. Reopen touched files, independently inspect ASF attribute objects, MPEG frames and secondary bytes, FLAC comment blocks and ID3 bytes, and fixed tracker name and message slots. The transaction observation hook distinguishes pre-staging rejection from rollback after staging.

## Findings

| Finding | Repair and observed evidence |
| --- | --- |
| C-01 | `d2a48e7` routes Structured and full-model ASF saves through the ordered writer. With either header-object order, representative unrelated saves retain A/B/B/C, and same-identity Structured updates preserve separate occurrences. The native parser also confirms the untouched ASF payload. |
| C-02 | `ba2925b` retains ID3v1 year in TDRC and promotes independent APEv2 YEAR and DATE into TDRC and TXXX(DATE). Raw AAC, MP2 and MP3 cases compare Low-Level and Facade reads before and after the first title edit and compare the complete secondary tag bytes. |
| C-03 and U-02 | `97e9d12` applies the tracker slot rules to Typed and Basic comments and XM Raw and Structured writes. The S3M and two IT layouts confirm byte-level erasure, including an embedded IT message and an IT file with no message. |
| C-04 | `d2a48e7` rejects oversized ASF TITLE, multi-value Content Description fields, and mixed-size Structured artwork that cannot retain its order. The transaction hook and original bytes are checked with readback verification disabled. |
| C-05 | `ba2925b` projects actual legacy ID3 dates on FLAC and retains the original ID3 prefix on Xiph writes. The v2.4 TDRC and v2.3 TYER plus TDAT tests read the resulting Xiph keys directly. A TDAT and TXXX(DATE) conflict rejects before staging. `1f3590f` preserves explicit erase for that same fixture and verifies unchanged audio. |

## Verification

Each filter below was passed to `swift test --disable-keychain --disable-netrc --filter` in Debug on the host. Counts are Swift Testing declarations with parameterized cases included in their reported results. No optional benchmark or corpus mode was enabled.

| Filter | Observed result |
| --- | --- |
| `ASFOrderedTextTests\|ASFDateDeltaTests\|F15ASFProjectionTests` | 8 tests in 3 suites passed. |
| `MultiTagAuthorityTests\|MPEGTrueAudioID3v1Tests` | 11 compatibility tests in 2 suites passed before the new native date cases were added. |
| `firstEditMigratesIndependentAPEDates\|firstAACEditMigratesID3v1YearWithoutDate\|firstFLACEditMigratesLiteralID3DateOwners\|ambiguousFLACDatePromotionRejectsBeforeStaging` | 4 tests in 2 suites passed, including six APEv2 cases and two FLAC versions. |
| `firstEditMigratesIndependentAPEDates\|firstFLACEditMigratesLiteralID3DateOwners` | 2 tests in 2 suites passed after selecting Raw Merge on MP2 and Structured on v2.4 FLAC as representative first-edit routes. |
| `TrackerCommentTests\|XMCommentSlotsTests\|F06XMEraseTests` | 7 tests in 3 suites passed. |
| `ambiguousFLACDatePromotionRejectsBeforeStaging\|wipeFLAC` | 1 test matched and passed, covering both rejection and subsequent explicit erase. |

The documentation checker passed on documentation edits. Staged diffs and the commit-message range were checked at each repair step.

## Remaining limitations

Complete Debug and Release gates, mutation calibration, ASan, TSan, cross-platform compilation and linking, and V01–V10 are reserved for independent acceptance. The tracker evidence covers the committed silent layouts. Other tracker layouts, the ASF identity and header-layout cross-product, and legacy date encodings beyond the exercised fixtures remain outside these focused runs.

## References

- [Reading guide](../../guide/READING.md)
- [Writing guide](../../guide/WRITING.md)
- [Tracker fixture provenance](../../../Tests/TagLibAudioMetadataTests/Audio/README.md#tracker-comment-fixtures)
