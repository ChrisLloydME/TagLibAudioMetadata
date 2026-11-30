# MP4 metadata editor and byte-preserving ilst writes

| Field | Value |
| --- | --- |
| Record ID | `REM-2026-11-29-mp4-editor-preservation` |
| Type | Remediation / verification |
| Date | `2026-11-29` |
| Status | Final for focused evidence; no package acceptance claimed |
| Examined revision | Branch `codex/mp4-metadata-editor`; base `bc87ad0ba4bcdb4582cb2ce932d05d64a8b93303`; examined head `1a35134cc7ccecf9dc02c12c13e41d844eab48b7` before this documentation commit |
| Branch | `codex/mp4-metadata-editor` |
| Environment | macOS 27.2 arm64; Xcode 27.2 (27B52); Swift 6.4.2; TagLib 2.3.1-r2; focused tests target `arm64e-apple-macos14.0` |
| Supersedes | `none` |
| Superseded by | `none` |
| Related records | `REM-2026-11-17-numbering-contract-repairs`, `DOC-2026-11-17-post-release-alignment` |
| Scope | Nine commits that add the MP4 metadata editor, byte-preserving MP4 `ilst` replay, projected-key freeform reconciliation, a bounded diagnostic read fix, and their gate declarations. Source inspection, focused runtime tests, inventory reconciliation and documentation review only. No full contract campaign, calibration run, external corpus, sanitizer, device, minimum-OS runtime or release action was performed. |

## Summary

The branch adds a public MP4 editor for the 15 writable non-PropertyMap native atoms and makes MP4 writes preserve untouched `ilst` atoms byte-for-byte in original relative order, or reject the save atomically when preservation or an unambiguous edit is impossible. It also reconciles raw, structured and whole-map MP4 freeform writes by TagLib's projected `PropertyMap` key and fixes an out-of-bounds read in the unpreservable-atom diagnostic.

Findings F-01 through F-04 are fixed in the examined source and focused suite; F-05 is fixed at the declaration level only; F-06 is fixed by this documentation pass. The 17 declared `MP4MetadataEditorTests` functions passed locally in 2.374 seconds. The branch also declares 327 Swift Testing declarations in 56 suites, 82 catalog scenarios, 98 Python policy regressions and 41 calibration mutants. Those are declarations and focused evidence, not a full acceptance result: no `validate-contracts.sh` campaign is recorded for this head, and the 41-mutant calibration was not run in this documentation pass.

This record is current only for the examined revision. The editor and preservation changes are unreleased after `0.8.3`; no version, tag or binary identity was assigned.

## Scope and revision

The branch starts at `bc87ad0` on top of the `0.8.3` release preparation. The production commits reviewed were:

| Commit | Subject | Scope |
| --- | --- | --- |
| `4a7a3f1` | `fix: expose native mp4 fields to metadata editors` | Snapshot projection and the native-plus-raw editor transaction. |
| `a9c468f` | `fix: preserve MP4 atoms and enforce single owners` | All 15 editor fields, exact `ilst` replay, unparsed-atom rejection, non-canonical alias rejection and the first gate declarations. |
| `e4c18c2` | `fix: unify MP4 PropertyMap delta and replace rules` | Shared delta/replace reconciliation, alias rejection and structured verification. |
| `6708bce` | `fix: preserve case-colliding and binary MP4 freeforms` | Case-distinct and binary freeforms, empty-shell rejection and Release-gate regressions. |
| `afdedac` | `fix: reconcile MP4 freeforms by projected property key` | Projected-key reconciliation, ambiguous shared-projection rejection and exact-key replace verification. |
| `1a35134` | `fix: bound MP4 atom diagnostic reads` | Bounded decode of the unpreservable-atom identifier and its rollback regression. |

The test commits `97ef52f`, `3eb3f4b` and `049a0ed` scope the new calibration mutants so each activates the intended assertion. `1a35134` also adjusts the focused test. No production source was changed after `1a35134`. This documentation commit changes current pages and the records index only.

Deliberately excluded: a complete accepted Debug or Release lane, the 41-mutant calibration, package-owned consumers, hosted CI, AddressSanitizer, ThreadSanitizer, minimum-platform builds, device runtime, external MP4 corpora, and tag or publication work.

## Method

- Read the public Swift API, `MetadataSnapshot.editableMP4Fields`, the bridge `PreservingMP4ItemFactory`, the MP4 delta/replace/verification paths, and the new tests.
- Ran `python3 scripts/package_test_system.py` to reconcile the public-surface inventory, contract catalog, scenario declarations, adapters and assertion inventories.
- Ran `python3 -m unittest discover -s scripts/tests` to execute the gate-policy and inventory regressions.
- Ran `swift test --disable-sandbox --disable-keychain --disable-netrc --filter MP4MetadataEditorTests` on the examined source. The suite passed 17 tests; the build completed in 114.87 seconds and the tests ran in 2.374 seconds.
- Re-read the current guide, reference, explanation and operations pages against the changed behavior and gate declarations.
- Did not run `bash scripts/validate-contracts.sh`, `scripts/calibrate-test-system.py`, sanitizer lanes, consumers, platform builds or external corpora in this pass.

## Findings

### F-01 — No MP4 editor projection or combined native-plus-raw transaction

- **Severity:** Medium
- **Confidence:** Confirmed
- **Status:** Fixed
- **Evidence:** `4a7a3f1` adds `MP4MetadataEditor.swift`, `MetadataSnapshot.editableMP4Fields`, `MP4MetadataEditorField`, and `applyMP4MetadataEditorPatch`. `editsProviderWrittenAtomsAndSeparateTextInOneTransaction` writes native atoms and a raw freeform delta in one call and checks both with `ContractMP4Oracle`; `emptyEditorPatchEnforcesVersionAudioAndFileGuards` covers the guard behavior.
- **Impact:** Callers could edit individual typed fields but had no row-level native projection and no single reviewed transaction that combined those atom edits with exact freeform deltas. The new API is MP4-only and version-guarded.

### F-02 — Untouched `ilst` atoms were re-rendered through TagLib

- **Severity:** High
- **Confidence:** Confirmed
- **Status:** Fixed
- **Evidence:** `a9c468f` adds `PreservingMP4ItemFactory`, which records each `ilst` atom's rendered bytes and original order and replays unchanged parsed atoms exactly. `6708bce` extends this to case-colliding and binary freeforms. `untouchedMP4FreeformsPreserveExactLocaleAndDataBytes` checks locale bytes such as `0x43411A41`; `duplicateFreeformsAndUTF16AtomsSurviveMP4Saves` checks duplicate and UTF-16BE type-2 atoms; `unrelatedEditsPreserveDuplicateMixedCommentOrderAndBytes` checks mixed duplicate order; `explicitDeletionOfUnparsedMP4AtomsRejectsAtomicallyAcrossAPIs` checks rejection with unchanged bytes.
- **Impact:** An unchanged or unrelated edit could otherwise change locale/type bytes, collapse duplicate atoms, reorder `ilst`, or drop an atom that TagLib did not parse. The save now rejects before commit when it cannot preserve the captured representation.

### F-03 — Freeform alias and case folding could cross-delete, overwrite or duplicate atoms

- **Severity:** High
- **Confidence:** Confirmed
- **Status:** Fixed
- **Evidence:** `e4c18c2` shares the delta rules across structured properties and whole-map replacement, rejects non-canonical native aliases, and verifies untouched structured properties. `afdedac` reconciles non-shadowed freeforms by TagLib's projected key, rejects ambiguous shared projections, and makes MP4 `.replace` verification compare exact keys. `6708bce` preserves case-distinct and binary freeforms. Focused coverage: `rawGroupingAndDatePreserveSingleOwnerWithoutDuplication`, `rawEditsAndDeletesPreserveShadowedFreeformsAcrossNativeMP4Atoms`, `rawNonCanonicalMP4AliasesRejectWithoutCreatingDuplicateFreeforms`, `structuredPropertiesAndReplaceHonorMP4FreeformsAliasesAndRollback`, `rawReplaceAndMP4WritesPreserveCaseCollisionsAndBinaryFreeforms`, and `mp4FreeformMappingFamiliesPreserveSeparateKeysAndRejectCollisions`.
- **Impact:** Separate visible keys such as `RELEASETYPE` and `MUSICBRAINZ ALBUM TYPE`, or `UPC` and `BARCODE`, no longer cross-delete or cross-overwrite. A raw or structured write that cannot identify one physical freeform fails instead of guessing.

### F-04 — Unpreservable-atom diagnostics could read beyond the atom name

- **Severity:** Medium
- **Confidence:** Confirmed
- **Status:** Fixed
- **Evidence:** `1a35134` decodes the hexadecimal identifier using its explicit byte length. The rollback regression catches `TagLibManagerError.unsupportedWritePolicy` and checks that the reason contains `unpreservable atom (2d2d2d2d)` while the file bytes remain unchanged.
- **Impact:** Malformed MP4 metadata returns the intended unsupported-write error instead of reading out of bounds or failing to identify the atom.

### F-05 — The gate did not bind the new editor and preservation paths

- **Severity:** Medium
- **Confidence:** Confirmed
- **Status:** Fixed for declarations; no full run
- **Evidence:** The branch adds 17 `MP4MetadataEditorTests` entries to `scripts/required-test-inventory.json` and `scripts/summarize-test-run.py`, a contract `C-MP4-EDITOR` with `S-MP4-EDITOR-01`, adapter and assertion records, 18 calibration mutants (41 total), and policy tests that require the new suite and named tests. The declared floors are 327 Swift Testing declarations in 56 suites, 82 catalog scenarios and 98 policy regressions. `python3 scripts/package_test_system.py` and the 98 policy regressions passed locally.
- **Impact:** A missing editor test, reduced declaration floor or removed scenario is now a gate failure. A declared floor is still not evidence that the complete lane ran.

### F-06 — Current documentation lagged the new behavior and gate floors

- **Severity:** Low
- **Confidence:** Confirmed
- **Status:** Fixed by this documentation pass
- **Evidence:** Current pages still described MP4 preservation as semantic omission rather than byte-for-byte `ilst` replay, did not mention the editor, and carried 23-mutant, 306-test, 97-policy, 907-surface and 62-adapter figures after the gate had moved to 41, 327, 98, 914 and 63. The writing and reading guides and generated API/model pages already covered the editor.
- **Impact:** Readers could understate MP4 preservation, expect obsolete gate floors, or treat unreleased behavior as part of `0.8.3`. The current pages, migration note, changelog and this record now distinguish the branch from the release and label the evidence.

## Repairs

| Repair | Commit or artifact | Regression |
| --- | --- | --- |
| Project the 15 native MP4 editor fields and apply them with an exact raw delta in one transaction. | `4a7a3f1`, `a9c468f`, `MP4MetadataEditor.swift` | `editsProviderWrittenAtomsAndSeparateTextInOneTransaction`, `discoversAndEditsAllWritableNonPropertyMapMP4Fields` |
| Record and replay untouched `ilst` bytes and order; reject unpreservable or unparsed-target edits atomically. | `a9c468f`, `6708bce`, `PreservingMP4ItemFactory` | `untouchedMP4FreeformsPreserveExactLocaleAndDataBytes`, `duplicateFreeformsAndUTF16AtomsSurviveMP4Saves`, `unrelatedEditsPreserveDuplicateMixedCommentOrderAndBytes`, `explicitDeletionOfUnparsedMP4AtomsRejectsAtomicallyAcrossAPIs` |
| Reconcile freeforms by projected key; reject ambiguous shared projections and non-canonical alias synthesis; verify exact keys. | `e4c18c2`, `afdedac`, `6708bce` | `structuredPropertiesAndReplaceHonorMP4FreeformsAliasesAndRollback`, `rawReplaceAndMP4WritesPreserveCaseCollisionsAndBinaryFreeforms`, `mp4FreeformMappingFamiliesPreserveSeparateKeysAndRejectCollisions`, `rawNonCanonicalMP4AliasesRejectWithoutCreatingDuplicateFreeforms` |
| Bound the unpreservable-atom identifier decode and keep the rollback assertion. | `1a35134` | `untouchedMP4FreeformsPreserveExactLocaleAndDataBytes` |
| Bind the new suite, scenarios, adapters and mutants into the gate. | `required-test-inventory.json`, `summarize-test-run.py`, `contract-catalog.json`, `scenario-assertions.json`, `calibration-mutants.json`, `test_test_gate.py` | 98 policy regressions; `package_test_system.py` reconciliation |
| Align current documentation, migration, changelog and status with the branch. | This documentation commit | `python3 scripts/check-docs.py` |

## Verification

| Check | Result | Evidence and limits |
| --- | --- | --- |
| `python3 scripts/package_test_system.py` | Pass | 37 contracts, 82 scenarios, 914 public-surface rows and 63 adapters reconcile. |
| `python3 -m unittest discover -s scripts/tests` | Pass | 98 policy regressions in 54.9 seconds on macOS arm64. |
| `swift test --disable-sandbox --disable-keychain --disable-netrc --filter MP4MetadataEditorTests` | Pass | 17 tests in one suite, 2.374 seconds; build completed in 114.87 seconds on `arm64e-apple-macos14.0`. Focused evidence only. |
| `python3 scripts/check-docs.py` | Pass after this documentation pass | Link, table, generated-section and hub checks; generated API/model pages are current. |
| `bash scripts/validate-contracts.sh debug` / `release` | Not run | No source-bound full campaign, complete framework summaries or 41/41 calibration result for this head. |
| Calibration (`scripts/calibrate-test-system.py`) | Not run | 41 mutants are declared; they were not executed in this pass. |
| ASan, TSan, consumers, minimum-platform, device or external corpus | Not run | Separate evidence classes; none is claimed. |

The focused suite uses the independent `ContractMP4Oracle` and literal payload checks; it does not establish every MP4 layout or external writer. The gate-policy count is a local observation, not package acceptance.

## Remaining limitations

- No complete `validate-contracts.sh` acceptance exists for this branch head. The declared 327/56, 82-scenario, 98-policy and 41-mutant floors have not been exercised together in one source-bound campaign.
- Byte-for-byte preservation covers the atoms the bridge can capture and the committed or constructed layouts in `MP4MetadataEditorTests`. Arbitrary external MP4 variants, uncommon `data` encodings, very large atoms, encrypted or compressed metadata, and other writers remain unverified.
- An atom that cannot be captured or replayed, an explicit edit or deletion of an unparsed atom, an empty `stringList` shell, and an ambiguous multi-freeform projection reject instead of migrating or guessing. The original file is unchanged on rejection.
- The editor is MP4-only and accepts only the 15 declared non-PropertyMap atoms plus a raw delta. It does not expose arbitrary native `----:` keys or structured atom types outside the declared set.
- MP4 audio-content identity remains unsupported, so `expectedAudioContent` cannot establish MP4 continuity; callers must reload and review after a version change.
- The new public API and preservation semantics are unreleased. No version, tag or binary identity is assigned; the migration note is explicitly unreleased.
- The `0.8.3` release and the `0.8.2` diagnostic fix still have no separate acceptance campaign; earlier evidence does not cover this branch.

## Addendum — 0.8.4 release inclusion

This record was written while the editor and preservation work was unreleased on its branch. The maintainer subsequently prepared `0.8.4` from source `5ec8ab9`, which merges that work: the release commit assigns the version in the changelog, moves the unreleased entries under `0.8.4`, and updates the release boundary across the README, hub, guides, reference and operations pages. The focused evidence, declared gate floors and limitations above are unchanged, and no full acceptance campaign is claimed. Tag creation and publication remain maintainer-owned and are not part of this record; the current release boundary belongs to [Status](../../operations/STATUS.md).

## References

- Commits: `4a7a3f1` `fix: expose native mp4 fields to metadata editors`; `a9c468f` `fix: preserve MP4 atoms and enforce single owners`; `e4c18c2` `fix: unify MP4 PropertyMap delta and replace rules`; `6708bce` `fix: preserve case-colliding and binary MP4 freeforms`; `afdedac` `fix: reconcile MP4 freeforms by projected property key`; `1a35134` `fix: bound MP4 atom diagnostic reads`.
- Tests: `Tests/TagLibAudioMetadataTests/Integration/MP4MetadataEditorTests.swift`; `scripts/tests/test_test_gate.py`; `scripts/package_test_system.py`.
- Current documentation: [Writing guide](../../guide/WRITING.md#edit-native-mp4-fields-and-raw-properties-together), [Preservation](../../explanation/PRESERVATION.md#mp4-ilst-byte-preservation), [Mapping contract](../../reference/MAPPING_SPEC.md), [Formats](../../reference/FORMATS.md#mp4), [Testing](../../operations/TESTING.md), [Status](../../operations/STATUS.md), [Migration](../../operations/MIGRATION.md#migrating-from-0-8-3-to-0-8-4).
- Related records: [REM-2026-11-17-numbering-contract-repairs](REM-2026-11-17-numbering-contract-repairs.md), [DOC-2026-11-17-post-release-alignment](../documentation/DOC-2026-11-17-post-release-alignment.md).
