# V02-V04 acceptance lanes on the post-0.8.4 repair candidate

| Field | Value |
| --- | --- |
| Record ID | `VER-2026-12-09-v02-v04-acceptance-lanes` |
| Type | Verification |
| Date | `2026-12-09` |
| Status | Final |
| Examined revision | `cd0fc70c4be54326a85fd74ea58727a2f6d2d881` on `fix-and-rework`; V02 calibration `V02-20261209T145111Z`; V03 Debug `V03-20261209T150004Z`; V04 Release `V04-20261209T150521Z` |
| Branch | `fix-and-rework` |
| Environment | macOS 27.2.1 arm64; Xcode 27.2; Swift 6.4.2; pinned TagLib 2.3.1-r2 XCFramework; full-access host path for the setuid/setgid privilege precondition |
| Supersedes | `none` |
| Superseded by | `none` |
| Related records | [Gemini 0.8.4 session prompts](../reviews/REV-2026-12-08-gemini-0.8.4-session-prompts.md), [Gemini 0.8.4 disposition](../reviews/REV-2026-12-08-gemini-0.8.4-disposition.md), [Gemini 0.8.4 audit](../audits/AUD-2026-12-08-gemini-0.8.4.md) |
| Scope | Execute V02 complete mutation calibration, V03 canonical Debug gate and V04 canonical Release gate on one frozen candidate. V01, V05-V10, sanitizer lanes, consumer builds, minimum-platform builds, iOS Archive, App Store and distribution validation are excluded. |

> **Addenda:** The V01 host-privilege preflight is appended below as
> "V01 host privilege preflight (2026-12-09)". V05-V10 are appended as
> "V05 to V10 verification lanes (2026-12-10)". The original V02-V04 scope and
> verdict remain unchanged; the addenda record later lanes on the same source
> tree and are part of this record's committed evidence.

## Summary

V02 passed: the complete calibration for the frozen candidate `cd0fc70`
reported **45/45 mutants killed**, passing initial and final controls,
`source_restored: true`, and no errors from the gate's calibration verifier.
The calibration artifact is reusable only for that candidate, source hash and
mutant definition set.

V03 and V04 both completed their builds and full test campaigns, but both were
**rejected** by the same mandatory Swift Testing assertion:
`encoderOwnersDoNotConsumeEachOthersLegacyStorage` at
`NativeOwnershipFollowupTests.swift:84`. Removing `encodedBy` from an MP4 file
whose `----:com.apple.iTunes:ENCODING` freeform has two values projects
`encoderSettings` as `"Settings"` instead of `"Settings; second"`.

The candidate is therefore not accepted. The failure is a public read-projection
regression, not a calibration, manifest or host-privilege failure. No
production or test source was changed by V02-V04, and no repair is claimed in
this record. Confidence is high for the observed counts and failure; the
source-level cause is supported by diff inspection but was not confirmed by
reverting the suspect commit.

## Scope and revision

The tested revision is commit `cd0fc70c4be54326a85fd74ea58727a2f6d2d881` on
`fix-and-rework`. The worktree was clean before and after the campaign. The
source hash used by the manifest and calibration was
`e1d8c9b64ec41da241411b285ce3a03bcc2d0ed64c3bde8cfaeae4c703cc45d7`.
The mutant definition file was `scripts/calibration-mutants.json` with 45
unique IDs and definition hash
`5d61862ce4c96bf4c67298c65bfac44a781006e7f420bba067179a851eb095cf`.

V02's calibration SHA-256 was
`f775f0f3f277a7fff38f712ec4ceabe746960e782d8e95e5c303fc707181cdb7`.
V03 and V04 reused that exact file through `TAGLIB_CALIBRATION_RESULT`; both
gates reported `calibration_errors: []` and a calibration source hash equal to
the campaign source hash. No production, test, catalog or configuration file
changed during the campaign.

The raw artifacts are local `.build` evidence, not part of this documentation
commit:

- V02: `.build/acceptance-evidence/V02-20261209T145111Z/` and
  `.build/test-calibration/V02-20261209T145111Z/calibration.json`.
- V03: `.build/acceptance-evidence/V03-20261209T150004Z/` and
  `.build/test-evidence/debug-V03-20261209T150004Z/`.
- V04: `.build/acceptance-evidence/V04-20261209T150521Z/` and
  `.build/test-evidence/release-V04-20261209T150521Z/`.

The V01 host-privilege evidence used for the access decision is at
`.build/acceptance-evidence/V01-20261209T130836/`; V01 was not re-executed as
part of this record.

## Method

V02 used the repository's complete calibration runner:

```sh
python3 scripts/calibrate-test-system.py --require-all-killed \
  --run-id V02-20261209T145111Z
```

The runner copied the tracked package into an isolated workspace, copied the
pinned TagLib artifact cache, built the actual package test target with
`-Xswiftc -warnings-as-errors -Xcc -Werror`, ran the unmutated controls, applied
each anchored mutant only inside the copy, and required a named behavioral
failure plus the declared witness for a kill. It saved `calibration.json` after
each mutant and re-ran the controls after the last mutant.

V03 and V04 used the frozen calibration and the canonical contract lane:

```sh
TAGLIB_CALIBRATION_RESULT="$PWD/.build/test-calibration/V02-20261209T145111Z/calibration.json" \
TAGLIB_EVIDENCE_ID=V03-20261209T150004Z \
TAGLIB_DISABLE_MANIFEST_SANDBOX=1 \
bash scripts/validate-contracts.sh debug
```

```sh
TAGLIB_CALIBRATION_RESULT="$PWD/.build/test-calibration/V02-20261209T145111Z/calibration.json" \
TAGLIB_EVIDENCE_ID=V04-20261209T150521Z \
TAGLIB_DISABLE_MANIFEST_SANDBOX=1 \
bash scripts/validate-contracts.sh release
```

The lane ran 100 Python policy regressions, the package test-system inventory
reconciliation, the calibration identity check, a before/after manifest pair,
the complete strict test campaign, and the exact scenario/assertion-budget
summary. No filters or shards were supplied. The build and tests ran with the
pinned binary target and `--disable-sandbox --disable-keychain --disable-netrc`.

The environment's workspace-write path strips setuid/setgid bits
(`privilege-probe.txt`: `4644 -> 644`, `2644 -> 644`, `6644 -> 644`). V01
established that the authorized full-access host path preserves those bits and
that the unchanged privilege regression passes there. V03/V04 therefore ran
through the full-access host path; the privilege test executed without a
recorded failure.

After V03 failed, a focused development run reproduced the same test in
isolation:

```sh
swift test --disable-sandbox --disable-keychain --disable-netrc -c debug \
  -Xswiftc -warnings-as-errors -Xcc -Werror \
  --filter encoderOwnersDoNotConsumeEachOthersLegacyStorage
```

The source-level diagnosis used `git show 1f55ca7`, `git blame` on the test,
and inspection of `TagLibMetadataManager+Read.swift` (`mp4Text` at line 203,
`freeformAliasText` at line 230, encoder-settings projection at line 380).
No revert experiment, external corpus tool, sanitizer, or cross-machine run was
used.

## Findings

### F-01 - V02 complete calibration accepted for the frozen candidate

- **Severity:** Informational
- **Confidence:** Confirmed
- **Status:** Confirmed
- **Evidence:** `calibration.json` reported `acceptance: accepted`; 45 expected
  and 45 reported mutant IDs; every row had `status: killed`,
  `build_exit_status: 0`, `exit_status: 1`, `named_failure: true`,
  `restored: true`, and a matching activation witness. The initial and final
  controls passed (`build_exit_status`, `exit_status`,
  `final_build_exit_status`, `final_exit_status` all `0`; named tests passed).
  `source_restored: true`. The gate verifier
  (`summarize-test-run.py:verify_calibration`) returned `errors: NONE` for the
  candidate commit and source hash. The run took 6 min 12 s and exited `0`.
- **Impact:** V03 and V04 could reuse the complete calibration without a
  subset or claim-blessing exception. Any later change under the manifest roots,
  including `docs/`, changes the source hash and invalidates that reuse.

### F-02 - V03 and V04 reject on MP4 multi-value encoder-settings projection

- **Severity:** High (acceptance blocker)
- **Confidence:** Confirmed for the failure; high-confidence source diagnosis
- **Status:** Open
- **Evidence:** The Debug summary reported 182 XCTest executed, 2 allowlisted
  skips, 0 XCTest failures; 400 Swift Testing declarations in 80 suites with 1
  issue; 92 expected and 92 observed contract scenarios; `accepted: false`;
  `runner_exit_status: 1`. The Release summary reported the same counts and
  failure. The only named failure in both logs was
  `encoderOwnersDoNotConsumeEachOthersLegacyStorage` at
  `NativeOwnershipFollowupTests.swift:84`:
  `after.encoderSettings == "Settings; second"` was false and the observed value
  was `"Settings"`. The focused run exited `1` with one test and one issue in
  0.054 s.
  The test writes `----:com.apple.iTunes:ENCODING` with
  `["Settings", "second"]`, then removes `encodedBy`. Commit `1f55ca7` (R01)
  changed the MP4 encoder-settings read from
  `mp4Text("----:com.apple.iTunes:ENCODERSETTINGS") ??
  mp4Text("----:com.apple.iTunes:ENCODING")` to
  `freeformAliasText(["ENCODERSETTINGS", "ENCODING"])`. `mp4Text` joins all
  values with `"; "`; `freeformAliasText` returns only `atom.values.first`.
  With `©too` removed, the projection therefore returns only `"Settings"`.
  The independent native-item equality assertion at line 85 recorded no issue,
  so the on-disk freeform was not consumed.
- **Impact:** The public `encoderSettings` read loses the second value of a
  multi-value MP4 freeform. V03 and V04 are not accepted, and V05-V10 cannot be
  accepted on this candidate. The minimal repair consistent with the existing
  mandatory test is to preserve canonical-alias precedence while restoring the
  multi-value join (and audit other fields moved from `mp4Text` to
  `freeformAliasText`). If first-value-only is the intended contract instead,
  the public documentation and the test must change together. Either path
  requires a new commit and a fresh V02 calibration before V03/V04 are rerun.

### F-03 - Calibration count text is stale at the candidate

- **Severity:** Low
- **Confidence:** Confirmed
- **Status:** Open
- **Evidence:** `docs/operations/TESTING.md` line 24 calls the lane a
  "41-defect calibration" and line 50 says the current set declares "41
  independently defined faults". The same page's required-count lines 19 and 81
  say 45, matching `scripts/calibration-mutants.json` and the gate. Commit
  `2c17dc6` added four mutants and updated two counts but not these two
  sentences.
- **Impact:** Documentation understates the mutant set by four. There is no
  runtime effect, but the text should be reconciled to 45. A documentation-only
  change alters the manifest source hash, so it should be made with the repair
  or after the source-bound lanes; V02 must be rerun for any later candidate.

## Repairs or recommendations

No production, test, fixture or configuration repair was made in V02-V04; the
candidate remained frozen throughout.

1. Repair F-02 in the MP4 read projection. Restore the previous multi-value
   join for encoder settings while keeping the canonical-alias order introduced
   by R01, or explicitly change the public contract and the mandatory test.
   Audit the other fields that moved from `mp4Text` to `freeformAliasText`
   (`publisher`, `content group`, `work`, `media type`, iTunes IDs) for the same
   multi-value loss. Keep the existing
   `encoderOwnersDoNotConsumeEachOthersLegacyStorage` regression, and add any
   missing field-specific cases if the audit changes other projections.
2. Commit the repair on a new candidate. Re-run V02 complete calibration; the
   V02 artifact in this record is not reusable after the repair because the
   commit and source hash would change, and any mutant-definition edit would
   also change the definition hash. Then re-run V03 and V04, followed by
   V05-V10.
3. Reconcile F-03 by changing the two stale "41" references to 45 in the
   appropriate documentation change. Do not treat the current text as a count
   of executed mutants.
4. Do not create a release tag, publish a binary, or claim package acceptance
   for `cd0fc70`. Release and publication remain maintainer-owned.

## Verification

| Check | Result | Counts / limits |
| --- | --- | --- |
| V02 complete calibration | **passed / accepted** | 45/45 mutants killed; 37 filters; initial and final controls passed; all restorations and `source_restored` true; exit `0`; 6 min 12 s |
| V03 canonical Debug | **rejected** | exit `1`; 100 policy tests passed; inventory consistent; 182 XCTest (2 allowlisted skips, 0 failures); 400 Swift Testing declarations in 80 suites (1 issue); 92/92 scenarios; `accepted: false` |
| V04 canonical Release | **rejected** | same counts and same single failure; exit `1`; `accepted: false` |
| Focused reproduction | **reproduced** | 1 test, 1 issue, 0.054 s, exit `1`; `NativeOwnershipFollowupTests.swift:84` |
| Calibration reuse check | **passed** | `calibration_errors: []` in both gates; calibration source hash equals campaign source hash |
| Manifest before/after | **passed** | identical source/commit; `manifest_errors: []`; worktree clean at start and end |
| Host privilege precondition | **passed with full access** | V01 evidence plus the current `privilege-probe.txt`; setuid/setgid stripped under workspace-write |
| ASan, TSan, consumers, minimum platforms, iOS Archive, distribution | **not run** | Outside V02-V04; V05-V10 remain unexecuted |

The two skipped XCTest cases are the documented opt-ins:
`ExternalCorpusPreservationTests.testTrackMutationPreservesOtherVisiblePropertiesInExternalCorpus`
and
`SnapshotThroughputBenchmarkTests.testOptInIndependentFileSnapshotThroughput`.
Both summaries reported `unexpected_skips: []` and `swift_testing_skips: []`.
The gate's `framework_errors` contains one entry about a missing final
completion summary; it is caused by the failed run appending
`Note: Some test targets reported failures:` after the completion line, not by
a second test failure.

Both V03 and V04 are runtime test campaigns, not compile-only evidence. They
establish that the current test suite executes and that the named assertion
fails in both configurations. They do not establish that the rest of the
suite proves interoperation with external applications.

## Remaining limitations

- The candidate is not accepted. V03 and V04 are rejected, and no V05-V10
  evidence exists for `cd0fc70`.
- The source-level cause in F-02 is an inference from the `1f55ca7` diff and
  the test's data flow. No revert or mutant experiment was run to prove that
  restoring the join alone makes the test pass.
- The raw `.build` logs, scenarios and calibration JSON are local coordinates,
  not durable repository content. The campaign summary in this record is the
  committed evidence; a clean clone will not contain the raw logs.
- V02 calibration proves that the 45 declared representative faults are
  detected by the current tests. It does not prove that other defects would be
  caught, nor that the precompiled upstream TagLib binary is correct.
- The two opt-in XCTest skips were not executed; they cover the external
  preservation corpus and the throughput benchmark, not this acceptance lane.
- No sanitizer, standalone consumer, minimum-platform, iOS Archive, App Store,
  distribution or cross-machine run was performed.
- This record and the index/open-register edits are documentation-only and
  follow the tested candidate. The tested evidence remains bound to
  `cd0fc70`; the record commit is not a new candidate and its source hash is
  not the V02 calibration source hash.

## References

- Tested candidate: `cd0fc70c4be54326a85fd74ea58727a2f6d2d881` - `test: order
  raw cross-format checks first`
- Suspect read path: `1f55ca7` - `fix: prefer native MP4 owners over freeform
  aliases`; `Sources/TagLibAudioMetadata/TagLibMetadataManager+Read.swift:230`
  (`freeformAliasText`) and `:380` (encoder-settings projection)
- Existing regression: `Tests/TagLibAudioMetadataTests/Integration/NativeOwnershipFollowupTests.swift:73`
  - `encoderOwnersDoNotConsumeEachOthersLegacyStorage`; introduced in
  `98e5b65` - `fix: repair native ownership and MP4 movement writes`
- Calibration count update: `2c17dc6` - `test: extend non-MP4 contract
  coverage`; [current testing guide](../../operations/TESTING.md)
- Current behavior docs: [Reading guide](../../guide/READING.md),
  [Writing guide](../../guide/WRITING.md)
- Related records: [session prompts](../reviews/REV-2026-12-08-gemini-0.8.4-session-prompts.md),
  [disposition](../reviews/REV-2026-12-08-gemini-0.8.4-disposition.md),
  [audit](../audits/AUD-2026-12-08-gemini-0.8.4.md)
- Evidence coordinates: `.build/acceptance-evidence/V02-20261209T145111Z/`,
  `.build/acceptance-evidence/V03-20261209T150004Z/`,
  `.build/acceptance-evidence/V04-20261209T150521Z/`,
  `.build/test-calibration/V02-20261209T145111Z/calibration.json`,
  `.build/test-evidence/debug-V03-20261209T150004Z/`,
  `.build/test-evidence/release-V04-20261209T150521Z/`

## Addendum - V01 host privilege preflight (2026-12-09)

This addendum records the V01 host-privilege preflight that was run before the
V02-V04 campaign on the same frozen candidate. It does not change the V02-V04
verdict or the existing findings; it supplies the process and evidence behind
the host-access decision already referenced in this record.

### Candidate and environment

- Candidate: `cd0fc70c4be54326a85fd74ea58727a2f6d2d881`
- Worktree: clean at V01 start; no source, test or documentation changes were
  made by V01.
- Host: macOS 27.2.0 on arm64; Xcode 27.2; Swift 6.4.2.
- Successful host path: `/Users/lloyd/Developer/Xcode/TagLibAudioMetadata`.
- Evidence directory: `.build/acceptance-evidence/V01-20261209T130836/`.

### Preflight observations

Under the workspace-write sandbox, `chmod` returned success for the requested
modes but the resulting `st_mode & 0o7777` was always `0644`:

```text
workspace and /tmp:
4644 -> 0644
2644 -> 0644
6644 -> 0644
```

With full-access host execution in the repository workspace, the requested
setuid/setgid modes were preserved:

```text
4644 -> 4644
2644 -> 2644
6644 -> 6644
```

The same full-access probe found that direct `/tmp` files did not reliably
preserve setgid (`2644 -> 644`, `6644 -> 4644`), so the successful regression
used the repository workspace rather than direct `/tmp` files.

Evidence files:

- `preflight-workspace.log`
- `preflight-tmp.log`
- `preflight-full-access-python.log`
- `environment.txt`

### Repository regression

The unchanged existing test was run in the restricted sandbox:

```sh
swift test --disable-sandbox --disable-keychain --disable-netrc \
  --filter CleanRoomPrivilegeTests
```

Result: exit `1`, at `CleanRoomPrivilegeTests.swift:16:21`:

```text
before.st_mode & 0o7777 == permissions
observed 420 (0644), requested 2468 (04644)
```

This is the known host-sandbox precondition failure, not a production defect.
The test assertion was not weakened or skipped.

The same command was retried with full host access:

```sh
swift test --disable-sandbox --disable-keychain --disable-netrc \
  --filter CleanRoomPrivilegeTests
```

Result: exit `0`, one test passed:

```text
Test privilegedFilesRejectBeforeCloneInBothTransactionEngines() passed
1 test passed
```

Evidence files:

- `privilege-regression.log`
- `privilege-regression.status`
- `privilege-regression-full-access.log`
- `privilege-regression-full-access.status`

### Interpretation and limits

V01 establishes that the candidate's unchanged privilege regression passes on
a host path that preserves setuid/setgid bits, and that the restricted sandbox
cannot satisfy the test's precondition. This supports the V02-V04 full-access
host decision recorded above; V01 was not re-executed during V02-V04.

V01 did not run the full contract lane, calibration, sanitizers, release gate,
consumers, minimum-platform builds, iOS Archive, App Store or distribution
validation. Its result is host-specific and is not evidence that every sandbox
or filesystem preserves privilege bits.

## Addendum - V05 to V10 verification lanes (2026-12-10)

This addendum records the V05-V10 lanes requested after the V02-V04 record. It
does not change the V02-V04 verdict: the source candidate remains
`cd0fc70c4be54326a85fd74ea58727a2f6d2d881` and F-02 remains open. Where this
addendum says that V05-V10 were executed, it supersedes only the earlier
statements that those lanes were unexecuted; it does not reinterpret them.

### Candidate, environment and limits

- Source-bound candidate: `cd0fc70c4be54326a85fd74ea58727a2f6d2d881`.
- V05-V09 execution commit: `e953ee6cc904b45df0b58696b31b95addf8577fa`,
  a documentation-only V01 addendum on top of `cd0fc70`. Production, tests,
  fixtures and catalog are unchanged, but the documentation change alters the
  manifest source hash. V05-V09 are therefore reported as direct lane evidence
  for the same source tree, not as source-hash-interchangeable with the V02
  calibration artifact for `cd0fc70`.
- Host: macOS 27.2.0 arm64; Xcode 27.2; Swift 6.4.2. ASan and TSan ran with
  full host access so the privilege regression precondition was not stripped
  by the workspace sandbox.
- Pinned binary: TagLib 2.3.1-r2 XCFramework.

Evidence directories:

- V05: `.build/acceptance-evidence/V05-20261210T024246Z/`
- V06: `.build/acceptance-evidence/V06-20261210T024817Z/`
- V07: `.build/acceptance-evidence/V07-20261210T025234Z/`
- V08: `.build/acceptance-evidence/V08-20261210T025519Z/`
- V09: `.build/acceptance-evidence/V09-20261210T025620Z/`
- V10: `.build/acceptance-evidence/V10-20261210T025724Z/`

### Method and results

#### V05 - AddressSanitizer

```sh
swift test --disable-sandbox --disable-keychain --disable-netrc \
  --sanitize=address
```

- Exit: `1`; log `asan.log`.
- 400 tests in 80 suites; one issue:
  `NativeOwnershipFollowupTests.encoderOwnersDoNotConsumeEachOthersLegacyStorage`
  at line 84, the same F-02 projection failure (`"Settings"` instead of
  `"Settings; second"`).
- No `ERROR: AddressSanitizer` or `SUMMARY: AddressSanitizer` diagnostic was
  found.
- Instrumentation boundary: the pinned precompiled TagLib XCFramework is not
  ASan-instrumented; package Swift/Objective-C++ code is instrumented.

#### V06 - ThreadSanitizer

```sh
swift test --disable-sandbox --disable-keychain --disable-netrc \
  --sanitize=thread
```

- Exit: `1`; log `tsan.log`.
- 400 tests in 80 suites; the same F-02 failure at line 84.
- No `WARNING: ThreadSanitizer` or `SUMMARY: ThreadSanitizer` diagnostic was
  found.
- Instrumentation boundary: the pinned precompiled TagLib XCFramework is not
  TSan-instrumented; package Swift/Objective-C++ code is instrumented.

#### V07 - Standalone public consumers

```sh
bash scripts/validate-consumers.sh
```

- Exit: `0`; log `consumers.log`.
- `TagLibAudioMetadata consumer OK: real facade write/native/audio/stale checks`
- `TagLibAudioMetadata low-level consumer OK: real bridge write/native/audio checks`
- Both consumers used the declared public products, without `@testable` access.

#### V08 - Minimum macOS platform builds

```sh
SDK_PATH=$(xcrun --sdk macosx --show-sdk-path)
swift build --disable-keychain --disable-netrc \
  --triple arm64-apple-macosx13.0 --sdk "$SDK_PATH" \
  --scratch-path .build/v08-full-arm64
swift build --disable-keychain --disable-netrc \
  --triple x86_64-apple-macosx13.0 --sdk "$SDK_PATH" \
  --scratch-path .build/v08-full-x86_64
```

- Restricted-sandbox attempts failed before compilation with
  `sandbox-exec: sandbox_apply: Operation not permitted`; full-access retries
  exited `0` for both architectures.
- Verified objects:
  - arm64: `platform MACOS`, `minos 13.0`
  - x86_64: `platform MACOS`, `minos 13.0`
- These are compile/link checks. The minimum-build commands do not add the
  repository's strict warning flags; the separate strict build remains the
  warning gate. No minimum-OS runtime was exercised.

#### V09 - Minimum iOS platform builds

```sh
IPHONE_SDK=$(xcrun --sdk iphoneos --show-sdk-path)
SIM_SDK=$(xcrun --sdk iphonesimulator --show-sdk-path)
swift build --disable-keychain --disable-netrc \
  --triple arm64-apple-ios16.0 --sdk "$IPHONE_SDK" \
  --scratch-path .build/v09-device
swift build --disable-keychain --disable-netrc \
  --triple arm64-apple-ios16.0-simulator --sdk "$SIM_SDK" \
  --scratch-path .build/v09-sim-arm64
swift build --disable-keychain --disable-netrc \
  --triple x86_64-apple-ios16.0-simulator --sdk "$SIM_SDK" \
  --scratch-path .build/v09-sim-x86_64
```

- Exit: `device=0`, `sim-arm64=0`, `sim-x86_64=0`.
- Verified objects:
  - device arm64: `platform IOS`, `minos 16.0`
  - simulator arm64: `platform IOSSIMULATOR`, `minos 16.0`
  - simulator x86_64: `platform IOSSIMULATOR`, `minos 16.0`
- Binary identity: the current pinned TagLib 2.3.1-r2 XCFramework was used
  as-is; no candidate binary was approved or substituted.
- These are compile/link checks, not device, simulator-runtime, Archive or
  distribution evidence.

#### V10 - Independent acceptance

V10 is **rejected / candidate not accepted**.

- V05 and V06 reproduce F-02; they add no sanitizer finding but cannot override
  the V03/V04 failure.
- V07 passes both consumers.
- V08 and V09 pass their compile/link checks under the documented triples.
- F-02 remains open in the public MP4 encoder-settings projection. No production
  or test repair was made in V05-V10, and no release tag or binary publication
  is justified.
- V10 does not accept the candidate on the strength of V07-V09. The source-bound
  V03/V04 gates remain the deciding evidence, and they rejected `cd0fc70`.
- F-03 (stale "41-defect calibration" text in `docs/operations/TESTING.md`
  lines 24 and 50) remains an open documentation issue; V02-V04 already recorded
  it. It is not repaired by this addendum.

### Verification summary

| Lane | Result | Evidence |
| --- | --- | --- |
| V05 ASan full suite | **rejected** | exit `1`; 400 tests/80 suites; one F-02 issue; no ASan diagnostic |
| V06 TSan full suite | **rejected** | exit `1`; 400 tests/80 suites; one F-02 issue; no TSan diagnostic |
| V07 public consumers | **passed** | exit `0`; facade and low-level consumers OK |
| V08 macOS 13 arm64/x86_64 | **passed compile/link** | exit `0` both; objects `MACOS`/`minos 13.0` |
| V09 iOS 16 device/simulator | **passed compile/link** | exit `0` all three; objects `IOS`/`IOSSIMULATOR` `minos 16.0` |
| V10 acceptance | **rejected** | F-02 open; candidate not accepted |

### Remaining limitations

- V05/V06 ran on `e953ee6`, a documentation-only descendant of `cd0fc70`;
  their manifest source hash is not identical to the V02 calibration hash.
- The pinned TagLib XCFramework is not sanitizer-instrumented, so ASan/TSan
  do not cover upstream TagLib internals.
- V08/V09 are compile/link evidence only. No minimum-OS runtime, iOS device,
  simulator runtime, Archive, App Store, Transporter, distribution or
  cross-machine validation was performed.
- F-02 remains the acceptance blocker. Any repair changes the source hash and
  requires a fresh V02 calibration followed by V03/V04 and, where applicable,
  V05-V10.
