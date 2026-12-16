# Canonical Debug gate at `91bf130`

| Field | Value |
| --- | --- |
| Record ID | `VER-2026-12-16-debug-gate` |
| Type | Verification |
| Date | `2026-12-16` |
| Status | Final |
| Examined revision | `91bf13071efa3e51ab415edce68310567589ca26`; source hash `c13f5a701911cf858cda483719e39945e03222f0d8d6d04eb9792937b611a576` |
| Branch | `fix/metadata-integrity-and-audio-identity`; merged to `main` as `6d5dbf3a916d72c64a60c48a540547557a341bf1` with identical tree and source hash |
| Environment | macOS 27.3 arm64 (`arm64-apple-macosx27.3.0`); Xcode 27.3 (`27C47`); Apple Swift 6.4.4 (`swiftlang-6.4.4.3.6`); pinned `TagLib 2.3.1-r3` (`taglib-binary-2.3.1-r3`, checksum `91412f2b444baee4069a37eb38250d195e45e8a0ee629b50d437aa9fc2864aa5`) |
| Supersedes | `none` |
| Superseded by | `none` |
| Related records | [Post-0.8.4 gate](VER-2026-12-11-post-0.8.4-gate.md), [pre-merge audit](../audits/AUD-2026-12-11-pre-merge-audit.md), [focused metadata repairs](../remediation/REM-2026-12-11-focused-metadata-repairs.md), [records index](../README.md) |
| Scope | Canonical Debug lane and 45-defect calibration for source `91bf130`, whose tree and source hash match the `0.8.6` release source `6d5dbf3`. Excludes Release, AddressSanitizer, ThreadSanitizer, consumer, minimum-platform, hosted CI, device runtime, external-corpus and application acceptance. |

## Summary

The `0.8.6` release source passed the canonical Debug lane and source-bound calibration. Debug accepted 186 XCTest declarations (two reviewed opt-in skips, zero failures), 491 Swift Testing declarations in 94 suites and 92/92 contract scenarios, with no unexpected skips, missing required suites or missing required tests. Calibration killed 45/45 mutants with passing controls and source restored; its source hash matches the accepted source.

This record is current for campaign source `91bf130` and the tree-identical merge/release source `6d5dbf3` only. No Release, AddressSanitizer, ThreadSanitizer, consumer or minimum-platform campaign is recorded for this source. The record is added from source-bound local evidence; the artifacts were inspected, not regenerated.

## Scope and revision

- Repository: `TagLibAudioMetadata`, campaign commit `91bf13071efa3e51ab415edce68310567589ca26`; release source `6d5dbf3a916d72c64a60c48a540547557a341bf1` has the same tree hash `621dcc66240a44dd97a636a712c6cdb4d33ed6d0` and source hash `c13f5a701911cf858cda483719e39945e03222f0d8d6d04eb9792937b611a576`.
- Dependency: published `taglib-binary-2.3.1-r3` XCFramework, checksum `91412f2b444baee4069a37eb38250d195e45e8a0ee629b50d437aa9fc2864aa5`.
- The campaign artifacts are under `.build/test-evidence/` and `.build/test-calibration/`; `.build/` is ignored local evidence, not tracked source.
- Excluded: Release lane, ASan, TSan, both consumers, five minimum-platform builds, hosted CI, macOS 13/x86_64 runtime, iOS device/simulator runtime, Xcode Archive, App Store Connect, external or fuzz corpora, and application acceptance.

## Method

The canonical `scripts/validate-contracts.sh debug` lane reconciled the reviewed public-surface inventory and contract catalog, required a source-bound calibration result, and executed the complete strict mixed-framework gate through `scripts/validate-tests.sh` and `scripts/summarize-test-run.py`. The manifests record strict warnings-as-errors build options, source/config file hashes and the toolchain. Counts and acceptance come from `summary.json`, the framework logs and scenario evidence; calibration acceptance comes from `calibration.json`.

## Findings

No new functional, crash, hang or silent-data-loss defect was found in this gate run. The result establishes canonical Debug and calibration acceptance for `91bf130`/`6d5dbf3` only; it does not replace the missing Release, sanitizer, consumer or platform lanes.

## Verification

| Check | Result | Counts / evidence |
| --- | --- | --- |
| Canonical Debug | **accepted: true** | `.build/test-evidence/debug-20261216-120920-22953/summary.json`; 186 XCTest declarations (two reviewed opt-in skips, zero failures), 491 Swift Testing declarations in 94 suites, 92/92 scenarios; no unexpected skips, missing suites, missing tests or scenario errors |
| Calibration | **45/45 killed** | `.build/test-calibration/20261216T120301-18037/calibration.json`; controls passed, source restored, definition hash `3b632fb7350adfc54e6baa4719153b2a314f3d4144288887156f7ba7e784cb80`, source-bound to `91bf130` |
| Policy and inventory | **passed** | 37 contracts, 92 scenarios (88 metadata plus four audit), 916 public-surface rows, 63 adapters and 101 Python policy regressions reconcile; `source_inventory_errors` and `manifest_errors` are empty |
| Release, ASan, TSan, consumers, minimum platforms | **not run for this source** | No evidence recorded for `91bf130`/`6d5dbf3` in this campaign |

The two reviewed XCTest skips are `ExternalCorpusPreservationTests.testTrackMutationPreservesOtherVisiblePropertiesInExternalCorpus` and `SnapshotThroughputBenchmarkTests.testOptInIndependentFileSnapshotThroughput`.

## Remaining limitations

- The canonical Debug lane and calibration are recorded for `91bf130`/`6d5dbf3`; Release, ASan, TSan, consumers, minimum-platform builds and hosted CI were not recorded for this source.
- The `0.8.5` release source `14e8d7c` remains without a canonical campaign; this record does not retroactively accept it.
- The pinned TagLib XCFramework is precompiled and not sanitizer-instrumented; no sanitizer run is claimed here.
- Platform checks, when present for other sources, are compile/link checks rather than runtime on macOS 13, x86_64, an iOS device or a simulator.
- The calibration result proves that the 45 defined mutants are detectable, not that every possible defect is caught.
- The contract system is finite and does not prove every field, codec, tag layout, external writer or caller correct.

## References

- Commits: `91bf130` fix: align transaction destination path handling; `6d5dbf3` merge: fix FLAC handling, MP4 grouping, and enhance audio identity features; earlier source through `4abb29d` docs: prepare 0.8.5 release.
- Tests: `SnapshotNumberingInventoryTests`, `UnknownFLACSampleCountTests`, `ExpandedAudioContentIdentityTests`, `MP4MetadataEditorTests`, `SameFileTransactionTests`.
- Current documentation: [Status](../../operations/STATUS.md), [Testing](../../operations/TESTING.md), [Migration](../../operations/MIGRATION.md#migrating-from-0-8-5-to-0-8-6), [Audio-content continuity](../../explanation/AUDIO_CONTENT_CONTINUITY.md).
- Related records: [Post-0.8.4 gate](VER-2026-12-11-post-0.8.4-gate.md), [pre-merge audit](../audits/AUD-2026-12-11-pre-merge-audit.md), [focused metadata repairs](../remediation/REM-2026-12-11-focused-metadata-repairs.md).
