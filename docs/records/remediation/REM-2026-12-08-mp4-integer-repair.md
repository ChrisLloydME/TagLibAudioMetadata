# MP4 integer interoperability repair — 2026-12-08

| Field | Value |
| --- | --- |
| Record ID | `REM-2026-12-08-mp4-integer-repair` |
| Type | Remediation / verification |
| Date | 2026-12-08 |
| Status | Final for the focused repair; release acceptance remains with the V series |
| Examined revision | `1690734` evidence baseline on `fix-and-rework`; repair applied after R04 |
| Branch | `fix-and-rework` |
| Environment | macOS 27.2.1 arm64; Xcode 27.2; Swift 6.4.2; Python 3.15.2; pinned TagLib 2.3.1-r2 |
| Supersedes | none |
| Superseded by | none |
| Related records | [F-10 evidence](../verification/VER-2026-12-08-mp4-integer-evidence.md), [Gemini audit](../audits/AUD-2026-12-08-gemini-0.8.4.md), [disposition](../reviews/REV-2026-12-08-gemini-0.8.4-disposition.md), [session prompts](../reviews/REV-2026-12-08-gemini-0.8.4-session-prompts.md) |
| Scope | F-10 implementation only. No release, tag, binary or full acceptance campaign is claimed. |

## Summary

F-10 is repaired by narrowing the six MP4 four-byte owners to `0...Int32.max` and retaining the proven eight-byte representation for `plID`/`cnID`. The narrowed owners are `atID`, `geID`, `cmID`, `sfID`, `tves` and `tvsn`. They are rendered by TagLib as QuickTime signed type-21 integers, so the old `UInt32.max` allowance wrote negative values for external readers even though the package's own TagLib readback returned the original positive number.

The eight-byte `plID` and `cnID` owners keep their existing nonnegative `Int` range. The R04 evidence showed macOS AVFoundation reads their eight-byte type-21 payloads correctly through `Int64.max`, while switching to type 74 did not produce a numeric value. No unproven widening or codec switch was introduced.

The adjacent one-byte `stik` finding is explicitly deferred. Its API range remains `0...255`; values `128...255` are not claimed as externally interoperable because AVFoundation reads the one-byte type-21 payload as negative. This is recorded in the current reference pages and in the evidence record.

## What changed

| Surface | Change |
| --- | --- |
| Typed `applyMetadataPatch` | `MetadataSnapshotPatch.validateInteger` caps `.itunesArtistID`, `.itunesGenreID`, `.itunesComposerID`, `.itunesCountryID`, `.tvEpisode` and `.tvSeason` at `Int32.max` on MP4. `plID`/`cnID` continue to use the schema's `Int.max`. |
| Basic `updateBasicMetadata` / `replaceBasicMetadata` | They route through the typed planner, so the same MP4 limits apply before staging. |
| `applyMP4MetadataEditorPatch` | The exposed `atID`, `geID`, `cmID` and `sfID` edits use the same `Int32.max` preflight. TV numbers are not editor fields. |
| Low-level full model `writeMetadata` | `MP4UnsignedDecimalItemMaximumForKey` gives `atID`/`geID` a four-byte signed maximum; `plID`/`cnID` retain the eight-byte signed maximum. The preflight error is returned before the mutation. |
| Low-level structured `mp4Atoms` | `ValidateMP4NativeEncoding` rejects `atID`, `geID`, `cmID`, `sfID`, `tves` and `tvsn` values above `Int32.max`; `plID`/`cnID` keep the `LongLong` range. |
| Tests | Added `MP4IntegerRangeRepairTests`; updated the previous `UInt32.max` expectations in `MP4ExclusiveFieldTests` and `MP4MetadataEditorTests`. |
| Documentation | Updated the writing guide, preservation rules, field reference prose, mapping specification, write-validation table, migration guidance and status note. |

No public signature, dependency, mapping-contract identity or TagLib binary changed.

## Verification

The focused repair tests exercise typed, Basic, MP4 editor, low-level full-model and low-level structured paths. They also check independent `data` type and payload bytes, reopening through the public reader, sibling atom preservation and original-byte preservation on rejection.

```sh
swift test --disable-sandbox --disable-keychain --disable-netrc \
  --filter MP4IntegerRangeRepairTests
# 7 tests in 1 suite passed (12 parameterized cases plus internal owner loops)
```

Affected existing suites:

```sh
swift test ... --filter \
  'MP4ExclusiveFieldTests|MP4MetadataEditorTests|MP4IntegerRangeRepairTests|ReleaseAcceptanceTests|ContractBridgeAndEncodingTests'
# 48 tests in 5 suites passed
```

Strict build including test targets:

```sh
swift build --build-tests --disable-sandbox --disable-keychain --disable-netrc \
  -Xswiftc -warnings-as-errors -Xcc -Werror
# Build complete
```

Documentation and inventories:

```sh
python3 scripts/check-docs.py
# Documentation check passed
python3 scripts/package_test_system.py
# Package test-system inventories are consistent.
```

The independent inspector remains available for wire assertions:

```sh
python3 scripts/inspect-mp4-ilst.py <file.m4a>
```

## Measured behavior after repair

- `atID`, `geID`, `cmID`, `sfID`, `tves`, `tvsn` at `Int32.max` write `data` type `21`, four-byte payload `7fffffff`, reopen as `2147483647`, and preserve unrelated native/freeform siblings and audio.
- `Int32.max + 1` and `UInt32.max` reject across typed, Basic (through the planner), editor (for exposed IDs), low-level full model (`atID`/`geID`) and structured atom paths. The original bytes remain unchanged.
- `plID` and `cnID` at `Int32.max + 1`, `UInt32.max`, `UInt32.max + 1` and `Int64.max` write eight-byte type-21 payloads and reopen as the requested positive value.
- `stik` remains `0...255`. `127` writes `7f`; `128` writes `80` and `255` writes `ff`, which AVFoundation reads as negative. This remains a documented limitation, not a repaired interoperability claim.

## Unverified and bounded

- No externally produced M4A with an upper-half `atID`/`geID`/`cmID`/`sfID`/`tves`/`tvsn` was available; the verification uses constructed files from the committed fixture.
- iOS-device AVFoundation, Music.app, Windows tooling and other external readers were not exercised.
- The eight-byte type-21 form for `plID`/`cnID` is observed with macOS AVFoundation but is outside the general Apple type-21 1–4-byte description; the repair retains the pinned TagLib behavior rather than changing it without a real-sample compatibility decision.
- `stik` is explicitly deferred. Its current API range and external signed interpretation are recorded, but not changed.
- Full canonical acceptance, calibration, sanitizers, consumers and minimum-platform builds are V-series work.

## References

- [R04 evidence record](../verification/VER-2026-12-08-mp4-integer-evidence.md)
- [Gemini audit F-10](../audits/AUD-2026-12-08-gemini-0.8.4-source.txt)
- [Disposition](../reviews/REV-2026-12-08-gemini-0.8.4-disposition.md)
- [R05 session prompt](../reviews/REV-2026-12-08-gemini-0.8.4-session-prompts.md#r05-mp4-integer-repair)
- [Independent inspector](../../../scripts/inspect-mp4-ilst.py)
