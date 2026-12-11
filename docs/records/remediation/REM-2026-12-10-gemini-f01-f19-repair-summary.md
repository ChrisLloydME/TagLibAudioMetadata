# Gemini 0.8.4 F-01-F-19 repair summary

| Field | Value |
| --- | --- |
| Record ID | `REM-2026-12-10-gemini-f01-f19-repair-summary` |
| Type | Remediation |
| Date | `2026-12-10` |
| Status | Final |
| Examined revision | Source repair `68700a5` on `fix-and-rework`; audit baseline `ff49c1f`; prior acceptance candidate `cd0fc70` |
| Branch | `fix-and-rework` |
| Environment | macOS 27.2 arm64; Xcode 27.2; Swift 6.4.2; pinned TagLib 2.3.1-r2 XCFramework |
| Supersedes | `none` |
| Superseded by | `none` |
| Related records | [Gemini audit](../audits/AUD-2026-12-08-gemini-0.8.4.md), [disposition](../reviews/REV-2026-12-08-gemini-0.8.4-disposition.md), [V02-V04 acceptance record](../verification/VER-2026-12-09-v02-v04-acceptance-lanes.md) |
| Scope | Summarize the repair status of the original Gemini F-01-F-19 findings through source commit `68700a5`, including focused tests and remaining boundaries. This record does not claim full acceptance, does not replace V02-V10, and does not validate App Store or binary distribution. |

## Summary

The original Gemini F-01-F-19 findings have focused repairs and regressions except
for the acceptance-evidence item F-07 and the external App Store/binary-publication
part of F-18. F-13 remains the maintainer-approved Basic artwork boundary, and
several items retain explicitly documented compatibility boundaries.

The acceptance regression recorded as F-02 in
[VER-2026-12-09-v02-v04-acceptance-lanes](../verification/VER-2026-12-09-v02-v04-acceptance-lanes.md)
is repaired in `68700a5`: a matched MP4 freeform alias now joins every stored
value with `"; "` while native `©too` keeps precedence over registered aliases.
The focused regression reads `encoderSettings == "Settings; second"`.

This is not a full acceptance pass. V02 calibration, V03/V04 Debug/Release,
V05/V06 sanitizers, V07 consumers, V08/V09 minimum-platform builds and V10
independent acceptance must be rerun for the new source hash. The previous V02
artifact belongs to `cd0fc70` and is not reusable.

## Status by original finding

| Finding | Status | Repair commit(s) | Focused evidence | Remaining boundary |
| --- | --- | --- | --- | --- |
| F-01 native MP4 precedence | **Fixed** | `1f55ca7`, `342d89c`, `68700a5` | `MP4ReadAliasPrecedenceTests`, `NativeOwnershipFollowupTests.encoderOwnersDoNotConsumeEachOthersLegacyStorage` | Multi-value alias joining is restored; the focused acceptance regression passes. |
| F-02 structured ID3 read-modify-write | **Fixed** | `982544d` | `StructuredID3v2RMWTests` | Frame identity changes remain governed by the documented upsert policy. |
| F-03 structured date deltas | **Fixed** | `2a32369`, `f1fb391` | `XiphAPEDateDeltaTests`, `ASFDateDeltaTests`, `CrossContainerTextStateTests` | ASF and WAV unrepresentable requests reject before mutation as documented. |
| F-04 ID3v2.3 terminators and flags | **Fixed** | `7ab5149`, `798d5fd` | `ID3v23TerminatorTests`, `ID3v23FlagAndEncodingTests`, `IndependentLegacyID3DateProbe` | Flagged/grouped v2.3 date frames are rejected before facade writes; legal trailing NULs are accepted. |
| F-05 track and disc clear semantics | **Fixed** | `00dcba3`, `73d69dc` | `F05TrackTextClearTests`, `F05NumericZeroTests` | Explicit zero clears the requested component; omitted components and pairs retain the published omission rules. |
| F-06 erase and residual handling | **Fixed with bounded residual policy** | `b4c87a6`, `7873ade`, `0e2f937` | `F06FLACWipeTests`, `F06ID3v23EraseTests`, `F06XMEraseTests` | XM structural padding is accepted as a documented residual; nonempty or foreign residual data still fails verification. |
| F-07 release evidence | **Open - full acceptance rerun required** | V01-V10 records; source fix `68700a5` | V02-V04 record and its V01/V05-V10 addenda | The previous candidate was rejected on acceptance F-02. `68700a5` changes the source hash, so all source-bound lanes must be rerun. |
| F-08 long staging filenames | **Fixed** | `9f30d92` | `F08LongFilenameTests` | Fixed-length sibling staging names retain the original extension and cleanup behavior. |
| F-09 legacy year and INFO behavior | **Fixed** | `bd2da03`, `c288b6e` | `F09LegacyYearTests`, `F09WAVInfoWriteTests` | INFO-only WAV no longer reports a false ID3v2 tag; multi-value raw writes to existing INFO keys reject before mutation. |
| F-10 MP4 integer interoperability | **Fixed with documented boundary(s)** | `f4b7c1f`, evidence `1690734` | `MP4IntegerRangeRepairTests`, `MP4ExclusiveFieldTests`, `MP4MetadataEditorTests`, `VER-2026-12-08-mp4-integer-evidence` | Four-byte `atID`/`geID`/`cmID`/`sfID`/`tves`/`tvsn` are limited to `0...Int32.max`; the 8-byte `plID`/`cnID` remain; the one-byte `stik` signed-wire observation remains deferred. |
| F-11 Low-Level ID3 content group | **Fixed** | `f059baf` | `F11ContentGroupBridgeTests` | WAV, AIFF, TTA, DSF and DSDIFF now use `TIT1`; `GRP1` remains independent. |
| F-12 nonregular read liveness | **Fixed** | `a180d44`, `a791ac5` | `F12NonregularReadTests` | FIFO and other nonregular paths reject before the TagLib lock; regular Ogg reads remain supported. |
| F-13 Basic artwork collection | **Bounded by maintainer decision** | `bd70ade` | `F13BasicArtworkTests`, `FixtureMetadataRoundTripTests` | An explicit Basic image replacement owns the whole embedded collection; unrelated edits preserve existing artwork. This is intentional, not an unverified regression. |
| F-14 validation, aliases and freeform keys | **Fixed with documented inspection boundary** | `0d1d3d9`, `342d89c`, `3e132db` | `MP4FreeformColonKeyTests`, `MP4BPMRangeTests`, `MP4ReadAliasPrecedenceTests` | Colon-containing freeform names and alias fallbacks work; unsupported BPM rejects with a range error; binary freeform inspection remains a documented compatibility boundary. |
| F-15 projection gaps | **Fixed with scalar-display boundary** | `b943832`, `bad6380` | `F15TXXXDisplayTests`, `F15ASFProjectionTests` | Scalar display joins values with `"; "` while Structured retains native arrays; display loss no longer implies on-disk loss. |
| F-16 verification key handling | **Fixed** | `213643f` | `F16ExpectedTextFieldsTests` | Unsupported expected-text keys reject before staging; supported artist and ReplayGain peak projections are covered. |
| F-17 AIFF capability | **Fixed** | `0b55709` | `FormatCapabilityTests` | AIFF/AIFF-C no longer advertise RIFF INFO; WAV retains it. |
| F-18 packaging, contract coverage and maintenance | **Bounded / external release checks not verified** | `5dd00d1`, `b640fa6`, `2dc85ac`, `b053929`, `2c17dc6`, `cd0fc70` | `test_release_workflow.py`, `test_mapping_matrix.py`, contract scenario gates | Framework platform metadata, commit-message generation and mapping target counts are covered. App Store rejection, real Archive and binary publication remain outside this campaign. |
| F-19 documentation, errors and overhead | **Fixed with documented compatibility boundaries** | `f069bd2`, `41b17b9`, `930e25f` | `HardeningReadConsistencyTests`, `F19FLACDatePreflightTests` | Structured read errors and FLAC date preflight are covered; empty-patch, custom-key omission and registry-query behavior remain documented compatibility boundaries. |

## Repair of the acceptance F-02 regression

The source change is in `Sources/TagLibAudioMetadata/TagLibMetadataManager+Read.swift`.
`freeformAliasText` now:

1. resolves the exact registered alias spelling first, then the first matching
   case-insensitive freeform in native order;
2. preserves the native `©too` value before consulting aliases;
3. joins every value of the selected alias with `"; "`, matching the native
   scalar projection rather than discarding all but the first value;
4. joins raw PropertyMap fallback values the same way.

The regression `NativeOwnershipFollowupTests.encoderOwnersDoNotConsumeEachOthersLegacyStorage`
keeps its original assertion `encoderSettings == "Settings; second"` and its
native-item equality check. New focused tests cover alias-only multi-value
reads and native `©too` precedence over a conflicting multi-value alias.

Focused command and result:

```sh
swift test --disable-sandbox --disable-keychain --disable-netrc \
  --filter 'MP4ReadAliasPrecedenceTests|NativeOwnershipFollowupTests'
# 15 tests in 2 suites passed
```

The earlier source diagnosis in the acceptance record is now confirmed: restoring
the multi-value join makes the previously failing assertion pass without weakening
the test or changing native/alias precedence.

## Documentation reconciliation

`docs/operations/TESTING.md` had two stale "41" references at lines 24 and 50.
They were corrected to 45, matching `scripts/calibration-mutants.json`, the
current catalog and the V02 definition set. This documentation change follows
the source fix and is not part of the earlier V02 calibration source hash.

## Verification and limits

| Check | Result | Scope |
| --- | --- | --- |
| Focused alias and native regression | **passed** | 15 tests in 2 suites; original F-02 assertion retained |
| Documentation check | **passed** | Run after the record and count edits |
| Full V02 calibration | **not run for `68700a5`** | Previous 45/45 artifact is bound to `cd0fc70`; a new candidate requires a fresh artifact |
| V03/V04 Debug/Release | **not rerun** | Previous campaigns rejected `cd0fc70`; new source hash requires both |
| V05/V06 ASan/TSan | **not rerun after repair** | Previous sanitizer campaigns rejected the same F-02; they do not validate the repaired source |
| V07 consumers, V08/V09 minimum platforms, V10 acceptance | **not rerun after repair** | Bounded positive evidence on `cd0fc70` does not transfer to `68700a5` |
| App Store, Archive and binary publication | **not verified** | Outside this repair campaign; maintainer-owned |

## Remaining limitations

- `68700a5` is not an accepted candidate. It has a focused repair and targeted
  regression evidence only.
- The V02 calibration must be regenerated for the final source hash; the old
  artifact cannot be reused after this repair or after these documentation edits.
- F-07 remains open until V02-V10 are rerun and V10 accepts the candidate.
- F-18 external packaging and App Store claims remain bounded; the App Store
  rejection and binary publication were not reproduced here.
- F-10 `stik` signed-wire behavior and F-14 binary-freeform inspection remain
  documented boundaries rather than full interoperability guarantees.
- The raw focused-test and documentation logs are local `.build` evidence, not
  durable repository content.

## References

- Audit baseline: `ff49c1f89afa7cac13b6b6017d3b1744e060992a` -
  [Gemini audit](../audits/AUD-2026-12-08-gemini-0.8.4.md)
- Disposition: [Gemini disposition](../reviews/REV-2026-12-08-gemini-0.8.4-disposition.md)
- Acceptance record: [V02-V04 lanes](../verification/VER-2026-12-09-v02-v04-acceptance-lanes.md)
- Acceptance fix: `68700a5` - `fix: preserve all MP4 freeform alias values`
- Focused tests:
  `Tests/TagLibAudioMetadataTests/Integration/MP4ReadAliasPrecedenceTests.swift`,
  `Tests/TagLibAudioMetadataTests/Integration/NativeOwnershipFollowupTests.swift`
- F-01 precedence repair: `1f55ca7` - `fix: prefer native MP4 owners over freeform aliases`
- F-02 acceptance regression diagnosis: `VER-2026-12-09-v02-v04-acceptance-lanes/F-02`
- Current counts: [Testing](../../operations/TESTING.md)
