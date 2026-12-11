# Mapping test acceptance

Mapping conformance requires executable field-operation evidence. Registry membership, documentation agreement and a successful aggregate test count do not establish independent persistence.

The current gate requires the sparse-state matrices below, the complete contract inventory, the 45-mutant calibration and the framework floors described in [Testing](TESTING.md). The `0.8.5` release source declares 37 contracts, 92 scenarios (88 metadata plus four audit), 915 public-surface rows, 63 adapters, 100 Python policy regressions and 45 calibration mutants, with floors of 181 XCTest and 327 Swift Testing declarations in 56 suites; it declares 472 Swift Testing declarations in 91 suites and has no canonical gate result. The `0.8.4` release source declared 37 contracts, 82 scenarios, 914 public-surface rows, 98 policy regressions and 41 mutants; it also has no full gate result. The post-`0.8.4` source `a84e23d` passed the complete Debug and Release campaigns with 37 contracts, 92 scenarios (88 metadata plus four audit), 915 public-surface rows, 63 adapters, 100 policy tests, 45/45 mutants, 182 XCTest and 449 Swift Testing declarations in 87 suites; it does not cover the later commits through `14e8d7c`. The latest recorded package-only run for the release source is in [Status](STATUS.md); the `0.8.0` release line remains a separate historical acceptance, and `0.8.1` is the latest pre-`0.8.4` package-only Debug acceptance.

The tagged `0.7.3` gate was smaller: the sparse-state matrices below, all prior matrices, at least 158 XCTest / 179 Swift Testing declarations, and 24 policy regressions. Its latest recorded run is in [Status](STATUS.md) and the [state-coverage record](../records/remediation/REM-2026-11-11-state-coverage.md). Those runs were on the pre-merge branch; release preparation changes documentation only, and no full accepted gate was rerun on the exact `0.7.3` release commit. For historical comparison, the repair line included in `0.7.2` recorded 158 XCTest declarations (156 passed, two existing opt-in skips) and 165 Swift Testing declarations in 36 suites, with both Debug and Release accepted under expanded filesystem access; that line had 22 policy regressions. Those release-line counts do not certify `0.7.3`. The environment-dependent privilege test remains mandatory.

## Required layers

1. `MappingContractCoverageTests` checks registry structure, aliases and capabilities. These tests remain useful but are not codec conformance evidence.
2. `SemanticLifecycleMatrixTests` freezes literal expected field/native identities outside the runtime registry. Its inventory accounts for all 100 public field keys: 88 independently specified MP4 fields plus 12 explicit specialized/API/read-only/unsupported decisions. New enum keys without a decision fail the inventory assertion. Existing schemas must not regenerate these expectations automatically to make failures pass.
3. Every field × operation is a separate parameterized case with its own temporary fixture. The 88 MP4 fields produce 264 set/replace/remove cases; native structured setup makes Replace/Remove independent of a broken semantic Set. Another 88 cases reject incorrect value kinds while checking that a valid companion field cannot partially commit. `IndependentMP4Probe` reads ISO BMFF bytes directly, including qualified freeform mean/name identities and numeric payloads; it does not use TagLib or the bridge to verify the destination. Every non-target ilst item payload and every mdat payload must remain byte-identical. Unknown multi-value metadata is also seeded and preserved.
4. The existing Content Group regression independently seeds native sibling arrays and covers all three owners with siblings absent/present. Dates, shared number pairs, comments, artwork, raw/structured operations and native collection semantics retain their specialized suites.
5. Unsupported/read-only/role-qualified MP4 typed writes must throw a validation error before any byte change. Other transaction, stale-version, privilege, raw-array, same-file concurrency and audio-content tests remain required.

Literal native expectations were initially transcribed from the mapping contract's documented targets. The document tables are generated from production, so this is not an external certification of their correctness. The behavioral and byte-level assertions add independence from the production encoder/decoder; future mapping changes require explicit review of the test contract. The MP4 atom reader is a deliberately limited test oracle, not a general media parser.

## Numbering intent acceptance

`AutomaticNumberingTests` and `NumberingContractRepairTests` bind the `0.8.1` numbering behavior to native oracles rather than the package reader. The intent matrix covers five formats (`m4a`, `mp3`, `flac`, `ogg`, `wv`) × two surfaces (facade, direct bridge) × two groups × three requests (omitted total, explicit zero, positive total) over an existing total: 60 cells, each checking the edited group, the untouched group and audio equality. A parallel 30-cell facade matrix runs with verification disabled. Recovery/opaque/retirement/ID3 sequences cover strict recovery, conflicting namespaces, malformed multi-value evidence, exact error identity, byte equality on rejection, selected-group retirement, unchanged-value selection, `nil`-disc non-selection, one-stage saves, full replacement over ambiguity, ID3 `5/0` reopen plus title-only preservation and total-only follow-up, and zero-padded text.

`ContractNumberIntentTests` adds six contract scenarios. Ten targeted calibration mutants were added across the two repairs: three automatic-resolution mutants cover omitted selected-group retirement, guessed opaque siblings and canonical authority; seven intent-repair mutants cover Swift/MP4/PropertyMap explicit zero, convenience retirement, opaque recovery, ID3 explicit-zero parsing and a weakened contract assertion. The required-test inventory and assertion budgets bind these declarations and case minima so a suite banner cannot substitute for them. These are bounded format/state subsets, not a complete field × format × tag-version cross-product. See [Testing](TESTING.md#numbering-acceptance-regressions) and [REM-2026-11-17-numbering-contract-repairs](../records/remediation/REM-2026-11-17-numbering-contract-repairs.md).

## Cross-format native matrices

`FLACSemanticLifecycleTests` covers 30 fields × three independent operations. `IndependentFLACProbe` reads native Vorbis Comment entries directly, retaining duplicate values and whitespace, and compares all non-target comments, non-padding metadata-block payloads and complete audio bytes. Vendor text and padding are not treated as immutable audio evidence.

`ID3SemanticLifecycleTests` covers 22 fields × three operations on MP3 with explicitly seeded ID3v2.4. `IndependentID3Probe` preserves qualified TXXX identities, exact non-target frames and the entire bytes after the tag. It intentionally rejects other tag versions, compression/unsynchronization and unsupported text encodings; those are coverage limits rather than guessed interpretations.

`NativeProbeContractTests` checks MP4 extended-size/zero-size atoms, malformed lengths and missing freeform identities, and the FLAC/ID3 readers against handcrafted known byte vectors, duplicate comments, truncated lengths and unsupported headers. `ReviewNativeContainerTests` now reuses the shared qualified MP4 parser instead of maintaining a second atom walker; its original native/audio preservation assertions remain active.

## Basic and additional-container matrices

`BasicIntegrityMatrixTests` exercises both Basic entry points independently: 14 ID3 date-array cases across MP3/AAC/WAV/AIFF/TTA/DSF/DSDIFF, six APE-family cases and two FLAC cases. Existing malformed values, duplicates and whitespace must survive an unrelated title edit. Four Ogg Basic cases additionally use independent packet/comment decoding. All cases use fresh fixtures.

`AdditionalContainerLifecycleTests` adds 30 fields × three operations for each APE/WavPack/Musepack fixture (270 cases) and Ogg Vorbis/Opus (180). Native APE Album Artist/Remixer expectations are `ALBUM ARTIST`/`MIXARTIST`, distinct from their Xiph and engine spellings. Independent item/comment readers compare non-target metadata and audio payloads.

`ID3ContainerLifecycleTests` adds 22 fields × three operations × six containers (396 cases): AAC, WAV, AIFF, TTA, DSF and DSDIFF. Its independent reader locates native ID3 tags using container lengths/chunks and compares exact frame payloads and audio bytes. `ASFNativeLifecycleTests` adds seven independent native attributes × three operations (21 cases), including both encoder owners, dates, Content Group and ARTISTS.

The MP4 pair matrix checks 32767/32768/65535 across semantic, Basic, structured and low-level writers (12 cases), validating both unsigned native pair components and Basic readback. A separate regression requires standalone Date and Content Group verification mismatches to be detected. `AuditProbeTests` retains all 24 original regressions/controls.

## Known limits

These are explicit field subsets, not the complete field × format × tag-version cross-product. The systematic lifecycle and sparse-state evidence covers 88 MP4 fields, 30 FLAC fields, 30 APE/Xiph fields per tested container, 22 ID3v2.4 fields per tested container and seven ASF attributes. The MP4 editor and `ilst` byte-preservation paths are covered by `MP4MetadataEditorTests` against constructed and committed layouts; they do not enumerate every external MP4 writer, atom layout, locale/type combination or size boundary. Raw whole-map replacement, all multi-value/domain-grammar combinations, uncommon variants and every native binary structure are not universally covered. Ogg packet probes do not certify CRC/stream synchronization or codec validity. ID3 frame probes intentionally reject unsupported flags/encodings. Generic textual samples test storage; they do not define UUID/ISRC/ReplayGain validation policy. Minimum-platform, sanitizer and device jobs are separate evidence.

## Mixed-framework gate

Use `bash scripts/validate-contracts.sh debug` and `bash scripts/validate-contracts.sh release` for complete acceptance (including source-bound canonical calibration). No filter/skip arguments are accepted. The lane sets `TAGLIB_DISABLE_MANIFEST_SANDBOX=1`; a direct inner-gate run in a restricted environment may need the same setting, which must be stated in the evidence. Logs and `summary.json` are retained under ignored `.build/test-evidence`.

Both XCTest and Swift Testing must complete and pass. The only permitted skips are the two exact existing optional XCTest class/method identities. Missing framework summaries, any failed named test, unexpected skips, nonzero runner status and output-format changes fail acceptance. Named test evidence is mandatory for all 24 audit regressions/controls, all lifecycle matrices, Basic preservation, pair boundaries, native-probe vectors, the 17 named `MP4MetadataEditorTests` regressions, and every contract scenario. Parameterized counts cannot shrink: 264 MP4, 90 FLAC, 66 MP3/ID3, 396 additional ID3-container, 270 APE, 180 Ogg, 21 ASF, 88 wrong-kind and five unavailable-field cases. Suite banners alone never establish execution.

Both configurations compile Swift/C tests and production with warnings as errors. Production and test compilation has no deprecation-warning exception in the current source; obsolete compatibility APIs and their compile-only tests have been removed. The current policy suite has 100 tests (98 at the `0.8.4` release source) and includes missing matrices/oracles/adapters, case-count shrinkage, exact skip identities, stale or mixed evidence, named failure detection, and the numbering assertion budgets. The unchanged privilege rejection test must run; an environment-precondition failure remains a red gate.

CI uses these same Debug/Release gates. No reproduced defect may be deleted, skipped, marked expected failure or hidden by changing a literal expected native identity to match a broken implementation.

## Sparse-state and write-surface acceptance

The [state-coverage repair record](../records/remediation/REM-2026-11-11-state-coverage.md) supersedes the release-line coverage counts above. Tests do not import AudioMator. Native expectations are literal test-owned identities; oracles parse saved bytes without the bridge.

| Mandatory named matrix | Cases | Assertion |
| --- | ---: | --- |
| `textLifecyclePreservesEveryDatePresenceState` | 114 | MP4 Comment/Lyrics × 16 presence masks plus three malformed/multivalue profiles × three operations |
| `everyFieldPreservesAllSiblingDateStates` | 4128 | All 88 MP4 fields × applicable sibling-date masks × three operations; the edited date's presence belongs to the operation |
| `everyFieldPreservesAllOtherPresentOwners` | 264 | All 88 native owners coexist; only the requested owner may change |
| `unrelatedWriteSurfacesPreserveDateState` | 176 | 16 MP4 date masks × 11 write surfaces |
| `nativeTextLifecycleAcrossSparseContainerStates` | 1248 | MP3/AAC/WAV/AIFF/TTA/DSF/DSDIFF/FLAC/Vorbis/Opus/APE/WavPack/Musepack × 16 masks × Comment/Lyrics × three operations |
| `publicWriteSurfacesPreserveSparseNativeOwners` | 2080 | The same 13 containers × 16 masks × ten applicable write surfaces |
| `asfPublicWriteSurfacesPreserveSparseDateOwners` | 80 | Eight supported date masks × ten public write surfaces; independent Content Description and attribute oracle |
| `asfCustomFieldLifecycleOwnsOnlyItsCaseAliases` | 24 | Native custom-field set/replace/remove across all eight masks, reconciling only the edited case aliases |
| `allAttributeOwnersAcrossDatePresenceStates` | 168 | Seven ASF native fields × eight supported date masks × three operations; ASF RELEASEDATE remains unsupported |

The 11 surfaces are typed patch, custom-field delta, raw delta, scalar/array raw merge, array raw replacement, structured properties, native MP4 atom, Basic update/replacement, and low-level model read/modify/write. Cross-container and ASF tests cover all except the MP4-only atom surface. The ASF Content Description reader has literal wire vectors and malformed-input bounds tests. Target values, unchanged native owner presence/absence, unknown arrays, duplicates, whitespace and audio are compared independently. Lifecycle operations use new files; documented set→replace→clear app journeys are separate state-machine tests.

Gate evidence must include these named functions, their complete minimum case counts, their inventory assertions, all declared catalog scenarios and all previous required tests. Policy tests tamper with each new matrix's count and execution evidence.

This finite suite does not establish every field × format × tag version × malformed input × API combination. Unsupported layouts must reject safely; unexercised codecs, encodings and operating systems remain explicit limits. Sanitizers, external decoders, device/minimum-OS runtime and embedding-app acceptance are separate evidence.

Each state matrix verifies its seed through the independent native reader before invoking the writer. Presence, literal date values and all-present MP4 sibling values must match the test-owned input; a silently incomplete fixture is a failed case. The gate JSON retains actual and minimum named case counts for review.

## Selective-extraction acceptance

The `0.8.1` source retains every prior matrix and requires all three `SelectiveExtractionTests` methods by exact class/name. All 32 option masks must match full extraction across 19 fixtures and three rich copies, with every Basic carrier property, raw/structured values, direct single-view APIs and complete read immutability checked. Zero-mask invalid inputs and low-level mutation rejection are mandatory. The `0.8.1` contract lane had 81 scenarios, 97 policy regressions and 23 calibration mutants. The previous `0.8.0` source used 274 Swift Testing declarations in 51 suites, 75 scenarios, 92 policy regressions and 13 mutants. Projection equivalence does not replace independent native mapping or transaction evidence.

## Diagnostic remediation gate

All 13 `RemediationPreservationTests` methods are required by exact XCTest class/method identity. They cover low-level model preservation, native ASF repeated updates/advisory aliases, unknown advisory codes, APE release projections, Basic number-text consistency, legacy date rejection/preservation, direct bridge rejection and the central facade date guard. Gate-policy tests remove each method's evidence and require rejection. The artwork clear regression independently requires absence of the MP4 `covr` atom. These tests complement the native field matrices; they do not establish the complete format/version/value/API cross-product.
