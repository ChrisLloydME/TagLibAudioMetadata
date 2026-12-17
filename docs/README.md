# Documentation hub

This directory is the maintained documentation for `TagLibAudioMetadata`. The current pages describe the `0.8.7` release source, with [release-specific changes](operations/MIGRATION.md) tracked in Migration. The latest published release is `0.8.7` (2026-12-17), which recovers `BasicMetadata.duration` from validated audio frames and Ogg page/granule continuity for native FLAC and Ogg FLAC streams with an unknown `STREAMINFO` sample count while retaining mapping contract 2.2 and the TagLib 2.3.1-r3 binary. The `0.8.7` release source is `6ae1ff6`, the last code and test commit; later release preparation changes documentation only. The previous release, `0.8.6` (tag `0.8.6`, release source `6d5dbf3`, matching accepted campaign source `91bf130`), added `MetadataSnapshot.numberingInventory`, extended opt-in encoded audio-content identity, and introduced unknown-sample-count FLAC handling, exact MP4 semantic removals, canonical freeform precedence and pinned-directory commits. Earlier releases are `0.8.5` (tag `0.8.5`, release source `14e8d7c`), which moved to TagLib 2.3.1-r3 and changed tag ownership, legacy promotion, write validation, preservation, erase and reader behavior; `0.8.4` (tag `ff49c1f`), which added the public native MP4 editor and byte-preserving `ilst` writes with the TagLib 2.3.1-r2 binary; `0.8.3` (tag `ebd21c7`), which corrected Store ID validation and preservation; `0.8.2` (tag `6b03cb9`), which fixed MP4 diagnostic formatting; `0.8.1` (tag `b8ed547`), which changed numbering behavior; and `0.8.0` (tag `9e986eb`), the explicitly breaking release. Historical evidence lives under [records](records/README.md).

The source code, `Package.swift`, and the test target are the final authority for behavior and dependency identity. Generated reference pages are views of that source. If a current document and the code disagree, the code wins and the document must be fixed. If a historical record and current behavior disagree, the record is still correct for its revision.

## Release boundary

| Item | State |
| --- | --- |
| Latest published release | `0.8.7`, tag `0.8.7`, declared 2026-12-17 |
| Release source | `6ae1ff6`, the last code and test commit; later release preparation changes documentation only |
| Current source | `0.8.7` release source |
| Latest accepted source | `91bf130` (tree `6d5dbf3`, `0.8.6` release source): canonical Debug lane and 45/45 calibration accepted; no Release, ASan, TSan, consumer or platform campaign recorded, and no separate campaign is recorded for `0.8.7` (`6ae1ff6`) |
| Latest complete package campaign | `a84e23d` (Debug, Release, 45/45 calibration, ASan, TSan, consumers, five platform builds, privilege regression); it does not cover later commits |
| Previous release | `0.8.6`, tag `0.8.6`, declared 2026-12-16; release source `6d5dbf3` |
| Package release tags after 0.8.7 | None. The separate binary tag `taglib-binary-2.3.1-r3` is not a package release. |
| Published binary identity | `0.8.7`, `0.8.6` and `0.8.5` use TagLib 2.3.1-r3 (checksum `91412f2b444baee4069a37eb38250d195e45e8a0ee629b50d437aa9fc2864aa5`); `0.8.4` used r2. |
| Documentation scope | Current `0.8.7` release source, the latest published release boundary, and [consumer-visible changes](operations/MIGRATION.md) |
| Install target | `0.8.7` for production |

Version `0.8.7` is a behavior update over `0.8.6`. It validates complete FLAC frames and Ogg page/granule continuity to recover `BasicMetadata.duration` for native FLAC and Ogg FLAC streams with an unknown (`0`) `STREAMINFO` sample count, rejecting truncated or corrupt streams fail-closed. It removes no public signature and keeps mapping contract `AM-TLAM-MAPPING-2.2`, every registered native target and the TagLib 2.3.1-r3 binary. No separate acceptance campaign is recorded for the `0.8.7` release source `6ae1ff6`; the latest canonical-Debug-accepted source is `0.8.6` campaign source `91bf130` (tree `6d5dbf3`), and the latest complete package campaign accepted `a84e23d`, which does not cover later commits. See [Migration](operations/MIGRATION.md#migrating-from-0-8-6-to-0-8-7), [Reading metadata](guide/READING.md#read-structured-metadata), [Status](operations/STATUS.md) and the [changelog](../CHANGELOG.md). Version `0.8.6` added `MetadataSnapshot.numberingInventory`, expanded opt-in encoded audio-content identity, accepted FLAC unknown sample counts with zero technical duration, verified exact MP4 semantic removals, preferred canonical freeforms in Basic reads and pinned commits to the validated parent directory. Version `0.8.5` moved to TagLib 2.3.1-r3 and changed tag ownership, legacy promotion, write validation, preservation, erase and reader behavior. Version `0.8.4` added the native MP4 editor and byte-preserving `ilst` replay. Version `0.8.3` corrected Store ID validation and preservation. Version `0.8.2` fixed MP4 diagnostic formatting. Version `0.8.1` added automatic numbering resolution, group-scoped private-provenance retirement, authoritative explicit-zero totals and fail-closed opaque recovery. Version `0.8.0` remains the breaking release that removed compatibility-only API and added stricter write validation, selective I/O and the independent contract test system; read [Migration](operations/MIGRATION.md#migrating-from-0-7-3-to-0-8-0) when coming from `0.7.x`. For documentation that matches an earlier release, read the repository at that tag; the tag is the release boundary.

## Reading paths

### I am updating from 0.8.6

1. [Migration](operations/MIGRATION.md#migrating-from-0-8-6-to-0-8-7) — recovered duration and stream-wide validation for unknown-sample-count native FLAC and Ogg FLAC.
2. [Reading metadata](guide/READING.md#read-structured-metadata) — frame/CRC/Ogg-page recovery behavior and I/O cost.
3. [Status](operations/STATUS.md) — release boundary, recorded evidence, and its limits.
4. [Changelog: 0.8.7](../CHANGELOG.md#0-8-7-2026-12-17) — the itemized release changes.

### I am updating from 0.8.5

1. [Migration](operations/MIGRATION.md#migrating-from-0-8-6-to-0-8-7) — the 0.8.7 unknown-sample-count FLAC duration recovery and validation.
2. [Migration](operations/MIGRATION.md#migrating-from-0-8-5-to-0-8-6) — the 0.8.6 snapshot numbering inventory, FLAC sample-count, MP4 removal, pinned-directory commit and audio-identity changes and migration actions.
3. [Audio-content continuity](explanation/AUDIO_CONTENT_CONTINUITY.md) — supported layouts, hashing rules and unavailable-layout behavior.
4. [Status](operations/STATUS.md) — release boundary, recorded evidence, and its limits.
5. [Changelog: 0.8.6](../CHANGELOG.md#0-8-6-2026-12-16) — the itemized 0.8.6 release changes.

### I am updating from 0.8.4

1. [Migration](operations/MIGRATION.md#migrating-from-0-8-6-to-0-8-7) — the 0.8.7 unknown-sample-count FLAC duration recovery and validation.
2. [Migration](operations/MIGRATION.md#migrating-from-0-8-5-to-0-8-6) — the 0.8.6 snapshot numbering inventory, FLAC sample-count, MP4 removal, pinned-directory commit and audio-identity changes.
3. [Migration](operations/MIGRATION.md#migrating-from-0-8-4-to-0-8-5) — the 0.8.5 binary, ownership, write, erase and reader changes and migration actions.
4. [Preservation](explanation/PRESERVATION.md) — native-owner, PropertyMap replay and MP4 `ilst` preservation rules.
5. [Field-level write validation](reference/WRITE_VALIDATION.md) — per-key, per-format accepted input and rejection rules.
6. [Status](operations/STATUS.md) — release boundary, recorded evidence, and its limits.

### I am adopting the package

1. [Getting started](guide/GETTING_STARTED.md) — requirements, first read, first verified patch.
2. [Installation](operations/INSTALLATION.md) — products, binary identity, embedding, signing.
3. [Reading metadata](guide/READING.md) — snapshots, Basic, raw, structured.
4. [Writing metadata](guide/WRITING.md) — typed patches, Basic, raw, structured, erase.
5. [Capabilities](guide/CAPABILITIES.md) — declared format and field support.
6. [Formats](reference/FORMATS.md) — generated matrix and container limits.

### I am updating from 0.8.3

1. [Migration](operations/MIGRATION.md#migrating-from-0-8-6-to-0-8-7) — the 0.8.7 unknown-sample-count FLAC duration recovery and validation.
2. [Migration](operations/MIGRATION.md#migrating-from-0-8-5-to-0-8-6) — the 0.8.6 snapshot numbering inventory, FLAC sample-count, MP4 removal, pinned-directory commit and audio-identity changes.
3. [Migration](operations/MIGRATION.md#migrating-from-0-8-4-to-0-8-5) — the 0.8.5 binary, ownership, write, erase and reader changes.
4. [Migration](operations/MIGRATION.md#migrating-from-0-8-3-to-0-8-4) — the 0.8.4 MP4 editor and preservation changes and migration actions.
5. [Writing](guide/WRITING.md#edit-native-mp4-fields-and-raw-properties-together) — the native-plus-raw MP4 editor transaction.
6. [Preservation](explanation/PRESERVATION.md#mp4-ilst-byte-preservation) — byte-preserving `ilst` replay and fail-closed rejection.
7. [Status](operations/STATUS.md) — release boundary, recorded evidence, and its limits.

### I am updating from 0.8.2

1. [Migration](operations/MIGRATION.md#migrating-from-0-8-6-to-0-8-7) — the 0.8.7 unknown-sample-count FLAC duration recovery and validation.
2. [Migration](operations/MIGRATION.md#migrating-from-0-8-5-to-0-8-6) — the 0.8.6 snapshot numbering inventory, FLAC sample-count, MP4 removal, pinned-directory commit and audio-identity changes.
3. [Migration](operations/MIGRATION.md#migrating-from-0-8-4-to-0-8-5) — the 0.8.5 binary, ownership, write, erase and reader changes.
4. [Migration](operations/MIGRATION.md#migrating-from-0-8-3-to-0-8-4) — the 0.8.4 MP4 editor and preservation changes.
5. [Migration](operations/MIGRATION.md#migrating-from-0-8-2-to-0-8-3) — the 0.8.3 Store ID validation change and migration actions.
6. [Native Store ID ranges](reference/MAPPING_SPEC.md#6-mp4-exclusive-and-gated-matroska-identities) — text-backed and MP4 atom limits.
7. [Status](operations/STATUS.md) — release boundary, recorded evidence, and its limits.

### I am updating from 0.8.1

1. [Migration](operations/MIGRATION.md#migrating-from-0-8-6-to-0-8-7) — the 0.8.7 unknown-sample-count FLAC duration recovery and validation.
2. [Migration](operations/MIGRATION.md#migrating-from-0-8-5-to-0-8-6) — the 0.8.6 snapshot numbering inventory, FLAC sample-count, MP4 removal, pinned-directory commit and audio-identity changes.
3. [Migration](operations/MIGRATION.md#migrating-from-0-8-4-to-0-8-5) — the 0.8.5 binary, ownership, write, erase and reader changes.
4. [Migration](operations/MIGRATION.md#migrating-from-0-8-3-to-0-8-4) — the 0.8.4 MP4 editor and preservation changes.
5. [Migration](operations/MIGRATION.md#migrating-from-0-8-2-to-0-8-3) — the 0.8.3 Store ID validation change and migration actions.
6. [Migration](operations/MIGRATION.md#migrating-from-0-8-1-to-0-8-2) — the 0.8.2 diagnostic text change and snapshot actions.
7. [Reading raw metadata](guide/READING.md#read-raw-metadata) — the MP4 ItemMap display format.
8. [Status](operations/STATUS.md) — release boundary, recorded evidence, and its limits.

### I am updating from 0.8.0

1. [Migration](operations/MIGRATION.md#migrating-from-0-8-6-to-0-8-7) — the 0.8.7 unknown-sample-count FLAC duration recovery and validation.
2. [Migration](operations/MIGRATION.md#migrating-from-0-8-5-to-0-8-6) — the 0.8.6 snapshot numbering inventory, FLAC sample-count, MP4 removal, pinned-directory commit and audio-identity changes.
3. [Migration](operations/MIGRATION.md#migrating-from-0-8-4-to-0-8-5) — the 0.8.5 binary, ownership, write, erase and reader changes.
4. [Migration](operations/MIGRATION.md#migrating-from-0-8-3-to-0-8-4) — the 0.8.4 MP4 editor and preservation changes.
5. [Migration](operations/MIGRATION.md#migrating-from-0-8-2-to-0-8-3) — the 0.8.3 Store ID validation change.
6. [Migration](operations/MIGRATION.md#migrating-from-0-8-0-to-0-8-1) — the 0.8.1 numbering behavior changes and their migration actions.
7. [Migration](operations/MIGRATION.md#migrating-from-0-8-1-to-0-8-2) — the 0.8.2 diagnostic text change.
8. [Status](operations/STATUS.md) — the latest canonical Debug evidence, the latest complete package campaign, and their limits.
9. [Write semantics](explanation/PRESERVATION.md#number-pairs-and-native-bounds) — automatic resolution, explicit-zero intent and provenance retirement.
10. [Testing](operations/TESTING.md), [Mapping test acceptance](operations/MAPPING_TEST_STRATEGY.md) — the expanded contract lane and current evidence.
11. [Engineering record](records/remediation/REM-2026-11-17-numbering-contract-repairs.md) — the repair campaign and finding dispositions.

### I am updating from 0.7.3

1. [Migration](operations/MIGRATION.md#migrating-from-0-7-3-to-0-8-0) — the 0.7.3-to-0.8.0 removals, behavior changes and migration actions.
2. [Migration](operations/MIGRATION.md#migrating-from-0-8-0-to-0-8-1), [0.8.2](operations/MIGRATION.md#migrating-from-0-8-1-to-0-8-2), [0.8.3](operations/MIGRATION.md#migrating-from-0-8-2-to-0-8-3), [0.8.4](operations/MIGRATION.md#migrating-from-0-8-3-to-0-8-4), [0.8.5](operations/MIGRATION.md#migrating-from-0-8-4-to-0-8-5), [0.8.6](operations/MIGRATION.md#migrating-from-0-8-5-to-0-8-6) and [0.8.7](operations/MIGRATION.md#migrating-from-0-8-6-to-0-8-7) — the later numbering, diagnostic, Store ID, editor, preservation, binary, reader, removal, commit, audio-identity and FLAC duration-recovery changes.
3. [Status](operations/STATUS.md) — release boundary, recorded gates, and the limits of that evidence.
4. [Write semantics](explanation/PRESERVATION.md) — native-owner, PropertyMap replay and MP4 `ilst` preservation rules.
5. [Testing](operations/TESTING.md), [Mapping test acceptance](operations/MAPPING_TEST_STRATEGY.md) — contract-gate requirements and current evidence.
6. [Engineering records](records/README.md) — the 2026-11-15 write-contract and contract-system campaigns, the 2026-11-16 automatic-numbering amendment, and the 2026-11-17, 2026-11-29, 2026-12-11 and 2026-12-16 repairs and verification.

### I am implementing an editor

1. [Manager API](reference/API.md) — generated signatures for `TagLibMetadataManager`.
2. [Model reference](reference/MODELS.md) — every public value, schema, numbering, and error type.
3. [Field reference](reference/FIELDS.md) — keys, native targets, typed-patch policy.
4. [Writing](guide/WRITING.md#edit-native-mp4-fields-and-raw-properties-together) — the native-plus-raw MP4 editor transaction.
5. [Field-level write validation](reference/WRITE_VALIDATION.md) — per-key, per-format accepted input and rejection rules.
6. [Write semantics](explanation/PRESERVATION.md) — omission, preservation, verification, erase.
7. [Transactions](explanation/TRANSACTIONS.md) — staging, durability, concurrency.
8. [Audio-content continuity](explanation/AUDIO_CONTENT_CONTINUITY.md) — guarded rebases, if needed.

For the normative mapping policy, read the [mapping contract](reference/MAPPING_SPEC.md). The [native mapping matrix](reference/MAPPING_MATRIX.md) is generated from `MetadataMappingCatalog.swift`, the executable source of truth for semantic-to-native targets.

### I am maintaining the package

1. [Architecture](explanation/ARCHITECTURE.md) — modules, flows, invariants, source and test layout.
2. [Development](operations/DEVELOPMENT.md) — change workflow, documentation pipeline, release, binary maintenance.
3. [Commit messages](operations/COMMIT_MESSAGES.md) — the subject and body contract every commit follows, with examples and a checker.
4. [Testing](operations/TESTING.md) — commands, CI, opt-ins, evidence limits.
5. [Mapping test acceptance](operations/MAPPING_TEST_STRATEGY.md) — lifecycle and sparse-state matrices, contract inventory, gate policy, coverage limits.
6. [Status](operations/STATUS.md) — latest observed validation state.
7. [Migration](operations/MIGRATION.md) — deprecations and behavioral changes.
8. [Engineering records](records/README.md) — past investigations and open findings.

## Release contents

Version `0.8.7` is the latest published release. Each row links to its own evidence, and the migration guides own the consumer-visible deltas.

| Change | What it covers | Evidence |
| --- | --- | --- |
| **`0.8.7`** Unknown-count FLAC duration recovery | Recovers `BasicMetadata.duration` for unknown-sample-count native FLAC and Ogg FLAC from validated complete frames, CRC-8/CRC-16, standalone Ogg BOS identification, Ogg page CRC-32, packet continuation and granule progression; no separate acceptance campaign recorded | [Migration](operations/MIGRATION.md#migrating-from-0-8-6-to-0-8-7), [Reading metadata](guide/READING.md#read-structured-metadata), [Status](operations/STATUS.md), [changelog](../CHANGELOG.md#0-8-7-2026-12-17) |
| **`0.8.6`** FLAC sample counts, MP4 removals, snapshot inventory, pinned commits and audio identities | FLAC/Ogg FLAC unknown STREAMINFO sample count with technical duration zero after framing validation; exact MP4 semantic removals and canonical freeform precedence; `MetadataSnapshot.numberingInventory`; standardized destination and pinned-directory `renameat` commits; expanded encoded audio-content identity for ID3v2-prefixed FLAC, MPEG, MP4 AAC/ALAC and Ogg Vorbis/Opus; calibration build cleanup | [Migration](operations/MIGRATION.md#migrating-from-0-8-5-to-0-8-6), [Status](operations/STATUS.md), [changelog](../CHANGELOG.md#0-8-6-2026-12-16), [debug acceptance record](records/verification/VER-2026-12-16-debug-gate.md) |
| **`0.8.5`** ownership, write boundaries and r3 binary | r3 binary; authoritative tag ownership and read precedence; legacy promotion and date preservation; primary ID3v2.2/TrueAudio v2.3 rejection; MP4 integer bounds; structured, WAV, ASF and tracker write validation; native ID3/FLAC/XM erase; read and staging hardening | [Migration](operations/MIGRATION.md#migrating-from-0-8-4-to-0-8-5), [Status](operations/STATUS.md), [changelog](../CHANGELOG.md#0-8-5-2026-12-11), [acceptance record](records/verification/VER-2026-12-11-post-0.8.4-gate.md) |
| **`0.8.4`** MP4 metadata editor and preservation | Native projection and one version-guarded transaction for the 15 writable non-PropertyMap MP4 atoms plus raw deltas; untouched `ilst` bytes, locales, duplicates and order are preserved or the save rejects; projected-key freeform reconciliation and non-canonical alias rejection | [Migration](operations/MIGRATION.md#migrating-from-0-8-3-to-0-8-4), [Writing](guide/WRITING.md#edit-native-mp4-fields-and-raw-properties-together), [changelog](../CHANGELOG.md#0-8-4-2026-11-30), [remediation record](records/remediation/REM-2026-11-29-mp4-editor-preservation.md) |
| **`0.8.3`** Store ID validation | Destination-native Store ID widths: full text-backed IDs, 64-bit MP4 Album/Catalog atoms, and the 32-bit MP4 Artist/Genre bound; no public signature, mapping or binary change | [Migration](operations/MIGRATION.md#migrating-from-0-8-2-to-0-8-3), [changelog](../CHANGELOG.md), [native Store ID ranges](reference/MAPPING_SPEC.md#6-mp4-exclusive-and-gated-matroska-identities) |
| **`0.8.2`** MP4 diagnostic formatting | Native-type dispatch for MP4 ItemMap diagnostic values, with cover image count and per-image byte sizes; no public signature, mapping or binary change | [Migration](operations/MIGRATION.md#migrating-from-0-8-1-to-0-8-2), [changelog](../CHANGELOG.md), [raw metadata output](guide/READING.md#read-raw-metadata) |
| Breaking API cleanup and selective I/O | Removed compatibility-only API, explicit storage/read/model boundaries, projection skipping and measured I/O profiles | [Migration](operations/MIGRATION.md#migrating-from-0-7-3-to-0-8-0), [architecture record](records/remediation/REM-2026-11-14-package-architecture.md) |
| Public write-contract repairs (F-01…F-15) | Shared destination validation, owner preservation, legacy-read and container-route repairs | [Remediation record](records/remediation/REM-2026-11-15-public-write-contract.md), [acceptance record](records/verification/VER-2026-11-15-public-write-release-acceptance.md) |
| Independent contract test system | Public-surface inventory, contract catalog, adapters, native oracles, calibration and the canonical acceptance lane | [Implementation record](records/verification/VER-2026-11-15-package-test-system.md), [acceptance record](records/remediation/REM-2026-11-15-test-system-acceptance.md) |
| **`0.8.1`** numbering repairs | Automatic track/disc resolution, selected-group provenance retirement, explicit-zero intent and opaque-recovery rejection; 36 contracts, 81 scenarios and 23 mutants | [Migration](operations/MIGRATION.md#migrating-from-0-8-0-to-0-8-1), [repair record](records/remediation/REM-2026-11-17-numbering-contract-repairs.md), [status](operations/STATUS.md) |

The assignment plans that authorized this work, including the 2026-11-15 write-contract and contract-system assignments, are preserved under [assignments](records/assignments/README.md). They are historical instructions, not current contracts or a live backlog.

## Document map

| Topic | Canonical document | Owns | Does not cover |
| --- | --- | --- | --- |
| Project introduction | [README](../README.md) | Purpose, requirements, install command, first examples. | Detailed contracts. |
| Release history | [CHANGELOG](../CHANGELOG.md) | Per-release additions, changes and fixes. | Current behavior contracts or migration actions. |
| Navigation and ownership | This hub | Reading paths, document map, evidence vocabulary. | Technical behavior. |
| Getting started | [guide/GETTING_STARTED.md](guide/GETTING_STARTED.md) | First read, first patch, next steps. | Complete signatures or edge cases. |
| Reading | [guide/READING.md](guide/READING.md) | Snapshot, Basic, raw, structured reads, versions, extraction options. | Write semantics. |
| Writing | [guide/WRITING.md](guide/WRITING.md) | Typed, raw, Basic, structured writes, erase, recipes. | Deep preservation or transaction rules. |
| Capabilities | [guide/CAPABILITIES.md](guide/CAPABILITIES.md) | Capability queries, field support, evidence interpretation. | Full matrix or native mappings. |
| Manager API | [reference/API.md](reference/API.md) | Generated manager signatures, overload status, source links. | Value model members; per-field mappings. |
| Models | [reference/MODELS.md](reference/MODELS.md) | Generated public model, schema, numbering, and error declarations. | Manager operations. |
| Field registry | [reference/FIELDS.md](reference/FIELDS.md) | Field keys, categories, native targets, typed-patch policy, ownership rules. | Capability evidence per family. |
| Field write validation | [reference/WRITE_VALIDATION.md](reference/WRITE_VALIDATION.md) | Per-key and per-format accepted input, normalization, rejection layer, basis, and evidence. | General transaction or preservation contracts. |
| Format capability | [reference/FORMATS.md](reference/FORMATS.md) | Generated family matrix, container surfaces, evidence levels, limitations. | General write semantics. |
| Objective-C bridge | [reference/BRIDGE.md](reference/BRIDGE.md) | Low-level product, selectors, projections, bridge transaction boundary. | Swift facade conveniences. |
| Mapping contract | [reference/MAPPING_SPEC.md](reference/MAPPING_SPEC.md) | Native mapping policy, date/number/advisory rules, implementation boundaries. | Generated target matrix details. |
| Mapping matrix | [reference/MAPPING_MATRIX.md](reference/MAPPING_MATRIX.md) | Generated per-family target registrations. | Policy rationale. |
| Preservation and verification | [explanation/PRESERVATION.md](explanation/PRESERVATION.md) | Model fidelity, omission/removal, Basic preservation, raw/structured rules, verification scope, erase. | Staging mechanics. |
| Transactions and concurrency | [explanation/TRANSACTIONS.md](explanation/TRANSACTIONS.md) | Preconditions, staging, atomicity, durability, process-local locking, error codes. | Field-level preservation. |
| Audio-content continuity | [explanation/AUDIO_CONTENT_CONTINUITY.md](explanation/AUDIO_CONTENT_CONTINUITY.md) | Identity availability, algorithm, guarded rebases, cost, limitations. | General snapshot semantics. |
| Implementation architecture | [explanation/ARCHITECTURE.md](explanation/ARCHITECTURE.md) | Modules, read/write flows, invariants, source map, test layout. | Consumer recipes. |
| Installation and distribution | [operations/INSTALLATION.md](operations/INSTALLATION.md) | Products, binary identity, slices, embedding, offline builds, diagnostics. | Format behavior. |
| Testing | [operations/TESTING.md](operations/TESTING.md) | Test layers, contract lane, calibration, commands, CI jobs, opt-ins, independent oracles, evidence limits. | Release verdicts or campaign narratives. |
| Mapping test acceptance | [operations/MAPPING_TEST_STRATEGY.md](operations/MAPPING_TEST_STRATEGY.md) | Required lifecycle matrices, contract inventory, independent oracles, contract gate, minimum case counts, coverage limits. | General test commands or current status. |
| Validation status | [operations/STATUS.md](operations/STATUS.md) | Latest observed run, environment, counts, skips, known failures, release boundary, limitations. | Historical campaigns. |
| Development | [operations/DEVELOPMENT.md](operations/DEVELOPMENT.md) | Repository layout, source-of-truth rules, documentation pipeline, release, binary maintenance. | Application usage. |
| Commit messages | [operations/COMMIT_MESSAGES.md](operations/COMMIT_MESSAGES.md) | Commit-message format, types, subject and body rules, merge and release conventions, checker usage. | Behavior contracts or record conventions. |
| Compatibility and migration | [operations/MIGRATION.md](operations/MIGRATION.md) | Release boundary, consumer-visible changes, deprecation map, migration actions. | Release notes for every version. |
| Third-party licensing | [operations/THIRD_PARTY_NOTICES.md](operations/THIRD_PARTY_NOTICES.md) | TagLib and utf8cpp provenance, licenses, corresponding source. | Behavior. |
| Historical evidence | [records/README.md](records/README.md) | Audits, reviews, remediation, verification, migrations, maintenance logs. | Current contracts. |

When a behavior has two plausible owners, the narrower document wins. For example, format-specific write limits belong to [Formats](reference/FORMATS.md), while the general omission contract belongs to [Write semantics](explanation/PRESERVATION.md).

## Generated reference pages

The following pages are generated from source and must not be hand-edited:

| Page | Generator | Source |
| --- | --- | --- |
| [Manager API](reference/API.md) | `scripts/generate-api-reference.py` | public Swift manager declarations |
| [Models](reference/MODELS.md) | `scripts/generate-api-reference.py` | all other public Swift declarations |
| [Fields](reference/FIELDS.md) | `scripts/generate-field-schema.py` | `MetadataFieldSchema.swift` + `MetadataMappingCatalog.swift` |
| [Formats](reference/FORMATS.md) | `scripts/generate-format-matrix.py` | bridge registry, container masks, allowlists |
| [Mapping matrix](reference/MAPPING_MATRIX.md) | `scripts/generate-mapping-matrix.py` | `MetadataMappingCatalog.swift` |

The surrounding prose and the boundary markers are hand-maintained. `scripts/check-docs.py` verifies generated freshness, links, headings, tables, current-document coverage, bridge selector coverage, and format-extension coverage.

## Evidence vocabulary

Use these labels consistently when reading or writing documentation:

| Label | Meaning |
| --- | --- |
| **Current** | Maintained for the code at this revision. |
| **Observed** | A command was run in a stated environment; it establishes only that run. |
| **Configured** | A check or job exists in the repository; it is not proof that it passed for this revision. |
| **Fixture-covered** | The repository has a fixture and regression tests for an extension; not universal support. |
| **Upstream-supported** | TagLib exposes the format, but this package has no round-trip fixture for it. |
| **Experimental** | A save path exists, but the container behavior is incomplete or narrowly scoped. |
| **Read-only** | Readable by the package, with no supported save path. |
| **Bounded** | An intentional limitation, ideally with a fail-closed behavior. |
| **Historical** | Describes a past revision; not a current assessment. |
| **Unknown** | Insufficient evidence. |

A passing test establishes that the executed assertions passed in that environment. It does not establish every field, codec, platform, or storage device. A compile-only check is not runtime verification. A historical "READY" verdict is not a current merge decision.

## Documentation rules

- Write soft-wrapped Markdown; do not hard-wrap prose to a fixed column.
- Use leading and trailing pipes on every Markdown table row.
- Link to the canonical owner instead of copying a detailed contract.
- Prefer precise, testable statements over marketing language.
- Label historical claims, author-reported results, and unverified behavior.
- State the scope of a guarantee: which formats, which surfaces, which environment.
- Do not describe a configured CI job as a passing result for a revision that did not run it.
- Do not present `fixtureCovered` as universal format support.
- Distinguish the latest published tag from the current source. Never describe unreleased behavior as part of a tagged release.
- Record behavior changes in [`CHANGELOG.md`](../CHANGELOG.md): under `[Unreleased]` for work after a release, and in a version section in the release commit.
- Update [Status](operations/STATUS.md) only after a validation campaign that changes the latest known state. Put the campaign narrative in a record.
- Update [Migration](operations/MIGRATION.md) when a public API is deprecated, its semantics change, or a post-release branch adds a consumer-visible behavior change.
- Once an assignment is implemented, move its plan and startup prompt under [records/assignments](records/assignments/README.md) and link the resulting record. Do not leave completed work in the hub as pending.
- Regenerate the API, model, field, format, and mapping pages after a source change; do not edit their generated sections by hand.

## Documentation checks

Run the structural and generated-artifact check from the repository root:

```sh
python3 scripts/check-docs.py
```

The check validates relative links and heading fragments, table pipe balance, exactly one H1 per document, hub coverage for every current document, generated-section freshness, bridge selector coverage, and format-extension coverage. It does not prove prose or type signatures; those still require review and the compiler.

Regenerate a page after changing its source:

```sh
python3 scripts/generate-api-reference.py --write
python3 scripts/generate-field-schema.py --write
python3 scripts/generate-format-matrix.py --write
python3 scripts/generate-mapping-matrix.py --write
```

## Current vs. historical material

Current documents use the present tense and describe behavior at the revision you are reading. Historical records keep their original dates, revisions, findings, verdicts, and counts.

Do not silently rewrite a historical record to match current code. Add an addendum or a superseding record and update the [records index](records/README.md). Repair relative links after a move, but do not change the record's substantive claims. Completed assignment prompts live in [records/assignments](records/assignments/README.md). The 2026-10-19 and 2026-10-21 documentation reports are retained as [DOC-2026-10-19](records/documentation/DOC-2026-10-19-documentation-restructure.md) and [DOC-2026-10-21](records/documentation/DOC-2026-10-21-documentation-reconstruction.md); do not treat their remaining-work lists as a live backlog.
