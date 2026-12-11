# Pre-merge independent audit of `fix-and-rework`

| Field | Value |
| --- | --- |
| Record ID | `AUD-2026-12-11-pre-merge-audit` |
| Type | Audit |
| Date | `2026-12-11` |
| Status | Final |
| Examined revision | `14e8d7c16e628f38ae79c2f7e2b75432a2cd366b` |
| Branch | `fix-and-rework` |
| Environment | arm64 macOS 27.2 (`arm64-apple-macosx27.2.0`), Xcode 27.2 (`27B52`), Swift 6.4.2 (`swiftlang-6.4.2.1.9 clang-2100.4.1.1`), SDKs `MacOSX27.2` / `iPhoneOS27.2` / `iPhoneSimulator27.2`, pinned `TagLib 2.3.1-r3` (`taglib-binary-2.3.1-r3`, SHA-256 `91412f2b444baee4069a37eb38250d195e45e8a0ee629b50d437aa9fc2864aa5`) |
| Supersedes | `none` |
| Superseded by | `none` |
| Related records | [Gemini 0.8.4 disposition](../reviews/REV-2026-12-08-gemini-0.8.4-disposition.md), [Gemini F-01–F-19 repair summary](../remediation/REM-2026-12-10-gemini-f01-f19-repair-summary.md), [Focused metadata repairs](../remediation/REM-2026-12-11-focused-metadata-repairs.md), [V02–V04 acceptance lanes](../verification/VER-2026-12-09-v02-v04-acceptance-lanes.md) |
| Scope | Independent code quality, contract compliance, XCFramework slice, and V01–V10 release-gate audit of `TagLibAudioMetadata` at `14e8d7c` with `TagLib 2.3.1-r3`. Excludes capable-host setuid execution, mutating calibration, sanitizer runs, real iOS device runtime, Xcode iOS Archive, and App Store Connect distribution. |

## Summary

This record is current for commit `14e8d7c16e628f38ae79c2f7e2b75432a2cd366b` and the pinned `TagLib 2.3.1-r3` XCFramework only.

- **Code quality conclusion (high confidence):** **Ready for acceptance testing (merge-candidate quality).** Independent source inspection and byte-level probes across the public Swift facade, Low-Level Objective-C++ bridge, transaction engines, and native storage formats found **zero confirmed functional, crash, hang, silent-data-loss, misleading-success, or rejected-valid-operation defects**. Every actionable maintainer decision in [REV-2026-12-08-gemini-0.8.4-disposition](../reviews/REV-2026-12-08-gemini-0.8.4-disposition.md#maintainer-decisions-for-repair-and-acceptance) is honored in the audited scope. Only two low-severity polish items (`F-01`, `F-02`) and one unreproduced low-severity static path-reopen risk (`F-03`) were identified.
- **Release acceptance conclusion (high confidence):** **Not yet accepted for release.** `V07` (public consumers), `V08` (macOS 13 arm64/x86_64 compile/link), `V09` (iOS 16 device/simulator compile/link), and `TagLib 2.3.1-r3` XCFramework slice/bundle inspection all passed at `14e8d7c`. However, the source-bound `V01`–`V06` and `V10` package gate lanes (`V01` capable-host privilege preflight, `V02` 45/45 calibration, `V03`/`V04` `scripts/validate-contracts.sh debug` and `release`, `V05` ASan, `V06` TSan, and `V10` acceptance record plus [Status](../../operations/STATUS.md) update) have not yet been executed and recorded for `14e8d7c` / `2.3.1-r3` (`F-04`).

## Scope and revision

- **Repository and revision:** `TagLibAudioMetadata`, branch `fix-and-rework`, commit `14e8d7c16e628f38ae79c2f7e2b75432a2cd366b` (333 tracked files). The working tree was clean before and after the audit (`git status --short` empty); all experimental builds and probes ran in an isolated scratch directory outside the repository.
- **Pinned binary dependency:** `TagLibAudioMetadataTagLib-2.3.1-apple-dynamic.xcframework.zip` from release tag `taglib-binary-2.3.1-r3`, SHA-256 checksum `91412f2b444baee4069a37eb38250d195e45e8a0ee629b50d437aa9fc2864aa5`, declared in [Package.swift](../../../Package.swift).
- **Exclusions:** `.local/` was not read. Capable-host setuid execution (`V01`), mutating calibration (`V02`), canonical signed `validate-contracts.sh` runs (`V03`/`V04`), ASan (`V05`), TSan (`V06`), upstream TagLib C++ source audit, macOS 13 / x86_64 runtime, real iOS device runtime, Xcode iOS Archive, App Store Connect distribution, and external fuzz/real-world corpora were not executed. Per the maintainer package gate, real iOS device runtime, Xcode iOS Archive, and App Store Connect distribution are outside release-gate scope.

## Method

1. Read `Package.swift`, the public Objective-C bridge header (`TagLibMetadataExtractor.h`), internal bridge header (`TagLibMetadataExtractor+Internal.h`), and the maintainer decisions in [REV-2026-12-08-gemini-0.8.4-disposition](../reviews/REV-2026-12-08-gemini-0.8.4-disposition.md#maintainer-decisions-for-repair-and-acceptance) before inspecting remediation and verification records.
2. Performed direct source inspection across `Sources/CTagLibBridge/`, `Sources/CTagLibBridgeInternalAPI/`, `Sources/TagLibAudioMetadata/`, `scripts/`, `.github/workflows/`, and current documentation.
3. Built and executed isolated adversarial probes in a separate scratch package exercising only public Swift facade and Low-Level bridge entry points, with independent raw-byte and native-frame inspection (ID3v2 frame parsing, raw marker byte scans after tracker erase and artwork replacement, trailing ID3v1/APEv2 byte equality, and `verifyAfterWrite: false` unchanged-byte checks).
4. Inspected all three slices of the cached `TagLib 2.3.1-r3` XCFramework with `plutil`, `lipo`, `vtool`, `otool -L`, modulemap checks, and license checks.
5. Executed the full strict Debug test suite (`-Xswiftc -warnings-as-errors -Xcc -Werror`), strict Release build, both isolated public consumer packages, all five minimum-platform compile/link triples (`V08`/`V09`), `scripts/check-docs.py`, `scripts/package_test_system.py`, `scripts/check-commit-messages.py --range origin/main..HEAD`, `scripts/calibrate-test-system.py --list`, and `python3 -m unittest discover -s scripts/tests`.
6. Cross-checked preliminary findings against historical records (`STATUS.md`, `REM-2026-12-10-gemini-f01-f19-repair-summary.md`, `REM-2026-12-11-focused-metadata-repairs.md`, `VER-2026-12-09-v02-v04-acceptance-lanes.md`) and challenged each candidate finding before finalizing.

## Findings

### F-01 — Stale calibration fault count (`41` vs `45`) in `DEVELOPMENT.md` and `ARCHITECTURE.md`

- **Severity:** Low
- **Confidence:** Confirmed
- **Status:** Open
- **Evidence:** [DEVELOPMENT.md](../../operations/DEVELOPMENT.md#test-gate-maintenance) (line 120) states *"requires a source-bound calibration result that killed all 41 review-defined faults"* and [ARCHITECTURE.md](../../explanation/ARCHITECTURE.md) (line 222) states *"killed the 41 review-defined faults"*. Running `python3 scripts/calibrate-test-system.py --list | wc -l` returns `45`, matching [Testing](../../operations/TESTING.md#independent-contract-system-2026-11-15-upgrade) and [Status](../../operations/STATUS.md). `scripts/check-docs.py` does not validate prose mutant counts.
- **Impact:** Operators and reviewers consulting `DEVELOPMENT.md` or `ARCHITECTURE.md` see an outdated mutant count (`41`) instead of the actual gate requirement (`45`).

### F-02 — `MetadataFileIdentity.read(at:)` omits a `url.isFileURL` check

- **Severity:** Low
- **Confidence:** Confirmed
- **Status:** Open
- **Evidence:** `MetadataFileIdentity.read(at:)` in `Sources/TagLibAudioMetadata/Storage/MetadataFileIdentity.swift` calls `Darwin.lstat(url.path, &information)` without checking `url.isFileURL`. An isolated probe passing `URL(string: "https://example.com" + existingMP3.path)!` observed `fileVersion(at:)` and `readSnapshot(from:)` throwing `TagLibManagerError.invalidFile`, while `readMetadataResult(from:)` and `probeFile(at:)` passed `MetadataFileIdentity.read(at:)` and failed later in the bridge with `TagLibManagerError.failedToReadWithUnderlying` (`Code=9200 "Metadata extraction requires a file URL"`).
- **Impact:** Minor error-case inconsistency across facade read entry points when a non-file URL's path happens to match a local file. No file data is read or leaked because the bridge rejects `!fileURL.isFileURL` before opening the file.

### F-03 — Check-then-open path reopen on read and internal inspection helpers under `TagLibBridgeMutex`

- **Severity:** Low
- **Confidence:** Unverified
- **Status:** Open
- **Evidence:** Static inspection of `Sources/CTagLibBridge/Internal/TLUnifiedExtraction.inc` (`primaryID3v2VersionAtURL`, `metadataProjectionsForURL`), `Sources/CTagLibBridge/Internal/TLRawInspection.inc` (`dumpMetadataTextFromURL`), and `Sources/CTagLibBridge/Internal/TLPropertyMapDelta.inc` (`wavInfoPropertyKeysAtURL`, `hasSecondaryLegacyTagAtURL`). All write preflights now use fd-backed `OpenTagLibPreflightStream` (`O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC`, `fstat(S_ISREG)`, zero FD leak across 300 writes), and static FIFO/symlink reads and writes reject in `0.01–0.03s`. However, these read and internal helpers still check `IsRegularFileAtURL` (or rely on a prior facade `lstat`) and reopen the path string under `TAGLIB_BRIDGE_SERIAL_GUARD()`. Not reproduced in runtime testing.
- **Impact:** Under an adversarial concurrent filesystem swap replacing a regular file with a FIFO between `lstat` and `open`, a thread could block holding the serialized `TagLibBridgeMutex` and stall unrelated TagLib operations.

### F-04 — Complete source-bound `V01`–`V10` package acceptance campaign not yet recorded for `14e8d7c` and `TagLib 2.3.1-r3`

- **Severity:** High (Release Acceptance Blocker; not a code defect)
- **Confidence:** Confirmed
- **Status:** Open
- **Evidence:** [Status](../../operations/STATUS.md) still records `0.8.4` (`5ec8ab9`, `TagLib 2.3.1-r2`) as the current release, `558df00` (`0.8.1`, Debug-only) as the latest accepted source, and `cd0fc70` as rejected. [REM-2026-12-11-focused-metadata-repairs](../remediation/REM-2026-12-11-focused-metadata-repairs.md) covers only `a501455` through `1f3590f` with filtered checks and predates `ce7d22b..14e8d7c`. While `V07`, `V08`, `V09`, and `2.3.1-r3` slice inspection passed at `14e8d7c`, `V01` (capable-host privilege check), `V02` (45/45 calibration bound to `14e8d7c`), `V03`/`V04` (`validate-contracts.sh debug` and `release`), `V05` (ASan), `V06` (TSan), and `V10` (acceptance record and `STATUS.md` update) remain unexecuted for `14e8d7c`.
- **Impact:** The branch cannot be declared release-accepted or tagged until the remaining source-bound `V01`–`V10` lanes pass and are recorded for the final merge/release candidate.

### Intentional limitations and maintainer-decision checks

Independent byte-level probes at `14e8d7c` confirmed that the implementation honors the documented contracts and maintainer decisions:

- **MOD read-only and tracker verified erase (`F-06`):** MOD rejects writes and erases cleanly (`unsupportedFormat` / `Code=11` / `Code=101`). Verified erase on `testAudioFile.xm`, `tracker-slots.s3m`, `tracker-slots.it`, and `tracker-message.it` cleared every seeded title, slot, and IT song-message byte on disk (0 leaked marker bytes) and reported only the unavoidable structural placeholders (`COMMENT`, `TITLE`, plus `TRACKERNAME` on S3M/IT).
- **ID3v1-only and APEv2-only MPEG promotion:** In ID3v1-only MPEG, Raw `DATE` retains TagLib's legacy year projection while Facade `basic.year` and `basic.date` remain distinct. On first promotion across `replaceScalar`, `replaceValues`, `structured`, `merge`, and frame-only `structured` writes, independent ID3v2 frame parsing confirmed distinct `TDRC`, `TXXX:DATE`, `TIT1`, and `TXXX:WORK` frames with byte-for-byte intact trailing 128-byte ID3v1 and APEv2 tags.
- **Explicit numeric zero clear (`F-05`):** `.integer(0)` cleared `trackTotal` while keeping `track` and `disc`/`discTotal`, and cleared the entire `disc` pair across MP3, M4A, FLAC, and WMA.
- **Basic artwork replace-all vs. unrelated preservation (`F-13`):** Byte-level scans across MP3, FLAC, M4A, and WMA confirmed unrelated Basic edits preserve multi-image collections, intentional Basic replacement removes all prior image bytes and writes the new image, and clearing removes all image bytes.
- **MP4 Store ID bounds and colon freeforms (`F-10`, `F-14`):** `plID = 3_000_000_000` (64-bit) and `atID = Int32.max` persisted; `atID = Int32.max + 1` rejected before mutation with unchanged bytes; colon-containing freeform keys round-tripped and deleted cleanly. The one-byte `stik` signed-wire observation and binary freeform inspection-only boundary remain documented.
- **Early WAV and ASF rejection (`F-03`, `F-09`):** Multi-value ASF `TITLE` and multi-value `info-only.wav` `ENCODING` rejected before mutation even with `verifyAfterWrite: false`, leaving file bytes unchanged.
- **Long filename staging (`F-08`) and ID3v2.3 NUL-terminated dates (`F-04`):** A 245-byte filename staged cleanly across Facade and Low-Level writes; Latin-1 NUL-terminated `TYER` and UTF-16 NUL-terminated `TDAT` survived an unrelated `applyMetadataPatch` while keeping `id3v2MajorVersion == 3`.

## Repairs or recommendations

No production code, test, or existing contract documentation was modified during this audit. Recommended follow-up before or during merge/release preparation:

1. **Required for release acceptance (`F-04`):** Run the complete source-bound `V01`–`V10` package gate on a capable host against the final candidate commit (`14e8d7c` or the follow-up commit if items 2–3 are applied first): `V01` host privilege test, `V02` `python3 scripts/calibrate-test-system.py --require-all-killed`, `V03`/`V04` `bash scripts/validate-contracts.sh debug` and `release`, `V05`/`V06` ASan and TSan, and `V10` acceptance record plus [Status](../../operations/STATUS.md) update.
2. **Recommended low-risk cleanup (`F-01`, `F-02`):** Update the stale `41` calibration mutant count to `45` in [DEVELOPMENT.md](../../operations/DEVELOPMENT.md#test-gate-maintenance) and [ARCHITECTURE.md](../../explanation/ARCHITECTURE.md), and add `guard url.isFileURL else { return nil }` in `MetadataFileIdentity.read(at:)`.
3. **Optional hardening (`F-03`):** Route `primaryID3v2VersionAtURL`, `wavInfoPropertyKeysAtURL`, `hasSecondaryLegacyTagAtURL`, and `metadataProjectionsForURL` through `OpenTagLibPreflightStream` to remove the remaining check-then-open window on read and internal inspection paths.

## Verification

| Check | Result | Counts / limits |
| --- | --- | --- |
| `python3 scripts/check-docs.py` | Pass | 85 Markdown files, relative links, anchors, and generated sections verified at `14e8d7c`. |
| `python3 scripts/package_test_system.py` | Pass | Public-surface, field-schema, capability, and catalog inventories consistent. |
| `python3 scripts/check-commit-messages.py --range origin/main..HEAD` | Pass | 88 commits checked, 0 errors, 0 warnings. |
| `python3 scripts/calibrate-test-system.py --list` | Pass (inventory only) | 45 mutants listed; calibration execution (`V02`) not run. |
| `python3 -m unittest discover -s scripts/tests` | Pass | 100/100 gate-policy tests passed in 134.0s. |
| Strict Release build (`swift build -c release -Xswiftc -warnings-as-errors -Xcc -Werror`) | Pass | 0 warnings (22.67s); compile only, does not replace `V04` Release test execution. |
| Full strict Debug `swift test` (`-Xswiftc -warnings-as-errors -Xcc -Werror`) | Pass except sandbox `V01` precondition | XCTest: 182/182 (2 reviewed opt-in skips, 0 failures). Swift Testing: 471/472 in 91 suites; sole issue is `CleanRoomPrivilegeTests.swift:16` (`chmod` setuid stripped by audit sandbox — sandbox precondition failure, not a capable-host test failure). Bare `swift test` does not substitute for `V03` `validate-contracts.sh debug`. |
| Isolated public consumers (`V07`, strict flags + `otool -L`) | Pass | `TagLibAudioMetadataConsumer` and `TagLibAudioMetadataLowLevelConsumer` built with 0 warnings, passed runtime checks, and linked `@rpath/TagLibAudioMetadataTagLib.framework/TagLibAudioMetadataTagLib`. |
| Minimum-platform compile/link (`V08` + `V09`, 5 triples) | Pass | `arm64-apple-macosx13.0` (6.88s), `x86_64-apple-macosx13.0` (9.80s), `arm64-apple-ios16.0` (8.54s), `arm64-apple-ios16.0-simulator` (8.63s), `x86_64-apple-ios16.0-simulator` (8.02s). Compile/link only; does not prove runtime on minimum OS or device. |
| `TagLib 2.3.1-r3` XCFramework slice inspection (`plutil`, `lipo`, `vtool`, licenses, modulemap) | Pass | All 3 slices (`macos-arm64_x86_64`, `ios-arm64`, `ios-arm64_x86_64-simulator`) verified: `MinimumOSVersion = 16.0` (iOS), `LSMinimumSystemVersion = 13.0` (macOS), `CFBundleSupportedPlatforms` (`iPhoneOS`, `iPhoneSimulator`, `MacOSX`), `LC_BUILD_VERSION` `minos 13.0`/`16.0`, module maps, and LGPL/MPL/Boost license texts present. |
| Isolated independent byte-level & API probes | Pass | Verified tracker erase zero-leak bytes (`XM`/`S3M`/`IT`), legacy MPEG promotion raw ID3v2 frames + intact trailing bytes, `F-05` zero clear, `F-10`/`F-14` MP4 Store IDs & colon freeforms, `F-13` Basic artwork bytes, `F-03`/`F-09` `verifyAfterWrite: false` rejections, `F-08` 245-byte filename staging, `F-04` ID3v2.3 NUL-terminated dates, and `F-02` non-file URL read behavior. |

### Review coverage record (333 tracked files)

| Area | Files | Coverage at `14e8d7c` |
| --- | ---: | --- |
| `Sources/CTagLibBridge/` | 24 | Direct source inspection of `TLBridgeTransactions.mm`, `TLFormatRegistry.mm`, `TagLibMetadataExtractor.h`, `TLMetadataCore.inc`, `TLASFTextWrites.inc`, `TLTrackerCommentWrites.inc`, `TLPropertyMapCodec.inc`, `TLPropertyMapDelta.inc`, `TLRawBridgeOperations.inc`, `TLStructuredMutation.inc`, `TLWriteBridgeOperations.inc`, `TLUnifiedExtraction.inc`, `TLRawInspection.inc`; compiled across 5 platform triples and exercised via tests and probes. |
| `Sources/CTagLibBridgeInternalAPI/` | 2 | Full review of `TagLibMetadataExtractor+Internal.h`. |
| `Sources/TagLibAudioMetadata/` | 23 | Direct source inspection of `14e8d7c` changes (`RawMetadataPatch.swift`, `TagLibMetadataManager+Structured.swift`, `TagLibMetadataManager+Verification.swift`, `TagLibMetadataManager+Write.swift`) plus `MetadataFileTransaction.swift`, `MetadataFileIdentity.swift`, `MP4MetadataEditor.swift`, `MetadataNumberInventory.swift`, `MetadataAudioContentIdentity.swift`, `MetadataNativePlanning.swift`, `ID3v23DateSafety.swift`, `FormatCapability.swift`, `MetadataWriteContract.swift`, `MetadataSnapshot.swift`, `MetadataProjectionReader.swift`, `TagLibMetadataManager.swift`, `TrackerCommentSlots.swift`, `MetadataSnapshotPatch.swift`, `TagLibMetadataManager+Read.swift`. |
| `Tests/` | 146 | Full execution (182 XCTest + 472 Swift Testing) plus direct inspection of `F09LegacyYearTests.swift`, `F12NonregularReadTests.swift`, `ASFOrderedTextTests.swift`, `MPEGSecondaryAPEv2Tests.swift`, `ReviewNativeContainerTests.swift`, `ContractClaimsTests.swift`. |
| `scripts/` | 34 | Executed `check-docs.py`, `package_test_system.py`, `check-commit-messages.py`, `calibrate-test-system.py --list`, and 100 tests in `scripts/tests`; inspected `validate-contracts.sh` and `taglib-binary-version.env`. |
| `docs/` | 90 | Inspected `REV-2026-12-08-gemini-0.8.4-disposition.md`, `TESTING.md`, `DEVELOPMENT.md`, `INSTALLATION.md`, `MIGRATION.md`, `STATUS.md`, `BRIDGE.md`, `TRANSACTIONS.md`, `records/README.md`, `REM-2026-12-10-gemini-f01-f19-repair-summary.md`, `REM-2026-12-11-focused-metadata-repairs.md`, `VER-2026-12-09-v02-v04-acceptance-lanes.md`; ran `check-docs.py` across all 85 Markdown files. |
| `IntegrationTests/` | 3 | Rebuilt and executed both standalone public consumers in isolation with strict flags and `otool -L`. |
| `ThirdParty/` | 3 | Inspected `TagLib 2.3.1-r3` XCFramework slices, plists, architectures, `LC_BUILD_VERSION`, module maps, and license texts; upstream TagLib C++ implementation evaluated black-box only. |
| `.github/` and root files | 8 | Reviewed `Package.swift`, `CHANGELOG.md`, `.github/workflows/ci.yml`, `.github/workflows/taglib-binary-release.yml`, and `AGENTS.md`; hosted CI runners not executed. |

## Remaining limitations

- **Unexecuted acceptance lanes:** `V01` (capable-host setuid privilege test), `V02` (45/45 mutation calibration), `V03`/`V04` (signed `validate-contracts.sh debug` and `release`), `V05` (ASan), `V06` (TSan), and `V10` (acceptance record and `STATUS.md` update) remain required before release tagging.
- **Sanitizer and upstream dependency boundary:** When `V05` (ASan) and `V06` (TSan) are run, they instrument the package's Swift and Objective-C++ targets (`TagLibAudioMetadata`, `CTagLibBridge`, `CTagLibBridgeInternalAPI`, and `TagLibAudioMetadataTests`), while the prebuilt `TagLib 2.3.1-r3` XCFramework is not sanitizer-instrumented and is evaluated black-box.
- **Out-of-gate environments:** Runtime execution on macOS 13, x86_64 macOS, real iOS 16+ devices, Xcode iOS Archive, App Store Connect / Transporter, and external real-world or fuzz corpora were not performed.

## References

- Commits: `14e8d7c` fix: verify native MPEG fields after legacy promotion; `301a666` fix: preserve explicit dates on first MPEG write; `1d08126` fix: reject file URLs without filesystem paths; `3e7bd4e` fix: avoid following links during format probes; `ad1f034` fix: preserve field owners when promoting MPEG tags; `5f654c7` fix: preserve independent ASF attribute identities; `ce7d22b` fix: validate write targets before preflight parsing
- Manifest and pin: [Package.swift](../../../Package.swift), [taglib-binary-version.env](../../../scripts/taglib-binary-version.env)
- Current documentation: [Testing](../../operations/TESTING.md), [Status](../../operations/STATUS.md), [Development](../../operations/DEVELOPMENT.md), [Installation](../../operations/INSTALLATION.md), [Transactions](../../explanation/TRANSACTIONS.md), [Bridge reference](../../reference/BRIDGE.md)
- Related records: [REV-2026-12-08-gemini-0.8.4-disposition](../reviews/REV-2026-12-08-gemini-0.8.4-disposition.md), [REM-2026-12-10-gemini-f01-f19-repair-summary](../remediation/REM-2026-12-10-gemini-f01-f19-repair-summary.md), [REM-2026-12-11-focused-metadata-repairs](../remediation/REM-2026-12-11-focused-metadata-repairs.md), [VER-2026-12-09-v02-v04-acceptance-lanes](../verification/VER-2026-12-09-v02-v04-acceptance-lanes.md)
