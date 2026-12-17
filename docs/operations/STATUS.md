# Current validation status

This page is a snapshot of the latest known validation state for the current source tree and the limits that remain. It is not a chronological log of every campaign. Historical evidence, including the original failing audits, is retained in [engineering records](../records/README.md).

## Release boundary

| Item | State |
| --- | --- |
| Latest published release | `0.8.7`, tag `0.8.7`, declared 2026-12-17 |
| Release source | `6ae1ff6`, the last code and test commit; later release preparation changes documentation only |
| Current source | `0.8.7` release source |
| Latest accepted source | `91bf130` (tree `6d5dbf3`, `0.8.6` release source), canonical Debug lane accepted with 45/45 calibration: 186 XCTest declarations, 491 Swift Testing declarations in 94 suites, 92/92 scenarios; no Release, ASan, TSan, consumer or platform campaign recorded, and no separate acceptance campaign is recorded for `0.8.7` (`6ae1ff6`) |
| Latest complete package campaign | `a84e23d` (Debug, Release, 45/45 calibration, ASan, TSan, consumers, five platform builds, privilege regression); it does not cover later commits through `6d5dbf3` or `6ae1ff6` |
| Previous release | `0.8.6`, tag `0.8.6`, declared 2026-12-16; release source `6d5dbf3` |
| Package release tags after 0.8.7 | None. The separate binary tag `taglib-binary-2.3.1-r3` is not a package release. |
| Binary identity | `0.8.7`, `0.8.6` and `0.8.5` pin `taglib-binary-2.3.1-r3` in `Package.swift` (checksum `91412f2b444baee4069a37eb38250d195e45e8a0ee629b50d437aa9fc2864aa5`); `0.8.4` used r2. |
| Documentation scope | This page describes the `0.8.7` release source, the latest accepted and complete-campaign sources, and the latest published release boundary. See [Migration](MIGRATION.md) and the [changelog](../../CHANGELOG.md) for consumer-visible changes. |
| Current state | `0.8.7` recovers `BasicMetadata.duration` from validated complete frames and Ogg page/granule continuity for native FLAC and Ogg FLAC streams with an unknown `STREAMINFO` sample count. No separate acceptance campaign is recorded for `6ae1ff6`; the latest canonical-Debug-accepted source is `0.8.6` campaign source `91bf130` (tree `6d5dbf3`), and the latest complete package campaign accepted `a84e23d`. |

The `0.8.7` source is `6ae1ff6`, the merge commit validating and recovering duration for zero-sample-count FLAC streams; later release preparation changes documentation only. It keeps mapping contract 2.2, the TagLib 2.3.1-r3 binary and every public signature while scanning unknown-sample-count native FLAC and Ogg FLAC once per extraction to validate complete frame headers (CRC-8), subframe coding and residuals, byte-alignment zero padding, block-size bounds, and frame CRC-16, and for Ogg FLAC requiring a standalone BOS identification page, valid page CRC-32s, packet continuation and consistent granule progression (accounting for any nonzero starting granule origin). Valid streams report recovered `BasicMetadata.duration` instead of zero; truncated, short nonfinal, or corrupt streams fail closed. It expands `UnknownFLACSampleCountTests` by 13 Swift Testing declarations (504 declarations in 94 suites). No separate acceptance campaign is recorded for `6ae1ff6`.

The previous `0.8.6` source is `6d5dbf3`, the last code and test merge for that release; its tree matches accepted campaign source `91bf130`. It keeps mapping contract 2.2 and the TagLib 2.3.1-r3 binary, adds `MetadataSnapshot.numberingInventory`, accepted native and Ogg FLAC files with a valid unknown STREAMINFO sample count when audio framing validated (reporting zero technical duration prior to `0.8.7`), verifies exact MP4 semantic atom removals while retaining case-distinct freeforms and preferring canonical freeforms in Basic reads, pins transaction commits to the validated parent directory, and extends opt-in encoded audio-content identities to ID3v2-prefixed FLAC, MPEG audio, MP4 AAC/ALAC and Ogg Vorbis/Opus. It removes no public signature. The canonical Debug lane and source-bound 45/45 calibration accepted campaign source `91bf130`, whose tree and source hash match `6d5dbf3`; no Release, ASan, TSan, consumer or platform campaign is recorded for this source.

The earlier `0.8.5` source is `14e8d7c`, the last code and test commit for that release. It pins TagLib 2.3.1-r3, makes tag ownership and read precedence authoritative, preserves legacy owners on promotion, rejects unsupported primary-tag writes before staging, narrows MP4 integer widths, expands structured, WAV, ASF and tracker validation, completes native ID3/FLAC/XM erase, and hardens reader and staging paths. It adds `MetadataValidationError.unsupportedVerificationTextField` and removes no public signature. No canonical `validate-contracts.sh`, ASan, TSan or final acceptance campaign is recorded for `14e8d7c`; its bare strict Debug run passed 182 XCTest and 471 of 472 Swift Testing declarations in 91 suites, with the sole failure the sandbox setuid/setgid precondition in `CleanRoomPrivilegeTests`.

The earlier `0.8.4` source is `5ec8ab9`, the merge of the MP4 editor and preservation work. It adds `MetadataSnapshot.editableMP4Fields` and `applyMP4MetadataEditorPatch`, replays untouched MP4 `ilst` atoms byte-for-byte or rejects before mutation, reconciles freeforms by projected key, and fixes an out-of-bounds read in the unpreservable-atom diagnostic. The `0.8.4` release uses TagLib 2.3.1-r2. No separate acceptance campaign was recorded for the `0.8.2`, `0.8.3`, `0.8.4`, `0.8.5` or `0.8.7` release sources; the last pre-`0.8.4` package-only Debug acceptance is the `0.8.1` source at `558df00`, described below.

The latest complete package campaign accepted `a84e23d` with Debug and Release (182 XCTest declarations, two reviewed opt-in skips, 449 Swift Testing declarations in 87 suites, 92/92 contract scenarios and 45/45 calibration mutants), ASan, TSan, both consumers, five minimum-platform compile/link checks and the unchanged privilege regression. That campaign does not cover the later code and test commits `262f014` through `14e8d7c`, the `0.8.6` source `6d5dbf3`, or the `0.8.7` source `6ae1ff6`. The `0.8.5` release source remains not fully accepted, the `0.8.6` release source has canonical Debug and calibration acceptance only, and the `0.8.7` release source has no separate recorded campaign. Tag creation and release publication are maintainer-owned.

Version `0.8.7` includes mapping contract 2.2, the `0.7.1` through `0.7.3` corrections, the `0.8.0` breaking API cleanup, public write-contract repairs and contract test system, the `0.8.1` numbering repairs, the `0.8.2` MP4 diagnostic formatting fix, the `0.8.3` Store ID validation fix, the `0.8.4` MP4 editor and preservation work, the `0.8.5` ownership, write-boundary, binary and reader corrections, the `0.8.6` snapshot inventory, FLAC sample-count, MP4 removal, pinned-directory commit and audio-identity changes, and the `0.8.7` unknown-sample-count FLAC duration recovery and stream-wide validation. The mapping contract ID is unchanged from `0.7.3`; the binary moved from r2 to r3 in `0.8.5` and stays r3 in `0.8.7`. Release notes are in the [changelog](../../CHANGELOG.md).

`0.8.7` is a behavior update: it recovers `BasicMetadata.duration` from validated complete frames and Ogg page/granule continuity for unknown-sample-count native FLAC and Ogg FLAC streams, and removes no public signature. Consumers should review [Migration](MIGRATION.md#migrating-from-0-8-6-to-0-8-7). Version `0.8.6` added `MetadataSnapshot.numberingInventory`, changed FLAC unknown-sample-count handling (with zero technical duration), MP4 semantic removals and freeform precedence, transaction commit boundaries and encoded audio-content identity coverage; version `0.8.5` moved to r3 and changed tag ownership, promotion, write validation, erase and reader behavior; `0.8.4` added the native MP4 editor and byte-preserving `ilst` replay, `0.8.3` corrected Store ID validation and preservation, `0.8.2` changed the MP4 diagnostic text, `0.8.1` changed numbering behavior, and `0.8.0` remains the breaking release that removed compatibility-only API; consumers upgrading from `0.7.x` must also review [that section](MIGRATION.md#migrating-from-0-7-3-to-0-8-0). No user-file migration is automatic.

## 0.8.6 release source acceptance (2026-12-16)

The canonical Debug lane for the `0.8.6` release source accepted campaign commit `91bf13071efa3e51ab415edce68310567589ca26` with source hash `c13f5a701911cf858cda483719e39945e03222f0d8d6d04eb9792937b611a576`. The merge commit `6d5dbf3a916d72c64a60c48a540547557a341bf1` has the identical tree and source hash, and later release preparation changes documentation only. No Release, ASan, TSan, consumer or minimum-platform campaign is recorded for this source.

| Lane | Result | Evidence |
| --- | --- | --- |
| Canonical Debug | **accepted: true**; 186 XCTest declarations (2 reviewed skips), 491 Swift Testing declarations in 94 suites, 92/92 scenarios, no unexpected skips | `.build/test-evidence/debug-20261216-120920-22953/` |
| Calibration | **45/45 mutants killed**; controls passed and source restored; artifact source-bound to `91bf130` | `.build/test-calibration/20261216T120301-18037/calibration.json` |

The accepted Debug campaign and calibration are recorded in [VER-2026-12-16-debug-gate](../records/verification/VER-2026-12-16-debug-gate.md). Raw `.build` logs are local evidence; the committed record contains the commands, counts, identities and limits. The unchanged privilege rejection test ran as part of this accepted Debug lane.

## Post-0.8.4 package acceptance (2026-12-11)

The full package campaign for the post-`0.8.4` work accepted commit `a84e23d7fb098e62999610b615d0830a8b4f15d0` with source hash `7159d94830e884556de29af47f97d03691719a38fa28143fe6a6a670312059c4`. This is package acceptance for that source only; it is not a release, and later source/test commits `262f014` through `14e8d7c` are not covered.

| Lane | Result | Evidence |
| --- | --- | --- |
| Canonical Debug | **accepted: true**; 182 XCTest (2 reviewed skips), 449 Swift Testing declarations in 87 suites, 92/92 scenarios, no unexpected skips | `.build/test-evidence/debug-d36-review-a84e23d-20261211T083020/` |
| Canonical Release | **accepted: true**; same counts and scenarios | `.build/test-evidence/release-d36-review-a84e23d-20261211T083020/` |
| Calibration | **45/45 mutants killed**; controls passed and source restored; artifact source-bound to `a84e23d` | `.build/test-calibration/d36-review-a84e23d-20261211T083020/calibration.json` |
| AddressSanitizer | Passed the complete suite and privilege regression; no sanitizer finding | `.local/d36-review-repair/d36-review-a84e23d-20261211T083020/asan.log` |
| ThreadSanitizer | Passed the complete suite and privilege regression; no sanitizer finding | `.local/d36-review-repair/d36-review-a84e23d-20261211T083020/tsan.log` |
| Consumers | Facade and low-level consumers passed real writes and native/audio checks | `.local/d36-review-repair/d36-review-a84e23d-20261211T083020/consumers.log` |
| Minimum platforms | Five compile/link checks passed: macOS 13 arm64/x86_64, iOS 16 device arm64, iOS 16 simulator arm64/x86_64 | `.local/d36-review-repair/d36-review-a84e23d-20261211T083020/platform-links-final.log` |
| Privilege precondition | Passed with full host access; the sandbox-only failure is not present in this campaign | `.local/d36-review-repair/d36-review-a84e23d-20261211T083020/verified-results.log` |

The earlier `cd0fc70` candidate was rejected on F-02: Debug, Release, ASan and TSan each executed 400 Swift Testing declarations in 80 suites and failed `NativeOwnershipFollowupTests.encoderOwnersDoNotConsumeEachOthersLegacyStorage`. The projection was repaired in `68700a5`, and the later `a84e23d` campaign supersedes that rejected result. The rejection evidence remains in the [V02-V04 record with V01/V05-V10 addenda](../records/verification/VER-2026-12-09-v02-v04-acceptance-lanes.md); the accepted campaign is recorded in [VER-2026-12-11-post-0.8.4-gate](../records/verification/VER-2026-12-11-post-0.8.4-gate.md). Raw `.build` and `.local` logs are local evidence; the committed record contains the commands, counts, identities and limits.

## Recorded 0.8.1 acceptance (2026-11-17)

The `0.8.1` source is accepted for the package-only **Debug** lane at commit `558df00`. The complete strict campaign accepted 181 XCTest declarations (179 passed, two reviewed opt-in skips), 306 Swift Testing declarations in 55 suites, 81/81 contract scenarios, 97 policy regressions and 23/23 killed calibration mutants; both package-owned consumers, focused ASan/TSan and five minimum-platform builds also passed. No Release lane, hosted CI, device run or application acceptance was performed for this source, and the release commit itself changes documentation only. The historical audit that found F-01–F-04 remains in the records index and is not rewritten as a pass.

The `0.8.1` release source is accepted for the package-only **Debug** contract campaign on commit `558df00db502044e23d9935aa0b9fb328f237369` (branch `codex/numbering-contract-repairs-20261117`). The campaign source hash was `5cbc2ba2b6030751e624dc5f523fd6352ce9ac46e726c753e71df68ebb9b1032`; the before/after manifests were identical and the tracked diff was empty. Tag creation and publication are maintainer-owned.

| Gate | Result | Evidence |
| --- | --- | --- |
| Canonical Debug | **accepted: true**; 181 XCTest (179 passed, two reviewed opt-in skips), 306 Swift Testing declarations in 55 suites, 81/81 scenarios, no named failures or unexpected skips | `.build/test-evidence/debug-numbering-repairs-accepted2-20261117/` |
| Calibration | **23/23 killed**; control build/run pass; all mutants restored; source restored | `.build/test-calibration/20261117T122517-35984/calibration.json` |
| Policy and inventory | 97 policy regressions; 907 public-surface rows, 36 contracts, 81 scenarios, 62 adapters reconcile | `.build/numbering-repairs-accepted2-gate.log` |
| Consumers | Both package-owned consumers passed real writes, native assertions and audio checks | `.build/numbering-repairs-consumers.log` |
| Focused sanitizers | ASan and TSan each passed 26 tests in 3 suites without findings | `.build/numbering-repairs-asan.log`, `.build/numbering-repairs-tsan.log` |
| Minimum platforms | 5/5 strict Debug builds: macOS 13 arm64/x86_64, iOS 16 device arm64, iOS 16 simulator arm64/x86_64 | `.build/platform-*.log` |

The acceptance closes F-01, F-02, F-03, F-04 and F-07 from the [pre-release audit](../records/audits/AUD-2026-11-17-pre-release.md). F-05 (Basic unchanged-zero semantics), F-06 (exact alias ownership) and F-10 (low-level private-owner preservation) remain deliberate boundaries. The record/index/status and release-preparation edits that describe this result are documentation-only; the accepted source commit is the gate commit. See [REM-2026-11-17-numbering-contract-repairs](../records/remediation/REM-2026-11-17-numbering-contract-repairs.md).

## What changed in 0.8.7

- **Unknown-sample-count FLAC streams recover duration.** Native FLAC and Ogg FLAC whose `STREAMINFO` declares `totalSamples == 0` scan the encoded audio once per extraction in bounded memory, validate complete frame headers (CRC-8), subframe coding and residuals, byte-alignment zero padding, block-size bounds across frames, and frame CRC-16, and compute `BasicMetadata.duration` from verified sample counts instead of reporting zero. See [Reading metadata](../guide/READING.md#read-structured-metadata) and [Formats](../reference/FORMATS.md#format-specific-limitations).
- **Ogg FLAC pages and granules validate stream-wide.** The identification packet must occupy the beginning-of-stream (`BOS`) page alone, and validation streams one page at a time while checking page CRC-32, sequence numbers, serial consistency, packet continuation, and granule progression (accounting for any nonzero initial granule origin as an offset). Invalid framing, short nonfinal blocks, truncation, or corrupt CRCs reject snapshots and snapshot-backed writes without modifying bytes.
- **Evidence.** `UnknownFLACSampleCountTests` gains 13 Swift Testing declarations (504 declarations in 94 suites across the `0.8.7` source `6ae1ff6`). No separate acceptance campaign is recorded for `6ae1ff6`; the latest canonical-Debug-accepted source is `0.8.6` campaign source `91bf130` (tree `6d5dbf3`), and the latest complete package campaign accepted `a84e23d`. See [Migration](MIGRATION.md#migrating-from-0-8-6-to-0-8-7) and the [changelog](../../CHANGELOG.md#0-8-7-2026-12-17).

## What changed in 0.8.6

- **FLAC unknown sample counts are supported.** Native FLAC and Ogg FLAC with a valid unknown STREAMINFO sample count read and edit with a technical duration of zero when audio framing and Ogg ending/serial state validate; missing or corrupt audio still rejects, and edits preserve STREAMINFO and encoded frames. See [Reading](../guide/READING.md#read-structured-metadata) and [Formats](../reference/FORMATS.md#format-specific-limitations).
- **MP4 removals and freeform precedence are exact.** Typed MP4 semantic removals verify the exact target and registered removal aliases, case-distinct freeform siblings retain their bytes and may still supply the Basic display fallback, and a present canonical freeform wins over case variants in Basic reads. See [Preservation](../explanation/PRESERVATION.md#content-group-encoder-and-mp4-ownership).
- **Snapshot numbering evidence is in-memory.** `MetadataSnapshot.numberingInventory` derives track/disc components and legacy provenance from existing raw and structured snapshot metadata with the snapshot's captured file version, without reopening the file; the URL-based API uses the same implementation. See [Writing](../guide/WRITING.md#recover-legacy-totals-explicitly).
- **Commits are bound to the pinned directory.** Destinations are standardized before parent/basename splitting, the parent directory is pinned, destination and staged versions are revalidated with descriptor-relative checks immediately before `renameat`, and the directory flush uses the pinned descriptor. A moved parent path cannot redirect the commit to a replacement directory. See [Transactions](../explanation/TRANSACTIONS.md).
- **Encoded audio identities cover more containers.** Opt-in identities now support ID3v2-prefixed FLAC, MPEG audio, MP4 AAC/ALAC, and Ogg Vorbis/Opus in addition to single-data-chunk WAVE/AIFF/AIFF-C; tags, comments, page boundaries, chunk offsets and unused media bytes are excluded, and the streaming descriptor is close-on-exec. See [Audio-content continuity](../explanation/AUDIO_CONTENT_CONTINUITY.md).
- **Tooling and evidence.** Calibration removes isolated package copies and compiled products after each run while retaining `calibration.json` and logs. The canonical Debug lane and 45/45 calibration accepted campaign source `91bf130` (tree `6d5dbf3`) with 186 XCTest declarations, 491 Swift Testing declarations in 94 suites and 92/92 scenarios; no Release, ASan, TSan, consumer or platform campaign is recorded for this source. See [VER-2026-12-16-debug-gate](../records/verification/VER-2026-12-16-debug-gate.md). The [changelog](../../CHANGELOG.md) owns the itemized list, and [Migration](MIGRATION.md#migrating-from-0-8-5-to-0-8-6) owns consumer actions.

## What changed in 0.8.5

- **Binary identity moved to r3.** Version `0.8.5` pins `taglib-binary-2.3.1-r3` with checksum `91412f2b444baee4069a37eb38250d195e45e8a0ee629b50d437aa9fc2864aa5`. The r3 framework adds deployment and supported-platform metadata to its iOS slices. It is a published binary tag, not a separate package release. See [Installation](INSTALLATION.md#binary-identity).
- **Reads use one authoritative tag owner.** MPEG reads follow `ID3v2 > APEv2 > ID3v1`, TrueAudio follows `ID3v2 > ID3v1`, canonical ID3v2 frames outrank synonymous `TXXX` aliases, and MP4 native atoms outrank freeform aliases. WAV falls back to RIFF INFO `ICRD` only when ID3v2 has no year; AIFF/AIFF-C no longer advertise a RIFF INFO surface. See [Reading](../guide/READING.md#read-structured-metadata).
- **Legacy promotion preserves the original owners.** First MPEG and FLAC writes retain ID3v1/APEv2 date owners and the original secondary tag bytes; ID3v1-only years and explicit YEAR/DATE values are promoted without collapsing independent dates. FLAC erase does not promote legacy dates. See [Preservation](../explanation/PRESERVATION.md#native-owner-preservation-across-propertymap-replay).
- **Writes fail closed at tag boundaries.** Ordinary writes reject a primary ID3v2.2 tag, an existing ID3v2.3 TrueAudio tag, and a clear that would leave a primary ID3, Xiph, or APEv2 tag empty while a secondary tag remains. WAV clears that would expose retained RIFF INFO values reject before staging. See [Field-level write validation](../reference/WRITE_VALIDATION.md#shared-rules-that-apply-to-every-row).
- **Native widths and structured payloads are stricter.** MP4 `atID`/`geID`/`cmID`/`sfID`/`tves`/`tvsn` are capped at `Int32.max`, MP4 BPM and movement at 32767. Structured writes reject duplicate normalized property keys, validate ID3 frame grammar, treat empty text as removal, and keep typed fields authoritative over auxiliary `fields`. See [Writing](../guide/WRITING.md).
- **Tracker, ASF and WAV writes are container-aware.** Tracker comments use S3M/IT fixed slots and the IT song message; repeated ASF attributes and artwork preserve request order where the layout permits; WAV INFO-backed clears and multi-value INFO raw writes reject before mutation. See [Writing](../guide/WRITING.md#tracker-comments) and [Preservation](../explanation/PRESERVATION.md#asf-boundaries).
- **Reader and transaction hardening.** Nonregular files are rejected before the TagLib lock, final symlinks are not followed during format probes, pathless file URLs reject, and staging filenames no longer embed the source basename. See [Transactions](../explanation/TRANSACTIONS.md#preconditions-and-rejection-cases).
- **Evidence remains limited.** The last full package campaign is `a84e23d`; the `0.8.5` release source `14e8d7c` is not fully gated. The [changelog](../../CHANGELOG.md) owns the itemized list, and [Migration](MIGRATION.md#migrating-from-0-8-4-to-0-8-5) owns consumer actions.

## What changed in 0.8.4

- **The native MP4 editor is public.** `MetadataSnapshot.editableMP4Fields` exposes the 15 writable non-PropertyMap atoms, and `applyMP4MetadataEditorPatch` applies field edits and an exact raw delta in one version-guarded, verified transaction. Empty patches still enforce the version, optional audio identity and readability guards.
- **Untouched `ilst` atoms are replayed byte-for-byte.** Duplicate keys, case-colliding freeforms, binary payloads, locales, type flags and UTF-16BE text retain their exact bytes and original order, or the save rejects before mutation. Unparsed-atom targets, empty `stringList` shells and ambiguous shared projections also reject atomically.
- **Freeforms reconcile by projected key.** Raw, structured and whole-map MP4 writes edit separate visible keys independently and reject non-canonical alias synthesis; the unpreservable-atom diagnostic uses the atom's explicit byte length.
- **The release adds public API but no native contract change.** It keeps mapping contract 2.2, every registered target and the TagLib 2.3.1-r2 binary. No full acceptance campaign is recorded for this source; the focused `MP4MetadataEditorTests` and gate declarations are its committed evidence.

## What changed in 0.8.3

- **Store IDs use destination-native widths.** Album, Artist, Catalog and Genre Store IDs stay nonnegative `Int` values in typed patches. Text-backed tags preserve the full decimal value; MP4 `plID` and `cnID` use 64-bit signed atoms. This `0.8.3` note described `atID`/`geID` as unsigned 32-bit; the `0.8.5` repair narrows them to `0...Int32.max`. The patch writer validates the concrete destination before staging, and the direct bridge writer uses the same widths.
- **The typed schema exposes format-independent bounds.** `MetadataFieldSchema.integerConstraint` reports `0...Int.max` for those fields, and the narrower MP4 Artist and Genre limit is applied by the destination writer. The fix adds focused readback and rejection coverage in `MP4ExclusiveFieldTests`.
- **No public or native contract changed.** The release keeps every public signature, mapping contract 2.2 and the TagLib 2.3.1-r2 binary.

## What changed in 0.8.2

- **MP4 diagnostics use native item types.** `bestEffortRawMetadataText(from:)` and the bridge `dumpMetadataText(from:)` dispatch each MP4 ItemMap value by its native type instead of falling through scalar accessors. The `covr` item now reports the number of images and each image's byte size; a zero/one/two-cover regression test binds the display to independently seeded payloads.
- **No public or native contract changed.** The release keeps every public signature, mapping contract 2.2 and the TagLib 2.3.1-r2 binary. The change is limited to diagnostic text.

## What changed in 0.8.1

- **Ordinary numbering edits are automatic and atomic.** Typed, Basic and `numberText` track/disc edits resolve an explicit component first, then the canonical native sibling, then an unambiguous legacy candidate, and retire recognized private provenance of the edited group in the same staged transaction. Untouched groups and foreign namespaces survive.
- **Explicit zero is authoritative.** `5/0` and an empty total after a slash store zero instead of recovering the previous total; only an omitted total resolves. The Swift preflight, MP4 native branch, PropertyMap branch and ID3 inventory parsing agree.
- **Opaque recovery fails closed.** Malformed or multi-value private evidence cannot supply a missing canonical component; ordinary writes reject with `ambiguousNumberRecovery` before staging, while full explicit replacement succeeds. The existing Basic unchanged-zero and low-level private-owner rules remain deliberate boundaries.
- **The contract lane expanded.** 907 public-surface rows now reconcile against 36 contracts, 81 scenarios, 62 adapters, 97 policy regressions and 23 calibration mutants; the suite reports 306 Swift Testing declarations in 55 suites. See [Testing](TESTING.md) and the [repair record](../records/remediation/REM-2026-11-17-numbering-contract-repairs.md).

## Accepted 0.8.0 release source

Final independent acceptance ran on source commit `959d688`. The campaign source hash was `09bd72f3b566ca956d62392e2ce217eacba149c7eff7bd2018083028d2c82787`; no production, test or configuration change followed it. The release commit and later work changed documentation, records and tooling only. Both strict lanes ran the policy suite, inventory/catalog reconciliation, the 13-mutant calibration set, and the complete framework gate:

| Gate | Result | Evidence |
| --- | --- | --- |
| Canonical Debug | Accepted: 181 XCTest executed (179 passed, two reviewed opt-in skips), 274 Swift Testing declarations in 51 suites, 75/75 scenarios, zero failures | `.build/test-evidence/debug-independent-acceptance/` |
| Canonical Release | Accepted: same counts and 75/75 scenarios, zero failures | `.build/test-evidence/release-independent-acceptance/` |
| Canonical calibration | 13/13 mutants compiled, activated, and were killed by the required tests; controls passed and source was restored | `.build/test-calibration/independent-canonical-acceptance/calibration.json` |
| Policy and inventory | 92 policy regressions; 907 public-surface rows, 34 contracts, 75 scenarios, 62 adapters and all decisions reconcile | `.build/independent-policy-acceptance.log` |
| Adapter execution | 134 observed calls across 31 tests; all 62 registered adapters match exact identity, outcome, and multiplicity | Scenario evidence under each lane |
| Full AddressSanitizer | 181 XCTest (two existing skips), 274 Swift Testing in 51 suites, no failures or sanitizer findings | `.build/independent-asan-full.log` |
| Full ThreadSanitizer | Same counts; no failures or sanitizer findings | `.build/independent-tsan-full.log` |
| Consumers | Both public products wrote real files and passed independent native and audio assertions | `.build/independent-consumers-final.log` |
| Minimum platforms | Strict macOS 13 arm64/x86_64, iOS 16 arm64, and iOS 16 simulator arm64/x86_64 builds completed | `.build/independent-platform-evidence.json` |
| Documentation | The campaign's 67 Markdown files passed link, heading, table, and all four generated-reference checks | `python3 scripts/check-docs.py` |

The unchanged privilege test passed in the full host environment without weakening or skipping it. The pinned upstream TagLib binary is not sanitizer-instrumented, so the sanitizer runs cover package code and tests only. No hosted CI, device runtime, external-corpus lane, or application acceptance was executed for this source. No gate was rerun on the `0.8.0` release commit; release preparation changes documentation only, so the accepted source and the release commit compile from the same code. The contract system is finite: passing it does not prove every file, codec, tag layout, or caller correct. See [the acceptance record](../records/remediation/REM-2026-11-15-test-system-acceptance.md) for the full ledger and remaining limits.

## What changed in 0.8.0

- Breaking API cleanup removes the typed `.date` YEAR alias, obsolete read/write and failure-policy overloads, old function-reference arities, Boolean advisory setters and verification expectations, and outdated capability/error aliases. Native mapping contract 2.2 and its target layouts are unchanged; see [Migration](MIGRATION.md#migrating-from-0-7-3-to-0-8-0).
- Public writers share destination-aware validation: scalar, whole-model, structured and raw writes reject out-of-range native representations before staging, and whole-model writes preserve known-but-unmodeled and private owners.
- Legacy reads and preservation are stricter: legal ID3v2.3 status flags, bounded grouping and DSDIFF `PROP`-child ID3 are read literally, WAV/AIFF saves retain the observed ID3 version, and generated number padding and `numberText` are preflighted.
- Storage, projection reads and transactions have explicit internal ownership, and unrequested native projections are skipped while keeping the parser guard, exact verification and durable atomic commits.
- At `0.8.0`, the contract lane replaced the matrix-only gate: 907 public-surface rows, 34 contracts, 75 scenarios, 62 adapters, 13 calibration mutants and source-bound evidence had to reconcile. The `0.8.1` lane is 36/81/23 as described above. See [Testing](TESTING.md).

## 2026-11-15 public write-contract campaign

The earlier public write-contract campaign accepted `c3c655e` with 181 XCTest (179 passed, two opt-in skips), 231 Swift Testing declarations in 45 suites, 41 policy regressions, focused sanitizers, both consumers, and all five minimum-platform builds. Its production repairs are included in `0.8.0`; the later contract-system acceptance above supersedes its counts and evidence. See [the remediation record](../records/remediation/REM-2026-11-15-public-write-contract.md) and [the acceptance record](../records/verification/VER-2026-11-15-public-write-release-acceptance.md).

## Earlier candidate history

These campaigns accepted their own revisions and are superseded for current-source evidence. Details, per-finding dispositions, and measurements are in the linked records.

| Revision | Scope | Accepted evidence |
| --- | --- | --- |
| [`de282df`](../records/remediation/REM-2026-11-14-release-review-followup.md) | Release-review follow-up: native-owner, advisory, APE verification, Basic numbering, legacy-date and artwork-owner repairs | 181 XCTest (179 passed, two skips), 198 Swift Testing in 43 suites, 36 policy regressions, targeted ASan/TSan, both consumers, AudioMator local candidate |
| [`f2ac9ad`](../records/remediation/REM-2026-11-14-package-architecture.md) | Architecture and selective-I/O candidate: canonical API, storage/read/model boundaries, projection skipping | 167 XCTest (165 passed, two skips), 186 Swift Testing in 42 suites, 30 policy regressions, targeted ASan/TSan, both consumers, AudioMator local candidate |
| [`a93c2f0`](../records/remediation/REM-2026-11-14-independent-review-repairs.md) | Independent-review repairs: ASF alias erase, exact advisory absence, unknown-code preservation | 164 XCTest (162 passed, two skips), 186 Swift Testing in 42 suites, 29 policy regressions, targeted ASan/TSan, AudioMator local candidate |
| [`bbf64c3`](../records/remediation/REM-2026-11-12-write-concurrency.md) | Write-preparation follow-up: discarded readability projections and same-open-file property evidence | 164 XCTest (162 passed, two skips), 179 Swift Testing in 41 suites, 27 policy regressions |
| [`4dd2a60`](../records/remediation/REM-2026-11-12-api-mapping-performance.md) | API/performance candidate: compatibility cleanup and measured I/O optimization | 162 XCTest (160 passed, two skips), 179 Swift Testing in 41 suites, 26 policy regressions |

The 48-row baseline/final profile showed faster selective reads and metadata-heavy writes, while ordinary MP3/M4A writes and some full snapshots were slower in individual runs. Those are local measurements, not a universal improvement claim. See the [architecture/removal/performance record](../records/remediation/REM-2026-11-14-package-architecture.md) and [write-concurrency record](../records/remediation/REM-2026-11-12-write-concurrency.md).

## Recorded 0.7.3 validation

The state-coverage repairs were validated on `codex/metadata-state-coverage-repairs`, then merged to `main` as `e9337f2` without source changes. The expanded gate required the new state matrices, all previous matrices, at least 158 XCTest / 179 Swift Testing declarations, and 24 policy regressions.

| Check | Debug | Release |
| --- | --- | --- |
| Gate result | `accepted: true` | `accepted: true` |
| XCTest | 158 executed; 156 passed, two original opt-in skips, 0 failures | Same |
| Swift Testing | 179 declarations in 41 suites passed | Same |
| State matrices | 8,282 additional parameterized cases | Same |
| Gate policy | 24 Python regressions passed | Same |

Both gates compiled production and tests with Swift/C warnings as errors, and the mandatory privilege test passed with expanded filesystem access. Both independent consumers passed in separate runs. The evidence is recorded in [the state-coverage repair record](../records/remediation/REM-2026-11-11-state-coverage.md). These runs were on the pre-merge branch; no full accepted gate was rerun on the exact `0.7.3` release commit, and release preparation changes documentation only. Tag creation and publication remain maintainer-owned.

## What changed in 0.7.3

- Native MP4 item and ID3 date-frame owners survive PropertyMap replay, including absence; low-level date reads use native owners on MP4, ID3, Xiph, and APE.
- MP4 `.comment`/`.lyrics` use native `©cmt`/`©lyr`; ASF semantic custom fields use native Unicode attributes and reconcile only their case aliases.
- Whole-map replacement retains unchanged submitted arrays literally; MP4 custom-field writes retain existing name spelling and unchanged projections do not collapse native arrays; ARTIST no longer falls back to ARTISTS.
- The mixed-framework gate requires the sparse-state matrices and 8,282 additional cases. See [Mapping test acceptance](MAPPING_TEST_STRATEGY.md#sparse-state-and-write-surface-acceptance).

## Latest observed 0.7.2 release-line package gate

The recorded repair campaign examined the repaired working tree based on `c3f1481`; those repairs are included in the `0.7.2` release. The campaign used expanded filesystem access for module caches and the privilege-test prerequisites. Both configurations were accepted:

| Check | Debug | Release |
| --- | --- | --- |
| Gate result | `accepted: true` | `accepted: true` |
| XCTest | 158 executed; 156 passed, 2 existing opt-in skips, 0 failures | 158 executed; 156 passed, 2 existing opt-in skips, 0 failures |
| Swift Testing | 165 declarations in 36 suites passed | 165 declarations in 36 suites passed |
| Strict compilation | Swift and C/Objective-C warnings as errors | Same |
| Privilege rejection | Passed with expanded filesystem access | Same |
| Gate policy | 22 Python regressions passed | Same |

Additional recorded checks:

| Check | Result |
| --- | --- |
| Strict production build | Passed; the test-target deprecation exception that existed at that revision does not apply to the current source |
| Package consumers | Facade-only and low-level executables passed |
| Documentation | 52 Markdown files and all four generated-reference checks passed at the last documentation pass for that release line |
| AudioMator local override | 62 core and 574 serial app-hosted tests passed; unsigned Release artifact validation passed |
| Release tag and publication | Maintainer-owned; not created by this documentation pass |
| Hosted CI, sanitizers, minimum-platform runtime for this tree | Not re-run for the `0.7.2` release commit; no additional validation was performed for release preparation |

Evidence: `.build/test-evidence/debug-20261111-124030-69547/`, `.build/test-evidence/release-20261111-124120-69890/`, the restricted rerun `.build/test-evidence/debug-20261111-132710-75098/`, and the [audit repair record](../records/remediation/REM-2026-11-11-audit-integrity-repairs.md).

No full accepted gate has been rerun on the exact `0.7.2` release commit. An earlier restricted rerun reproduced the same 158 XCTest and 165 Swift Testing counts, but failed only `privilegedFilesRejectBeforeCloneInBothTransactionEngines` because the host strips the privilege bits before the test can observe them. That is an environment-precondition failure, not evidence that the recorded acceptance failed. The full gate remains red in such an environment; use the authoritative gate and its prerequisites when making a release decision.

## What changed in 0.7.2

- Audit repairs preserve untouched Basic date arrays, malformed text, duplicates, whitespace and absence; separate Encoded By from Encoder Settings; retire only explicitly edited MP4 aliases; normalize MP4 pairs to unsigned 16-bit values; and verify Basic Date, Content Group, structured ID3 text removal, ASF projections and APE engine aliases.
- Native-mapping follow-up repairs MP4 Content Group, Grouping and Work ownership; MP4 Movement Number/Count atoms; encoder ownership; ID3v2.4 Content Group; and FLAC/Ogg/ID3 container reads.
- The test system adds independent MP4, FLAC, APE-family, Ogg, ASF and ID3-container lifecycle matrices, named gate evidence and strict compilation. See [Mapping test acceptance](MAPPING_TEST_STRATEGY.md).
- DSF/DSDIFF structured writes now accept native ID3 frame upserts while retaining the explicit comment/lyric collection-replacement rejection.

## Coverage and limits

- The lifecycle and sparse-state matrices are explicit field/state subsets, not a complete field × format × tag-version × writer cross-product. The contract catalog adds another finite decision layer; it is not a universal safety claim. The coverage inventory and minimum case counts are owned by [Mapping test acceptance](MAPPING_TEST_STRATEGY.md); the contract system is described in [Testing](TESTING.md).
- Existing ID3v2.3 tags are read-only for independent date writes. Inspect `StructuredMetadata.id3v2MajorVersion`; an extension-level ID3v2.4 capability does not prove a concrete v2.3 file is writable. Ordinary writes to a primary ID3v2.2 tag and to an existing ID3v2.3 TrueAudio tag reject before staging; verify with the concrete file, not only the family label.
- MP4 track/disc components are unsigned 16-bit values through 65535; MP4 movement and BPM are bounded to 0...32767. MP4 `plID`/`cnID` use 8-byte signed atoms through `Int.max`; `atID`/`geID`/`cmID`/`sfID`/`tves`/`tvsn` use 4-byte signed atoms capped at `Int32.max`. The one-byte `stik` value remains `0...255` and may be interpreted as signed by external readers. External readers may decode MP4 native pairs differently.
- Audio-content identity supports verified layouts in FLAC (including ID3v2-prefixed files), MPEG audio, MP4 AAC/ALAC, Ogg Vorbis/Opus, and single-data-chunk WAVE/AIFF/AIFF-C. Raw AAC, Ogg FLAC/Speex, ASF, APE-family, WavPack, Musepack, TrueAudio, DSD, trackers, RF64, RIFX, chained or multiplexed Ogg, fragmented or multi-track MP4 and ambiguous layouts remain unavailable. A nil identity never establishes continuity; see [Audio-content continuity](../explanation/AUDIO_CONTENT_CONTINUITY.md).
- Fixture coverage is finite. `fixtureCovered` does not certify every codec variant, unknown native structure, minimum-OS runtime, device, or external decoder.
- Ogg Speex remains an explicit unverified catalog decision with no typed runtime scenario. S3M and IT remain experimental; their comment and erase paths have focused committed-fixture evidence, not a general tracker guarantee. Matroska registrations remain target-only with no registered family, native codec, or fixture.
- Calibration proves that the representative defect classes are detectable, not that every future defect will be caught. The pinned TagLib binary is not sanitizer-instrumented and its correctness is not established by package tests.
- The `0.8.2`, `0.8.3`, `0.8.4`, `0.8.5` and `0.8.7` release sources have no recorded acceptance campaigns of their own. The last pre-`0.8.4` package-only Debug acceptance is `0.8.1` at `558df00`, and it does not cover the MP4 diagnostic, Store ID, MP4 editor, preservation, post-`0.8.4` ownership and write changes, `0.8.6` changes, or `0.8.7` FLAC duration recovery. The `0.8.6` release source has canonical Debug and 45/45 calibration acceptance on campaign source `91bf130` (tree `6d5dbf3`), but no Release, ASan, TSan, consumer or platform campaign.
- The post-`0.8.4` source `a84e23d` has a complete package campaign: Debug and Release, 45/45 calibration, ASan, TSan, both consumers, five minimum-platform compile/link checks and the privilege regression. It does not cover later commits through the `0.8.5` (`14e8d7c`), `0.8.6` (`6d5dbf3`), or `0.8.7` (`6ae1ff6`) release sources. Treat `a84e23d` as the latest complete package campaign and `91bf130` (tree `6d5dbf3`) as the latest canonical-Debug-accepted source; `14e8d7c` and `6ae1ff6` have no canonical campaign of their own.
- The `0.8.4` MP4 editor and `ilst` byte-preservation work added focused `MP4MetadataEditorTests` and gate declarations, but no full `validate-contracts.sh` run is recorded for the `0.8.4` release source itself. The later `a84e23d` campaign covers that code plus subsequent repairs; it does not retroactively accept the `0.8.4` release source. See [REM-2026-11-29-mp4-editor-preservation](../records/remediation/REM-2026-11-29-mp4-editor-preservation.md).
- A successful package test run does not validate an embedding application's signing, rpath, entitlement, or interactive UI behavior.

## Historical evidence

| Revision or release | Evidence | Current interpretation |
| --- | --- | --- |
| `0.8.7` | Latest published release, tag `0.8.7`, declared 2026-12-17; release source `6ae1ff6`; later release preparation changes documentation only | Packages the unknown-sample-count FLAC duration recovery and stream-wide frame/Ogg validation above; keeps TagLib 2.3.1-r3 and has no separate recorded acceptance campaign |
| `0.8.6` | Previous release (tag `0.8.6`), declared 2026-12-16; release source `6d5dbf3`; later release preparation changes documentation only | Packages the snapshot inventory, FLAC unknown sample-count support, exact MP4 removals, pinned-directory commits and expanded audio-content identities above; keeps TagLib 2.3.1-r3 and has canonical Debug plus 45/45 calibration acceptance |
| `0.8.5` | Previous release (tag `0.8.5`), declared 2026-12-11; release source `14e8d7c`; later commits and release preparation change documentation only | Packages the ownership, write-boundary, erase and reader corrections above; moves the binary to TagLib 2.3.1-r3 and has no separate recorded acceptance campaign |
| `0.8.4` | Previous release (tag `ff49c1f`), declared 2026-11-30; release source `5ec8ab9`; release preparation changes documentation only | Packages the MP4 editor, byte-preserving `ilst` replay and freeform reconciliation above; uses TagLib 2.3.1-r2 and has no separate recorded acceptance campaign |
| `0.8.3` | Earlier release (tag `ebd21c7`), declared 2026-11-25; release source `5b0bf5f`; release preparation changes documentation only | Packages the Store ID validation and preservation fix above; no recorded acceptance campaign, public signature, mapping-contract or binary change |
| `0.8.2` | Earlier release (tag `6b03cb9`), declared 2026-11-23; release source `ac175ad`; release preparation changes documentation only | Packages the MP4 diagnostic formatting fix above; no recorded acceptance campaign, public signature, mapping-contract or binary change |
| `0.8.1` | Earlier release (tag `b8ed547`), declared 2026-11-17; release source `558df00`; release preparation changes documentation only | Packages the numbering repairs, explicit-zero intent and opaque-recovery rejection above; no public signature, mapping-contract or binary change |
| `0.8.0` | Earlier release (tag `9e986eb`), declared 2026-11-15; accepted source `959d688`; release preparation changes documentation only | Packages the breaking API cleanup, public write-contract repairs and contract test system above; does not include the `0.8.1` numbering repairs |
| `05416aa` | Merge of the contract-system upgrade; documentation and evidence only after `959d688` | Included in `0.8.0`; production code unchanged |
| `91bf130` | `0.8.6` release source campaign (`6d5dbf3` tree): canonical Debug accepted with 186 XCTest / 491 Swift Testing in 94 suites / 92 scenarios / 45 calibration mutants | Latest accepted source; package-only Debug acceptance, not a release. No Release, ASan, TSan, consumer or platform campaign is recorded for this source |
| `a84e23d` | Post-`0.8.4` full package acceptance: Debug and Release (182 XCTest / 449 Swift Testing in 87 suites / 92 scenarios / 45 mutants), ASan, TSan, both consumers, five platform builds, privilege regression | Latest complete package campaign; package-only acceptance, not a release. Later source/test commits through `14e8d7c`, `6d5dbf3` and `6ae1ff6` are not covered |
| `14e8d7c` | `0.8.5` release source: bare strict Debug with 182 XCTest and 471/472 Swift Testing in 91 suites; sole failure is the sandbox setuid/setgid precondition; focused repair and V07-V09 evidence only | Released source; not fully accepted (audit F-04) |
| `558df00` | Numbering-contract repair Debug acceptance: 181 XCTest / 306 Swift Testing / 81 scenarios / 97 policy / 23 calibration mutants, focused ASan/TSan, consumers, five platform builds | `0.8.1` release source; package-only Debug evidence |
| `959d688` | Final `0.8.0` package-only acceptance: 181 XCTest / 274 Swift Testing / 75 scenarios / 92 policy / 13 calibration mutants, full ASan/TSan | `0.8.0` release source |
| `c3c655e` | Public write-contract acceptance: 181 XCTest / 231 Swift Testing / 41 policy | Superseded counts; production repairs are included in `0.8.0` |
| `0.7.3` | Release tag, declared 2026-11-12; source branch merged as `e9337f2` | Earlier release; includes the native-owner state-preservation repairs above |
| `0.7.2` | Release tag, declared 2026-11-11 | Earlier release; includes the audit, native-mapping, test-system and MP4 Content Group repairs; does not include `0.7.3` |
| `0.7.1` | Release tag and merge `649b7a9`; date/ownership, comment verification and UFID repairs | Earlier release; does not include the `0.7.2` repairs |
| `0.7.0` | Release tag and mapping contract 2.2 | Introduced the field identities and date/number model described by the current mapping contract |
| `AUD-2026-11-11` | Independent audit on the pre-repair tree | Historical failing evidence; the reproduced blockers were repaired by the audit-integrity campaign |
| Earlier test-system and native-mapping records | [Records index](../records/README.md) | Historical branch evidence; current source and status supersede their pass/fail claims |

## Maintaining this page

Update this page only when the latest known state changes: a new release or tag, a changed accepted gate result, a new limitation, or a materially different environment. Campaign narratives, superseded failures, and per-run evidence belong in [engineering records](../records/README.md). Do not turn this page into a chronological log, and do not claim a configured CI job passed for a revision that did not run it.
