# TagLibAudioMetadata

`TagLibAudioMetadata` is a Swift package for reading, editing, verifying, and erasing audio metadata on macOS and iOS. A Swift facade is backed by an Objective-C++ bridge to a checksum-pinned, namespaced TagLib 2.3.1 XCFramework.

The package exposes normalized common tags, container-aware ID3v2, MP4, ASF, Xiph, APE, FLAC, and RIFF metadata, artwork, MusicBrainz and AcoustID identifiers, ReplayGain, exact multi-value `PropertyMap` data, structured frames/atoms/attributes, automatic track/disc number resolution, and an explicit number-normalization API. It is a semantic metadata editor, not a lossless native-tag archive: metadata the package does not expose may still survive because TagLib saves the native tag, but byte-for-byte reconstruction is not promised. MP4 `ilst` atoms are the bounded exception: captured untouched atoms are replayed byte-for-byte, and a save that cannot preserve them fails closed.

> **Release status.** Version `0.8.7` (2026-12-17) is the latest published release. It is a behavior update: it replaces the zero technical duration on unknown-sample-count native FLAC and Ogg FLAC with duration recovered from validated complete audio frames and Ogg page/granule continuity; mapping contract `AM-TLAM-MAPPING-2.2` and the TagLib 2.3.1-r3 binary are unchanged. Read [Migration](docs/operations/MIGRATION.md#migrating-from-0-8-6-to-0-8-7) before upgrading from `0.8.6`.

> **Documentation scope.** Current pages describe the `0.8.7` release source (`6ae1ff6`, the last code and test commit; later release preparation changes documentation only). The package-side `AM-TLAM-MAPPING-2.2` contract was introduced in `0.7.0`; `0.7.1` added date/ownership corrections; `0.7.2` finalized the audit, native-mapping, test-system and MP4 Content Group repairs; `0.7.3` added sparse native-owner preservation; `0.8.0` added the breaking API cleanup, public write-contract repairs and independent contract test system; `0.8.1` added automatic numbering resolution, explicit-zero intent and fail-closed opaque recovery; `0.8.2` fixed MP4 diagnostic item formatting; `0.8.3` corrected Store ID validation and preservation; `0.8.4` added the native MP4 editor and byte-preserving `ilst` replay; `0.8.5` moved to the r3 binary and added authoritative tag ownership and the post-`0.8.4` write, erase and reader corrections; `0.8.6` added the snapshot numbering inventory, FLAC unknown sample counts, exact MP4 semantic removals, pinned-directory commits and expanded audio-content identity coverage; `0.8.7` adds stream-wide validation and duration recovery for unknown-sample-count native FLAC and Ogg FLAC. Mapping contract 2.2 and its native target layouts are unchanged.

No separate acceptance campaign is recorded for the `0.8.7` release source `6ae1ff6`, which adds 13 Swift Testing declarations in `UnknownFLACSampleCountTests` (504 declarations in 94 suites). The latest canonical-Debug-accepted source is the `0.8.6` campaign source `91bf130` (matching tree `6d5dbf3`), which passed with 186 XCTest declarations (two reviewed skips), 491 Swift Testing declarations in 94 suites, 92/92 scenarios and 45/45 calibration mutants; no Release, ASan, TSan, consumer or platform campaign is recorded for `91bf130` or `6ae1ff6`. The last complete package campaign accepted `a84e23d` in Debug and Release, with 45/45 calibration, ASan, TSan, both consumers, five platform builds and the privilege regression; it does not cover later commits. The recorded gates, environment and limits are in [Status](docs/operations/STATUS.md), and the `0.8.6` Debug acceptance record is in [VER-2026-12-16](docs/records/verification/VER-2026-12-16-debug-gate.md).

## At a glance

| Topic | Summary |
| --- | --- |
| Platforms | macOS 13+, iOS 16+, Swift tools 6.4, GNU C++20 |
| Products | `TagLibAudioMetadata` (Swift facade) and `TagLibAudioMetadataLowLevel` (`CTagLibBridge`) |
| Format coverage | 22 families and 37 extensions; query `FormatCapability` rather than hard-coding the matrix |
| Reads | Basic, raw `PropertyMap`, structured container models, numbering inventory, and an optional audio-content identity |
| Writes | Typed patches, Basic replacement/update, raw deltas, whole-map replacement/merge, the native MP4 editor, structured writes, automatic number resolution, explicit number normalization, and verified erase |
| Commit model | Sibling staging copy, atomic rename, file and parent-directory sync; process-local coordination only |

## What changed in 0.8.7

Version `0.8.7` is a behavior update over `0.8.6`. It removes no public signature and keeps mapping contract 2.2 and the TagLib 2.3.1-r3 binary.

- **Unknown-sample-count FLAC streams recover duration.** Native FLAC and Ogg FLAC whose `STREAMINFO` declares an unknown (`0`) sample count scan the encoded audio once per extraction, validate complete frame headers (CRC-8), subframe coding and residuals, byte-alignment zero padding, block-size bounds, and frame CRC-16, and report `BasicMetadata.duration` from verified sample counts instead of zero. See [Reading metadata](docs/guide/READING.md#read-structured-metadata).
- **Ogg FLAC pages and granules are validated end to end.** For Ogg FLAC, the identification packet must occupy the beginning-of-stream (`BOS`) page on its own, and audio-frame validation streams one page at a time while checking page CRC-32, sequence numbers, serial consistency, packet continuation, and granule progression (accounting for any nonzero starting granule as an offset). Truncated, short nonfinal, or corrupt streams reject fail-closed for snapshots and snapshot-backed writes.
- **Evidence.** No separate acceptance campaign is recorded for `6ae1ff6`; it expands `UnknownFLACSampleCountTests` by 13 Swift Testing declarations (504 declarations in 94 suites). The latest canonical-Debug-accepted source is `91bf130` (matching `0.8.6` source `6d5dbf3`), and the last complete package campaign accepted `a84e23d`. See [Status](docs/operations/STATUS.md).

## What changed in 0.8.6

Version `0.8.6` is a behavior update over `0.8.5`. It removes no public signature, adds `MetadataSnapshot.numberingInventory`, and keeps mapping contract 2.2 and the TagLib 2.3.1-r3 binary.

- **FLAC unknown sample counts are supported.** Native FLAC and Ogg FLAC with a valid unknown STREAMINFO sample count read and edit with a technical duration of zero when audio framing validates; missing or corrupt audio still rejects, and edits preserve STREAMINFO and encoded frames. See [Reading metadata](docs/guide/READING.md#read-structured-metadata).
- **MP4 removals and freeform precedence are exact.** Typed MP4 semantic removals verify the exact target and registered removal aliases, case-distinct freeform siblings retain their bytes and may still supply the Basic display fallback, and a present canonical freeform wins over case variants in Basic reads. See [Preservation](docs/explanation/PRESERVATION.md#content-group-encoder-and-mp4-ownership).
- **Snapshot numbering evidence is in-memory.** `snapshot.numberingInventory` derives track/disc components and legacy provenance from raw and structured snapshot metadata with the snapshot's captured file version, without reopening the file. See [Writing metadata](docs/guide/WRITING.md#recover-legacy-totals-explicitly).
- **Commits are bound to the pinned directory.** Transactions standardize the destination path, pin the parent directory, revalidate destination and staged-file versions with descriptor-relative checks immediately before `renameat`, and flush the pinned parent directory. A moved parent path cannot redirect the commit to a replacement directory. See [Transactions](docs/explanation/TRANSACTIONS.md).
- **Encoded audio identity covers more containers.** Opt-in identities now support ID3v2-prefixed FLAC, MPEG audio, MP4 AAC/ALAC, and Ogg Vorbis/Opus in addition to single-data-chunk WAVE/AIFF/AIFF-C. The readers hash encoded audio and interpretation parameters while excluding tags, comments, page boundaries, chunk offsets and unused media bytes; unsupported or ambiguous layouts return nil. See [Audio-content continuity](docs/explanation/AUDIO_CONTENT_CONTINUITY.md).
- **Evidence.** Canonical Debug accepted `91bf130` (the tree matching release source `6d5dbf3`) with 186 XCTest declarations, 491 Swift Testing declarations in 94 suites, 92/92 scenarios and 45/45 calibration mutants; no Release, ASan, TSan, consumer or platform campaign is recorded for this source. The last complete package campaign accepted `a84e23d`. See [Status](docs/operations/STATUS.md) and [VER-2026-12-16](docs/records/verification/VER-2026-12-16-debug-gate.md).

## What changed in 0.8.5

Version `0.8.5` is a feature and behavior update over `0.8.4`. It removes no public signature and keeps mapping contract 2.2, while pinning TagLib 2.3.1-r3 and changing read ownership, promotion, write validation, erase and reader behavior.

- **Tag ownership is authoritative.** MPEG reads follow `ID3v2 > APEv2 > ID3v1`; TrueAudio follows `ID3v2 > ID3v1`; canonical ID3v2 frames outrank synonymous `TXXX` aliases; MP4 native atoms outrank freeform aliases. WAV reads RIFF INFO `ICRD` only when ID3v2 has no year, and AIFF/AIFF-C no longer advertise a RIFF INFO surface.
- **Legacy promotion preserves the original tags.** First MPEG and FLAC edits promote date owners without dropping the original ID3v1, APEv2 or ID3 bytes. FLAC erase does not promote legacy dates. See [Preservation](docs/explanation/PRESERVATION.md#native-owner-preservation-across-propertymap-replay).
- **Boundary writes fail closed.** Ordinary writes reject a primary ID3v2.2 tag, an existing ID3v2.3 TrueAudio tag, and a clear that would leave a primary ID3, Xiph or APEv2 tag empty while a secondary tag remains. WAV clears that would expose retained RIFF INFO values reject before staging. See [Field-level write validation](docs/reference/WRITE_VALIDATION.md#shared-rules-that-apply-to-every-row).
- **Native widths and structured payloads are stricter.** MP4 `atID`/`geID`/`cmID`/`sfID`/`tves`/`tvsn` are capped at `Int32.max`; MP4 BPM and movement at 32767. Structured writes reject duplicate normalized property keys, enforce ID3 frame grammar, treat empty text as removal, and keep typed fields authoritative over auxiliary `fields`.
- **Container writes preserve more structure.** S3M/IT comments use fixed slots and the IT song message; repeated ASF attributes and artwork retain request order where the layout permits; XM comments use the same slot rules; native ID3, FLAC PICTURE and XM erase paths remove the corresponding records. The r3 framework adds deployment and supported-platform metadata to its iOS slices.
- **Readers and staging are hardened.** Nonregular files are rejected before the TagLib lock, final symlinks are not followed during format probes, pathless file URLs reject, and staging filenames no longer embed the source basename. `MetadataValidationError` gains `unsupportedVerificationTextField`; use a supported camel-case Basic field or the facade.
- **Evidence.** The last complete package campaign accepted `a84e23d`; the `0.8.5` release source `14e8d7c` has a bare strict Debug run with one sandbox precondition failure and no full canonical gate. See [Status](docs/operations/STATUS.md) and [VER-2026-12-11](docs/records/verification/VER-2026-12-11-post-0.8.4-gate.md).

## What changed in 0.8.4

Version `0.8.4` adds a public native MP4 editor and changes MP4 write preservation. It removes no public signature, mapping-contract ID, or TagLib binary.

- **Native MP4 fields are editable.** `MetadataSnapshot.editableMP4Fields` exposes the 15 writable non-PropertyMap atoms, and `applyMP4MetadataEditorPatch` applies native atom edits and an exact `RawMetadataPatch` in one version-guarded, verified transaction. An empty editor patch still checks `expectedVersion`, optional audio identity and file readability. See [Writing](docs/guide/WRITING.md#edit-native-mp4-fields-and-raw-properties-together).
- **Untouched MP4 atoms are preserved byte-for-byte.** Unchanged `ilst` atoms retain their exact bytes and original relative order, including duplicate keys, case-colliding freeforms, binary payloads, locales and UTF-16BE text. A save that cannot preserve an atom, or that explicitly targets an unparsed atom, rejects without modifying the file. See [Preservation](docs/explanation/PRESERVATION.md#mp4-ilst-byte-preservation).
- **Freeforms reconcile by projected key.** Raw, structured and whole-map MP4 writes edit or remove separate visible freeform keys independently, update standalone aliases in place, and reject ambiguous shared projections and non-canonical alias synthesis rather than duplicating or cross-deleting atoms.
- **Scope.** No new acceptance campaign was recorded for `0.8.4`; the source carries focused `MP4MetadataEditorTests` and declared gate floors but no full `validate-contracts.sh` run. The last pre-`0.8.4` package-only Debug acceptance was `0.8.1` at `558df00`; the later post-`0.8.4` source `a84e23d` passed a full campaign. See [Status](docs/operations/STATUS.md), [Migration](docs/operations/MIGRATION.md#migrating-from-0-8-3-to-0-8-4), and the [remediation record](docs/records/remediation/REM-2026-11-29-mp4-editor-preservation.md).

## What changed in 0.8.3

Version `0.8.3` is a Store ID validation patch. It changes no public signature, mapping-contract ID, or TagLib binary.

- **Store IDs use destination-native widths.** Album, Artist, Catalog and Genre Store IDs remain nonnegative `Int` values in typed patches. Text-backed tags preserve the full decimal value. MP4 `plID` and `cnID` use eight-byte signed type-21 atoms; MP4 `atID`, `geID`, `cmID`, `sfID`, `tves` and `tvsn` use four-byte signed type-21 atoms and are limited to `0...Int32.max`. The patch writer validates the concrete destination before staging, and the direct bridge and structured writers apply the same limits. See [native Store ID ranges](docs/reference/MAPPING_SPEC.md#6-mp4-exclusive-and-gated-matroska-identities) and [the F-10 evidence record](docs/records/verification/VER-2026-12-08-mp4-integer-evidence.md).
- **Schema bounds are format-independent.** `MetadataFieldSchema.integerConstraint` reports `0...Int.max` for those fields; the narrower MP4 Artist and Genre limit is applied by the destination writer. Existing `.integer(Int)` patches compile unchanged.
- **Scope.** No new acceptance campaign was recorded for `0.8.3`; the last pre-`0.8.4` package-only Debug acceptance was `0.8.1` at `558df00`. See [Status](docs/operations/STATUS.md).

## What changed in 0.8.2

Version `0.8.2` is a diagnostics patch. It changes no public signature, mapping-contract ID, or TagLib binary.

- **MP4 diagnostics use native item types.** `bestEffortRawMetadataText(from:)` and the bridge `dumpMetadataText(from:)` dispatch each MP4 ItemMap value by its native type instead of falling through scalar accessors. The `covr` item reports the number of images and each image's byte size, for example `<CoverArt: 2 images, 1200 bytes, 840 bytes>`. See [Reading raw metadata](docs/guide/READING.md#read-raw-metadata).
- **Snapshot expectations may need updates.** Refresh any test, fixture, log, or UI snapshot that compares the diagnostic strings. Use `readStructuredMetadataResult(from:)` for programmatic artwork access.
- **Scope.** No new acceptance campaign was recorded for `0.8.2`; the last pre-`0.8.4` package-only Debug acceptance was `0.8.1` at `558df00`. See [Status](docs/operations/STATUS.md).

## What changed in 0.8.1

Version `0.8.1` is a patch release. It changes numbering behavior without changing public signatures, the mapping-contract ID, or the TagLib binary.

- **Ordinary numbering edits resolve and clean up atomically.** Typed, Basic and `numberText` track/disc edits resolve an explicit component first, then the canonical native sibling, then an unambiguous legacy candidate. Recognized `AUDIOMATOR_*_TEXT` and `TAGLIBAUDIOMETADATA_*_TEXT` provenance of the edited group retires in the same staged transaction. Untouched groups, foreign namespaces and unrelated fields survive.
- **Explicit zero is intent.** `5/0`, and an empty total after a slash, store an explicit zero and never recover the previous total. Only an omitted total is resolved. The rule applies through the facade and direct bridge on MP4, ID3, FLAC, Ogg and APE/WavPack.
- **Opaque partial evidence fails closed.** Malformed or multi-value private evidence cannot supply a missing canonical component; typed and number-text writes reject with `ambiguousNumberRecovery` before staging. A valid native component remains authoritative, and a full explicit replacement still succeeds.
- **The contract lane grew with the repair.** The gate covers 36 contracts, 81 scenarios, 62 adapters, 97 policy regressions and 23 calibration mutants, with 306 Swift Testing declarations in 55 suites.
- **Scope.** Acceptance is package-only Debug at `558df00`; no Release lane, hosted CI, device run or application acceptance was performed for this source. See [Status](docs/operations/STATUS.md), [Migration](docs/operations/MIGRATION.md#migrating-from-0-8-0-to-0-8-1), and [Testing](docs/operations/TESTING.md).

## What changed in 0.8.0

Version `0.8.0` is a breaking release with no native mapping-contract change. Migration contract 2.2 and every registered native target remain in place.

- **Breaking API cleanup.** The typed `.date` YEAR alias, obsolete read/write and failure-policy overloads, old function-reference arities, Boolean advisory setters and verification expectations, and outdated capability/error aliases are removed. See [Migration](docs/operations/MIGRATION.md#migrating-from-0-7-3-to-0-8-0).
- **Public writers share native validation.** Scalar, whole-model, structured, and raw writes reject out-of-range native representations before staging. Whole-model writes preserve schema-known but unmodeled owners and private numbering provenance while modeled `nil` still removes values.
- **Legacy reads and date protection are stricter.** Legal ID3v2.3 frame-status flags and bounded grouping are read literally, DSDIFF `ID3` is located through declared `PROP` children, and WAV/AIFF saves retain the observed ID3 version. Existing v2.3 tags remain read-only for independent date changes.
- **Selective I/O and ownership boundaries.** Snapshots, storage identity, projection reads and transactions have explicit internal ownership, and unrequested native projections are skipped without caching concrete files.
- **The contract test system is canonical.** At `0.8.0`, `scripts/validate-contracts.sh` reconciled 907 public-surface rows against 34 contracts and 75 scenarios, executed 62 public adapters through independent native oracles, and required 13 calibrated defects to be detected before accepting the complete framework gate. `0.8.1` expands this to 36 contracts, 81 scenarios and 23 mutants.

The TagLib binary is unchanged from `0.7.3` (2.3.1-r2). Recorded package-only acceptance, sanitizer, consumer and minimum-platform evidence for `0.8.0` is in [Status](docs/operations/STATUS.md); release preparation changed documentation only. The 2026-11-15 [public write-contract repairs](docs/records/remediation/REM-2026-11-15-public-write-contract.md) and [contract-system acceptance](docs/records/remediation/REM-2026-11-15-test-system-acceptance.md) are the release's evidence.

## Earlier releases

Version `0.8.5` moved to TagLib 2.3.1-r3 and added authoritative tag ownership, legacy-preserving promotion, MP4 integer bounds and reader/staging hardening. Version `0.8.4` added the native MP4 editor and byte-preserving `ilst` replay. Version `0.8.3` corrected Store ID validation and preservation. Version `0.8.2` fixed MP4 diagnostic item formatting. Version `0.8.1` added automatic numbering resolution, group-scoped private-provenance retirement, explicit-zero intent and fail-closed opaque recovery. Version `0.7.3` added sparse native-owner preservation across public write surfaces and low-level reads, including native MP4/ID3 date owners and ASF custom attributes. Version `0.7.2` finalized the audit, native-mapping, test-system and MP4 Content Group repairs; `0.7.1` corrected date/ownership and verification; `0.7.0` introduced mapping contract 2.2. Release notes are in the [changelog](CHANGELOG.md), and consumer-visible changes are in [Migration](docs/operations/MIGRATION.md).

## Requirements

- Swift tools 6.4
- macOS 13 or later
- iOS 16 or later
- An Xcode toolchain with GNU C++20 support
- Network access on first resolution to fetch the pinned binary release

## Installation

```swift
dependencies: [
    .package(
        url: "https://github.com/ChrisLloydME/TagLibAudioMetadata.git",
        from: "0.8.7"
    )
]
```

Most targets need only the facade product:

```swift
.target(
    name: "YourTarget",
    dependencies: [
        .product(name: "TagLibAudioMetadata", package: "TagLibAudioMetadata")
    ]
)
```

Targets that name bridge types must also declare the low-level product and import its module:

```swift
.product(name: "TagLibAudioMetadataLowLevel", package: "TagLibAudioMetadata")
```

```swift
import CTagLibBridge
```

The facade does not re-export bridge declarations. The TagLib binary is a dynamic framework: the final app or archive must embed and sign `TagLibAudioMetadataTagLib.framework` and resolve `@rpath/TagLibAudioMetadataTagLib.framework/TagLibAudioMetadataTagLib`. See [Installation](docs/operations/INSTALLATION.md) for slices, binary identity, offline builds, and diagnostics.

## Quick start

Read one coherent snapshot instead of opening the file three times:

```swift
import TagLibAudioMetadata

let url = URL(fileURLWithPath: "/path/to/song.flac")
let snapshot = try TagLibMetadataManager.readSnapshot(from: url)

print(snapshot.basic.title)
print(snapshot.raw.properties)
print(snapshot.structured.artwork)
```

Apply only explicitly requested changes:

```swift
let patch = MetadataPatch(
    fields: [
        .title: .text("New Title"),
        .track: .integer(1),
        .trackTotal: .integer(12)
    ],
    customFields: ["APP_WORKFLOW": .values(["Focused", "Calm"])],
    explicitAdvisory: .clean,
    artwork: .unchanged
)

let result = try TagLibMetadataManager.applyMetadataPatch(
    patch,
    to: url,
    expectedVersion: snapshot.fileVersion
)

print(result.commitStatus)
for warning in result.warnings {
    print(warning)
}
```

Fields absent from a patch are unchanged; `.remove` is the explicit deletion request. `numberText` and typed track/disc fields may be mixed only across different pairs; both representations for the same pair are rejected. Number-text pairs are resolved and range-checked against the captured version before staging. Verification mismatches throw before commit; a successful result carries only residual container advisories.

Year, Date, Release Date, Original Release Date, and Purchase Date are independent. `.year` is the YEAR field; `.standaloneDate` is the independent DATE field. Version `0.8.0` removed the ambiguous typed `.date` alias. `.standaloneDate` writes DATE, and `.releaseDate` writes RELEASEDATE; no field is synthesized from another. On MP4, `©day` is YEAR and Release Date is a `RELEASEDATE` freeform extension. Existing ID3v2.3 tags are read-only for independent date edits; inspect `StructuredMetadata.id3v2MajorVersion` before offering them.

For a Basic read/modify/write, use `updateBasicMetadata(at:_:)`, which captures a version and rejects a stale edit. `replaceBasicMetadata` replaces the complete modeled Basic projection, so empty/default fields clear values. Version `0.8.0` removed the older `writeMetadata` and `writeMetadataWithVerification` aliases; see [migration](docs/operations/MIGRATION.md#migrating-from-0-7-3-to-0-8-0). `replaceBasicMetadata` uses the typed planner for every editable Basic field, including MP4-exclusive properties such as director and the TV/movement atoms. `.rate` remains read-only because no verified native rating scale exists. Unsupported fields/values still fail through the same capability and validation rules as `MetadataPatch`.

Check capability evidence before enabling controls:

```swift
let capability = try TagLibMetadataManager.probeFile(at: url)
print(capability.supportLevel)
print(capability.writeSupport(for: .artwork))
```

`probeFile` validates readability with the selected parser; it does not test POSIX write permission, ACLs, disk space, or sandbox access. `writeSupport` is a coarse declared check, not a typed-write promise; `MetadataFieldRegistry.schemas(storableIn:)` uses that same destination-aware policy (so XM lists title, comment and tracker name, and role-qualified fields are not advertised). Field-level `aggregateCapability` is a best-available summary across families, not a portability guarantee. Use `capability(forExtension:)` only for declared-format discovery when no file exists yet.

## What the write APIs guarantee

Verified facade writes:

1. reject final symlinks, hard-linked files, setuid/setgid files, and non-regular paths;
2. stage one sibling copy on the same volume, using a copy-on-write clone when available and an ordinary copy otherwise;
3. mutate and, for verified APIs, compare the requested metadata on that copy;
4. request `F_FULLFSYNC` on the pinned copy (falling back to `fsync` where the filesystem rejects it), revalidate the destination and staged versions immediately before descriptor-relative rename, and sync the pinned parent directory.

A failure before rename leaves the original path and bytes unchanged and removes the temporary copy. If the final directory sync fails after rename, the write has already committed; high-level APIs report `MetadataWriteResult.commitStatus == .durabilityUncertain(...)`. `.durable` means the requested OS-level flush completed, not a hardware or power-loss guarantee.

Snapshot reads capture a `MetadataFileVersion`; pass it as `expectedVersion` to reject a stale edit. TagLib parser and mutation work is serialized by a process-wide recursive mutex, and same-entry transactions are serialized by a directory-identity/name lock shared by the facade and bridge. This is **process-local coordination, not cross-process exclusion**. An external writer can still race the final identity check and rename. See [Transactions and concurrency](docs/explanation/TRANSACTIONS.md).

Ordinary compatibility aliases of a track/disc pair (for example MP4 `TRACKTOTAL`/`DISCTOTAL` freeforms) may retire after an explicit edit of that pair, once their values are recovered into native `trkn`/`disk`. That cleanup is pair-scoped: untouched groups and both private `AUDIOMATOR_*_TEXT` and `TAGLIBAUDIOMETADATA_*_TEXT` namespaces survive ordinary writes. Recognized private provenance **of an edited group** also retires in the same transaction, which is the `0.8.1` behavior; untouched provenance is preserved. No default surface creates or renames these atoms, and the explicit, version-guarded normalization plan remains available for headless cleanup. See [Write semantics](docs/explanation/PRESERVATION.md#number-pairs-and-native-bounds).

`MetadataPatch` and `RawMetadataPatch` are omission-safe deltas. Raw APIs use prefixless TagLib `PropertyMap` keys; native MP4 `----:` atom identifiers must go through `StructuredMetadata.mp4Atoms`. Unchanged native date owners are restored across PropertyMap replay, including native absence, and a scalar projection does not authorize collapsing an existing native array. Neither delta comparison is a lossless oracle for opaque native metadata that TagLib does not expose. See [Write semantics](docs/explanation/PRESERVATION.md).

## Format evidence

The capability registry contains 22 families and 37 extensions. `fixtureCovered` means the repository contains a fixture and regression coverage for that extension; it does not mean every field, alias, codec variant, or platform works. The generated matrix is in [Formats](docs/reference/FORMATS.md).

| Evidence level | Families / extensions |
| --- | --- |
| Fixture-covered | MP3 (`mp3`), M4A (AAC and ALAC fixtures), FLAC, Ogg Vorbis (`ogg`), Ogg FLAC (`oga`), WAV, raw AAC (`aac`), FastTracker XM, TrueAudio (`tta`), WavPack (`wv`), ASF/WMA (`wma`), APE (`ape`), Musepack (`mpc`), DSF (`dsf`), DSDIFF (`dff`), Opus (`opus`) |
| Experimental | S3M and Impulse Tracker (`s3m`, `it`); title/comment writes only, tracker name readable |
| Read-only | MOD (`.mod`, `.module`, `.nst`, `.wow`) and Shorten (`shn`) |
| Upstream-supported (unverified here) | Remaining aliases and families, including AIFF/AIFF-C, Speex, and less-common MP4 extensions |

AIFF/AIFF-C has a generated PCM fixture and focused tests, but its configured family label remains `upstreamSupported`. Query `FormatCapability` for the extension and field in question rather than hard-coding this table. Fixture provenance and hashes are in [Tests/TagLibAudioMetadataTests/Audio/README.md](Tests/TagLibAudioMetadataTests/Audio/README.md).

## Audio-content continuity

Opt-in audio identities help a consumer distinguish a metadata-only conflict from replaced audio:

```swift
let baseline = try TagLibMetadataManager.readSnapshot(
    from: url,
    includingAudioContent: true
)

// Later, compare non-nil baseline.audioContentIdentity with a fresh snapshot,
// then commit with both guards:
try TagLibMetadataManager.applyMetadataPatch(
    patch,
    to: url,
    expectedVersion: currentVersion,
    expectedAudioContent: originalAudio
)
```

Availability covers verified layouts in FLAC (including ID3v2-prefixed files), MPEG audio, MP4 AAC/ALAC, Ogg Vorbis/Opus, and single-data-chunk WAVE/AIFF/AIFF-C. WAVE `bext` and `iXML` are excluded because TagLib may relocate them during a metadata save; MP3 comments, Ogg comment pages, MP4 tag atoms and chunk offsets are also excluded, while container structural checks must pass. Two missing identities never establish continuity. Unsupported or ambiguous layouts require an explicit reload. See [Audio-content continuity](docs/explanation/AUDIO_CONTENT_CONTINUITY.md).

## Documentation

Start at the [documentation hub](docs/README.md), which maps tasks to the canonical document for each topic. The source code and `Package.swift` are the final authority for behavior and dependency identity; current documents describe the code at the revision you are reading, while [engineering records](docs/records/README.md) are immutable evidence about past revisions.

| Topic | Document |
| --- | --- |
| Documentation hub and ownership | [docs/README.md](docs/README.md) |
| Release history | [CHANGELOG.md](CHANGELOG.md) |
| Getting started | [docs/guide/GETTING_STARTED.md](docs/guide/GETTING_STARTED.md) |
| Reading metadata | [docs/guide/READING.md](docs/guide/READING.md) |
| Writing metadata | [docs/guide/WRITING.md](docs/guide/WRITING.md) |
| Capabilities and field support | [docs/guide/CAPABILITIES.md](docs/guide/CAPABILITIES.md) |
| Manager API (generated) | [docs/reference/API.md](docs/reference/API.md) |
| Models and errors (generated) | [docs/reference/MODELS.md](docs/reference/MODELS.md) |
| Field registry | [docs/reference/FIELDS.md](docs/reference/FIELDS.md) |
| Format matrix and limits | [docs/reference/FORMATS.md](docs/reference/FORMATS.md) |
| Public Objective-C bridge | [docs/reference/BRIDGE.md](docs/reference/BRIDGE.md) |
| Mapping contract and matrix | [docs/reference/MAPPING_SPEC.md](docs/reference/MAPPING_SPEC.md), [docs/reference/MAPPING_MATRIX.md](docs/reference/MAPPING_MATRIX.md) |
| Architecture | [docs/explanation/ARCHITECTURE.md](docs/explanation/ARCHITECTURE.md) |
| Preservation and verification | [docs/explanation/PRESERVATION.md](docs/explanation/PRESERVATION.md) |
| Transactions, durability, concurrency | [docs/explanation/TRANSACTIONS.md](docs/explanation/TRANSACTIONS.md) |
| Audio-content identity | [docs/explanation/AUDIO_CONTENT_CONTINUITY.md](docs/explanation/AUDIO_CONTENT_CONTINUITY.md) |
| Installation, binary identity, signing | [docs/operations/INSTALLATION.md](docs/operations/INSTALLATION.md) |
| Testing and evidence limits | [docs/operations/TESTING.md](docs/operations/TESTING.md) |
| Mapping test acceptance | [docs/operations/MAPPING_TEST_STRATEGY.md](docs/operations/MAPPING_TEST_STRATEGY.md) |
| Current validation status | [docs/operations/STATUS.md](docs/operations/STATUS.md) |
| Development and maintenance | [docs/operations/DEVELOPMENT.md](docs/operations/DEVELOPMENT.md) |
| Commit messages | [docs/operations/COMMIT_MESSAGES.md](docs/operations/COMMIT_MESSAGES.md) |
| Compatibility and migration | [docs/operations/MIGRATION.md](docs/operations/MIGRATION.md) |
| Third-party notices | [docs/operations/THIRD_PARTY_NOTICES.md](docs/operations/THIRD_PARTY_NOTICES.md) |
| Historical audits and reviews | [docs/records/README.md](docs/records/README.md) |
| Completed assignments and startup prompts | [docs/records/assignments/README.md](docs/records/assignments/README.md) |

The documentation pipeline generates the API, model, field, format, and mapping references from source. Run `python3 scripts/check-docs.py` before committing. CI covers documentation checks, strict warnings-as-errors, the contract lane (inventory/catalog reconciliation, 45-defect calibration, and the complete Debug or Release framework gate), release builds, AddressSanitizer, ThreadSanitizer, minimum-platform compilation, consumers, and a dynamic-link audit. Configured jobs are not evidence that an unrun commit passed. The latest observed validation state, including the environment-dependent privilege-bit caveat, is in [Status](docs/operations/STATUS.md).

## License

The Swift facade and Objective-C++ bridge are MIT licensed. The distributed TagLib library is available under LGPL-2.1 or MPL-1.1, and utf8cpp under the Boost Software License 1.0. Exact texts and source revisions are in [Third-party notices](docs/operations/THIRD_PARTY_NOTICES.md).
