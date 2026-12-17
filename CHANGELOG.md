# Changelog

All notable changes to this package are documented here.
Versions follow [Semantic Versioning](https://semver.org/).

## [0.8.7] - 2026-12-17

Released from source `6ae1ff6`, the merge commit validating and recovering duration for zero-sample-count FLAC streams; later release preparation changes documentation only. The release keeps mapping contract 2.2, the TagLib 2.3.1-r3 binary and every public signature, while replacing the zero technical duration on unknown-sample-count native FLAC and Ogg FLAC with duration recovered from validated audio frames. No separate acceptance campaign is recorded for `6ae1ff6`; the latest canonical-Debug-accepted source is `0.8.6` campaign source `91bf130` (tree `6d5dbf3`), and the latest complete package campaign accepted `a84e23d`. Read [Migration](docs/operations/MIGRATION.md#migrating-from-0-8-6-to-0-8-7).

### Changed

- Recover `BasicMetadata.duration` for native FLAC and Ogg FLAC with an unknown (zero) `STREAMINFO` total sample count by summing verified frame sample counts divided by sample rate instead of reporting `0`.
- Validate `STREAMINFO` bounds and matching TagLib properties, complete FLAC frame headers (CRC-8), subframe coding and residuals, byte-alignment zero padding, block-size bounds across frames, and frame CRC-16 before accepting an unknown-sample-count stream for reads or snapshot-backed metadata edits.
- Require Ogg FLAC identification packets to occupy the beginning-of-stream page alone, and stream audio one Ogg page at a time while checking page CRC-32, sequence numbers, serial numbers, packet continuation, and granule progression (accounting for any nonzero starting granule origin as an offset). Reject invalid framing, short nonfinal blocks, truncation, or corrupt CRCs fail-closed while preserving `STREAMINFO` and encoded audio frames on valid edits.

### Testing

- Expand `UnknownFLACSampleCountTests` with 13 additional Swift Testing declarations covering 1-second fixed-count parity, 24-bit stereo left/right/mid-side decorrelation, Ogg BOS sharing rejection, truncated and corrupt-CRC-16 first frames, mid-stream truncation and corruption, short nonfinal blocks, variable block duration from sample numbers, later Ogg frame/page/granule/sequence damage, nonzero Ogg granule origin, and continuation-page frame endings. The `0.8.7` source declares 186 XCTest declarations, 504 Swift Testing declarations in 94 suites, 916 public-surface rows, 63 adapters, 37 contracts, 92 scenarios, 101 Python policy regressions and 45 calibration mutants. No separate acceptance campaign is recorded for `6ae1ff6`; the latest canonical-Debug-accepted source is `91bf130` (tree `6d5dbf3`), and the latest complete package campaign accepted `a84e23d`.

### Documentation

- Update the reading guide with the frame-recovery, CRC, and Ogg page validation contract, and finalize the changelog, README, hub, getting-started, migration, installation, status, testing, mapping-test, development, preservation, third-party notices and reference pages for the `0.8.7` release boundary.

## [0.8.6] - 2026-12-16

Released from source `6d5dbf3`, the merge commit whose tree matches the accepted campaign source `91bf130`; later release preparation changes documentation only. The release keeps mapping contract 2.2 and the TagLib 2.3.1-r3 binary, adds `MetadataSnapshot.numberingInventory`, and corrects FLAC unknown-sample-count handling, MP4 semantic atom removals, pinned-directory commits and encoded audio-content identity coverage. The canonical Debug lane accepted `91bf130` with 186 XCTest declarations (two reviewed skips), 491 Swift Testing declarations in 94 suites, 92/92 scenarios and 45/45 calibration mutants; no Release, ASan, TSan, consumer or platform campaign is recorded for this source. Read [Migration](docs/operations/MIGRATION.md#migrating-from-0-8-5-to-0-8-6).

### Added

- Add `MetadataSnapshot.numberingInventory` to derive track/disc components and legacy provenance from raw and structured snapshot metadata without reopening the file, carrying the snapshot's captured file version and sharing the URL-based implementation.
- Extend opt-in encoded audio-content identities to ID3v2-prefixed FLAC, MPEG audio, MP4 AAC/ALAC, and Ogg Vorbis/Opus. The readers hash encoded audio and decode parameters while excluding tags, comments, page boundaries, chunk offsets and unused media bytes; unsupported or ambiguous layouts return nil.

### Changed

- Read and edit native FLAC and Ogg FLAC with a valid unknown STREAMINFO sample count. Require credible audio framing and valid Ogg ending/serial state, report a technical duration of zero, reject missing or corrupt audio, and preserve STREAMINFO and encoded frames across edits.
- Verify exact MP4 semantic atom removals and prefer canonical freeforms in Basic reads while preserving case-distinct siblings. Typed removals check the exact target and registered removal aliases; case-distinct items retain their bytes and may still supply the Basic display fallback.
- Pin the parent directory and standardize destination paths before splitting parent and basename, revalidate destination and staged-file versions with descriptor-relative checks immediately before `renameat`, and bind staging, commit and directory flush to the pinned directory. A moved parent path cannot redirect the commit to a replacement directory.

### Fixed

- Close the streaming audio-content identity read descriptor on `exec` with `O_CLOEXEC` so a concurrent subprocess cannot inherit it.
- Clean up isolated calibration package copies and compiled products after each run while retaining `calibration.json` and logs at their evidence paths.

### Testing

- Add `SnapshotNumberingInventoryTests`, `UnknownFLACSampleCountTests`, and expanded audio-identity layout coverage for real tag/artwork edits, audio mutations, offset-width changes, lacing changes, corrupt unknown-length FLAC streams and rejected Ogg/MP4 layouts. Update MP4 editor coverage for semantic removals, freeform case precedence and audio-guard outcomes. The `0.8.6` source declares 186 XCTest declarations, 491 Swift Testing declarations in 94 suites, 916 public-surface rows, 63 adapters, 37 contracts, 92 scenarios, 101 Python policy regressions and 45 calibration mutants. Canonical Debug and 45/45 calibration accepted campaign source `91bf130`, whose tree and source hash match the `0.8.6` release source; no Release, ASan, TSan, consumer or platform campaign is recorded for it.

### Documentation

- Finalize the changelog, README, hub, getting-started, migration, installation, status, testing, mapping-test, development, architecture, transaction, reference, fixture and records pages for the `0.8.6` release boundary, including `MetadataSnapshot.numberingInventory`, FLAC unknown sample counts, exact MP4 removals, pinned-directory commits and expanded audio-content identity availability.

## [0.8.5] - 2026-12-11

Released from source `14e8d7c`, the last code and test commit; later commits and the release preparation change documentation only. The release moves the pinned binary to TagLib 2.3.1-r3, makes tag ownership and read precedence authoritative, preserves legacy owners on promotion, tightens write boundaries, MP4 integer widths, structured container writes and erase, and hardens reader and staging paths. It keeps mapping contract 2.2 and removes no public signature, but adds `MetadataValidationError.unsupportedVerificationTextField`. No full acceptance campaign is recorded for this source; the latest complete package campaign accepted `a84e23d`. Read [Migration](docs/operations/MIGRATION.md#migrating-from-0-8-4-to-0-8-5).

### Added

- Add `MetadataValidationError.unsupportedVerificationTextField`. Low-level `expectedTextFields` requests now reject unknown, raw PropertyMap and Basic-only MP4 keys before staging instead of accepting a false comparison.

### Changed

- Read MPEG (MP3/MP2/raw AAC) as `ID3v2 > APEv2 > ID3v1` and TrueAudio as `ID3v2 > ID3v1`. A non-empty primary tag no longer leaks absent fields or years from a secondary tag; ID3v1-only MPEG/TrueAudio and APEv2-only MPEG fall back consistently.
- Rank canonical ID3v2 frames (`TPUB`, `TPE3`, `TSRC`, `UFID`, and `TRCK`/`TPOS`/`MVIN` slash totals) ahead of synonymous `TXXX` aliases regardless of physical frame order.
- Prefer native MP4 atoms over registered freeform aliases, including an unknown present `rtng` code. Skip blank and opaque aliases, support colon-containing freeform names, and preserve every value of an edited alias.
- Use one authoritative tag in FLAC, APE-family files and raw AAC while preserving secondary tags. FLAC reports no `id3v2MajorVersion` when its primary surface is Xiph.
- Promote legacy ID3v1/APEv2 date, WORK and CONTENTGROUP owners on the first MPEG edit, and legacy dates on the first FLAC text edit, while retaining the original secondary tag bytes. Expose ID3v1-only years and explicit YEAR/DATE values independently; FLAC erase does not promote legacy dates.
- Reject ordinary writes to a primary ID3v2.2 tag, an existing ID3v2.3 TrueAudio tag, and a clear that would leave a primary ID3, Xiph or APEv2 tag empty while a non-empty secondary tag remains. Preserve the original secondary ID3v2 bytes during FLAC Xiph writes.
- Treat typed track/disc `.integer(0)` as explicit removal of that component rather than a stored zero: a zero number with a positive total keeps the total-only pair where supported, a zero total keeps a positive number, and both zero clear the pair. Low-level `writeTrackNumberText` uses `nil` for unchanged and an empty string for removal. ASF still rejects a zero number with a positive total.
- Preserve ID3v2.3 tag versions and date frames across supported embedded containers. Read legal status/format/grouping flags and nonstandard UTF-8 date text, but flagged/grouped layouts reject ordinary facade writes with `unsupportedWritePolicy`; nonstandard UTF-8 date text survives unrelated edits, while independent date edits remain read-only. Treat a single legal trailing NUL as the date terminator.
- Narrow native MP4 integer bounds: `atID`, `geID`, `cmID`, `sfID`, `tves` and `tvsn` accept `0...Int32.max`; BPM and movement accept `0...32767`. `plID`/`cnID` remain eight-byte signed atoms through `Int.max`. The one-byte `stik` value remains `0...255`, with the documented external signed-interpretation caveat.
- Apply the MP4 TV season and episode bounds to raw and structured property writes, and reject an MP4 BPM value above the signed 16-bit codec range before staging.
- Persist scalar edits and honor explicit array clearing in structured ID3 text frames; preserve multi-value arrays and `TXXX` payloads when an unchanged display summary is reassigned; reject duplicate normalized `StructuredMetadata.properties` keys; keep typed properties authoritative over reserved/typed keys in `fields`; and enforce ID3 frame-ID/type grammar. Structured Xiph/APE `YEAR` and `DATE` set/removal is a delta over the named owner, while ASF structured `YEAR`/`DATE` requests reject before mutation.
- Keep repeated ASF attributes and artwork in request order where the object layout permits; preserve unchanged ASF custom arrays and MP3 `TXXX` arrays through low-level scalar edits; project ASF ReplayGain peaks from native attributes; and expose Content Description fields as single-valued.
- Route WAV structured property edits to their existing INFO owners, retain the RIFF INFO year when ID3v2 has no year, and reject WAV INFO-backed clears and multi-value INFO raw writes before staging.
- Validate tracker comments against their native slots: S3M/IT fixed instrument and sample names plus the IT song message, and XM Raw/Structured `COMMENT` edits with the same slot rules.
- Remove native ID3 frames and artwork during verified erase, including MP2, AAC, AIFF and DSF; remove FLAC `PICTURE` blocks during low-level wipe; and erase XM fields while retaining structural slots.
- Reject nonregular read paths before acquiring the process-wide TagLib lock, avoid following final symlinks during format probes, reject file URLs without a filesystem path, and bound transaction staging filenames without embedding the source basename.
- Remove the AIFF/AIFF-C RIFF INFO capability registration. They retain ID3v2, generic tag and PropertyMap surfaces with no RIFF INFO owner.
- Pin and publish the `taglib-binary-2.3.1-r3` XCFramework with `MinimumOSVersion` and `CFBundleSupportedPlatforms` in both iOS slices and platform metadata in the macOS slice.

### Fixed

- Preserve ordered ASF text attributes across saves and preserve APE front-cover descriptions.
- Remove stale MPEG grouping aliases, keep modeled ASF fields out of custom reads, and reject unsupported WAV, ASF and tracker write requests.
- Reject WAV Basic and Typed field deletions before staging whenever RIFF INFO currently supplies the field (`INAM`, `IART`, `IPRD`, `IGNR`, `ICMT`, `ICOP`, `IMUS`, `IPRT`, `ICRD`), while preserving ID3-only deletions and Raw/Structured INFO editing.
- Preflight WAV track text clears against `IPRT` before native mutation.
- Verify native MPEG fields after legacy promotion, retain explicit dates on the first MPEG write, and preserve field owners when a legacy tag is promoted.
- Keep authoritative ID3v1 years and allow removal of an emptied legacy tag.
- Classify empty primary ID3v2 save failures consistently and prevent lossy ID3v2.2 rewrites.
- Preserve embedded ID3v2.3 tags during edits and reject unsupported native metadata requests before staging.
- Apply canonical `TIT1`/`GRP1` Content Group and Grouping owners in the low-level full-model writer for ID3-backed formats and retire the old `TXXX` fallbacks.
- Reject a structured read that changes during extraction with `TagLibManagerError.fileChanged` instead of a generic underlying read failure.
- Replace the unreachable UTF-8 `©lyr` check in `ExtractMP4Metadata` with the Latin-1 atom key and cover native `©lyr` coexistence with a `LYRICS` freeform atom.

### Testing

- The `0.8.5` source declares 472 Swift Testing tests in 91 suites, 182 XCTest declarations and 100 Python policy regressions. No canonical `validate-contracts.sh` campaign is recorded for the release source `14e8d7c`; its bare strict Debug run passed 471 of 472 Swift Testing declarations in 91 suites, with the sole failure the sandbox setuid/setgid precondition in `CleanRoomPrivilegeTests`. The latest complete package campaign accepted `a84e23d` with Debug and Release (449 Swift Testing in 87 suites), 92/92 scenarios, 45/45 calibration, ASan, TSan, both consumers, five minimum-platform builds and the privilege regression, but does not cover the later commits through `14e8d7c`.

### Documentation

- Finalize the changelog, README, hub, migration, installation, status, testing, development and reference pages for the `0.8.5` release boundary, including the r3 binary, authoritative tag ownership, the post-`0.8.4` write corrections and the release source's evidence scope.

## [0.8.4] - 2026-11-30

Released from source `5ec8ab9`, which merges the MP4 editor and preservation work; see [Status](docs/operations/STATUS.md) for the latest recorded evidence and its limits. The release adds public editor API without removing any public signature, and keeps mapping contract 2.2 and the TagLib 2.3.1-r2 binary. MP4 saves now preserve untouched `ilst` atoms byte-for-byte or reject before commit; read [Migration](docs/operations/MIGRATION.md#migrating-from-0-8-3-to-0-8-4).

### Added

- Expose the 15 writable non-PropertyMap native MP4 atoms (`plID`, `atID`, `cnID`, `geID`, `stik`, `purd`, `apID`, `cmID`, `sfID`, `hdvd`, `sdes`, `rtng`, `©dir`, `©pub`, `©con`) through `MetadataSnapshot.editableMP4Fields` and add `applyMP4MetadataEditorPatch`, which applies native atom edits and an exact `RawMetadataPatch` in one version-guarded, verified transaction. Empty editor patches still check `expectedVersion`, optional audio identity and file readability, and `MP4MetadataEditorField` has a public initializer.

### Fixed

- Fix an out-of-bounds read when reporting an unpreservable MP4 atom. The save returns an unsupported-write error and leaves the file unchanged.
- Preserve untouched MP4 `ilst` atoms byte-for-byte in their original relative order across MP4 saves, including duplicate same-key occurrences, case-colliding iTunes freeforms, binary type-0 `data` freeforms, mixed UTF-8 and UTF-16BE duplicate sequences, non-zero `data` locales such as Canadian French `0x43411A41`, UTF-16BE `data` type `2` text atoms such as `©cmt` and `©pub`, non-UTF-8 `data` type flags and multi-locale `data` sub-atoms. Reject atomically without modifying the file when preservation is impossible, an ambiguous PropertyMap edit targets colliding freeforms, an empty `stringList` freeform shell would be emitted, or an explicit write, deletion or full-surface replacement targets an unparsed atom.
- Preserve single-owner MP4 storage and original freeform case and locale bytes across raw deltas, structured `properties` (`includeProperties: true`) and whole-map `.replace` writes for TagLib-mapped 4-character native atoms (such as `©nam`/`TITLE`, `ownr`/`OWNER`, `©grp`/`GROUPING`, `©day`/`DATE`, `pgap`/`GAPLESSPLAYBACK`, `shwm`/`SHOWWORKMOVEMENT`) and custom or mapped freeforms. Reconcile non-shadowed freeforms by TagLib-projected `PropertyMap` key so separate visible keys (such as `MusicBrainz Album Type`/`RELEASETYPE` alongside `MUSICBRAINZ ALBUM TYPE`, `MusicBrainz Artist Id`/`MUSICBRAINZ_ARTISTID` alongside `MUSICBRAINZ ARTIST ID`, `MusicBrainz Album Id`/`MUSICBRAINZ_ALBUMID` alongside `MUSICBRAINZ ALBUM ID`, and `BARCODE`/`UPC`) never cross-delete or cross-overwrite. Standalone alias freeforms update without synthesizing canonical duplicates; shadowed deletions fail closed across delta and `.replace`; ambiguous PropertyMap writes over shared projections reject atomically; structured MP4 writes verify untouched visible properties; and MP4 `.replace` verification compares exact keys without alias folding.
- Reject raw and structured `properties` MP4 writes of non-canonical native-atom alias keys (`ITUNESGAPLESS`, `SHOWMOVEMENT`, `ITUNESOWNER`, `TVSHOWSORT`, `MOVEMENT`, `ENCODERSETTINGS`, `ALBUM ARTIST`, `CONTENTGROUP`, `YEAR`, `TRACK`/`TRACKTOTAL`/`TOTALTRACKS`, `DISC`/`DISCTOTAL`/`TOTALDISCS`) when no matching legacy freeform already exists, preventing duplicate freeform synthesis.

### Testing

- Add `MP4MetadataEditorTests` to the required-test and contract inventories, add 18 MP4 editor and preservation calibration mutants, and raise the declared gate floors to 327 Swift Testing declarations in 56 suites, 82 catalog scenarios and 98 Python policy regressions. No full acceptance run is recorded for this release source.

### Documentation

- Finalize the changelog, README, hub, migration, installation, status, testing and reference pages for the `0.8.4` release boundary, including the native MP4 editor and the release source's evidence scope.

## [0.8.3] - 2026-11-25

Released from source `5b0bf5f`, which merges the Store ID validation fix; see [Status](docs/operations/STATUS.md) for the latest recorded evidence and its limits. The release keeps mapping contract 2.2, the TagLib 2.3.1-r2 binary and every public signature. Store ID ranges differ between text-backed tags and MP4 atoms; read [Migration](docs/operations/MIGRATION.md#migrating-from-0-8-2-to-0-8-3).

### Fixed

- Preserve large iTunes Store IDs in text-backed tags and in MP4 Album and Catalog ID atoms. Apply the 32-bit bound to the MP4 Artist and Genre ID atoms.

### Changed

- Expose format-independent `0...Int.max` bounds for Album, Artist, Catalog and Genre Store IDs in the typed schema; the patch writer enforces the narrower MP4 Artist and Genre limits.

### Documentation

- Finalize the guide, migration, status and reference pages for the `0.8.3` release boundary, including the native Store ID ranges and the release source's evidence scope.

## [0.8.2] - 2026-11-23

Released from source `ac175ad`, which merges the MP4 diagnostic fix; see [Status](docs/operations/STATUS.md) for the latest recorded evidence and its limits. The release keeps mapping contract 2.2, the TagLib 2.3.1-r2 binary and every public signature. Update diagnostic-string expectations when upgrading from `0.8.1`; read [Migration](docs/operations/MIGRATION.md#migrating-from-0-8-1-to-0-8-2).

### Fixed

- Format MP4 diagnostic items using their native types. The ItemMap reports the number of embedded covers and each cover's size in bytes.

### Documentation

- Finalize the guide, migration, status and reference pages for the `0.8.2` release boundary, including the MP4 diagnostic display format and the release source's evidence scope.

## [0.8.1] - 2026-11-17

Released from the package-only Debug acceptance of source `558df00`; see [Status](docs/operations/STATUS.md) for the recorded gates and their limits. The release keeps mapping contract 2.2, the TagLib 2.3.1-r2 binary and every public signature. The behavior changes below are consumer-visible; read [Migration](docs/operations/MIGRATION.md#migrating-from-0-8-0-to-0-8-1).

### Numbering

- Resolve ordinary typed, Basic and `MetadataPatch.numberText` track/disc edits, plus the direct `writeTrackNumberText` API, atomically: explicit component first, canonical native sibling next, unambiguous legacy evidence last. Retire recognized `AUDIOMATOR_*_TEXT` and `TAGLIBAUDIOMETADATA_*_TEXT` provenance of the edited group in the same staged transaction; untouched groups, foreign namespaces and unrelated fields survive.
- Treat explicit zero as presence intent. `5/0` and an empty total after a slash store zero and never recover the previous total; only an omitted total resolves. Apply the rule consistently through the Swift facade, direct bridge, MP4 native and PropertyMap paths, and ID3 inventory parsing.
- Reject opaque partial recovery. Malformed or multi-value private evidence cannot supply a missing canonical component; typed and number-text writes fail with `ambiguousNumberRecovery` before staging, while a valid native component remains authoritative and a full explicit replacement succeeds.
- Retain the documented boundaries: a Basic full-model edit that leaves an already-zero total unchanged is not clear intent, and low-level bridge/raw writes still preserve unmodeled private owners.

### Tests

- Add the 60-cell facade/bridge intent matrix, the 30-cell verification-disabled matrix, recovery/opaque/retirement/ID3 sequences, contract scenarios, assertion budgets and ten targeted calibration mutants across the two repairs. The canonical lane now reconciles 36 contracts, 81 scenarios and 23 mutants, with 306 Swift Testing declarations in 55 suites and 97 policy regressions.

### Documentation

- Separate the `0.8.0` release boundary from the then-unreleased numbering work, and refresh the hub, status, migration, preservation, writing, architecture, testing and mapping-test pages.
- Finalize the guide, reference, operations and records pages for the `0.8.1` release boundary, including the 0.8.0-to-0.8.1 migration path, the expanded contract lane and the refreshed records index.

## [0.8.0] - 2026-11-15

### Breaking API cleanup

- Remove the typed `.date` YEAR alias, obsolete facade read/write and failure-policy overloads, old function-reference arities, Boolean advisory setters/verification expectations, and outdated capability/error aliases. See [Migration](docs/operations/MIGRATION.md#migrating-from-0-7-3-to-0-8-0).
- Remove ignored, contradictory native-target hints and old bridge-selector probing. Native mapping contract 2.2, file read aliases, exact preservation and explicit legacy numbering recovery remain supported.
- Compile production and tests without a deprecation-warning exception.

### Public write-contract repairs (2026-11-15)

- Close public native numeric codec/range bypasses across structured, scalar, whole-model and raw writes. Reject unsupported inherited padding without deleting number owners, preserve protected legacy date evidence, and validate numberText intent before staging.
- Reject incompatible structured write payloads before mutation: MP4 reserved-atom codecs/ranges, noncanonical or unknown ASF types, and collections the destination does not consume. Bound generated number padding to 64 and preflight numberText ranges under the captured version.
- Preserve legal ID3v2.3 frame-status flags and bounded grouping while keeping compression/encryption fail-closed; locate DSDIFF ID3 only through declared `PROP` children.
- Preserve schema-known but unmodeled owners and private numbering provenance in whole-model writes, while keeping modeled nil as replacement removal.
- Normalize MusicBrainz TXXX alias cleanup and canonical-key MP4 freeform raw edits; pass observed ID3 versions through every WAV/AIFF save.
- Align XM tracker-name execution with capability, correct role value kinds, MP4 total intPair descriptors and semantic dictionary normalization, and document best-available aggregate capability.
- See the [remediation record](docs/records/remediation/REM-2026-11-15-public-write-contract.md) and [acceptance record](docs/records/verification/VER-2026-11-15-public-write-release-acceptance.md).

### Diagnostic repairs

- Preserve low-level Content Group, ARTISTS, ReplayGain peaks and unknown advisory codes; apply native ASF updates and retire advisory aliases.
- Verify APE release fields through their engine projection and reject inconsistent Basic number text per pair while allowing total-only updates.
- Fail closed on concrete ID3v2.3 date edits and unpreservable layouts across mutation entry points. Bind structured preservation to its observed version; preserve independent TXXX identities and exact date arrays.
- Remove the MP4 `covr` owner on explicit artwork clear. Require every diagnostic remediation regression in the strict gate.

### Independent-review fixes

- Verify advisory absence after the final erase stages, fixing false failures for ASF/WMA read aliases. Distinguish unknown raw codes from absence in exact verification.
- Preserve unchanged unknown advisory owners during Basic edits across native text, ID3 and ASF paths, with native readback checks.
- Retry failed initial capability-descriptor loads, remove an unused dump parser, correct read-only advisory documentation and document changed registry introspection.

### Architecture and selective I/O

- Separate facade contracts, snapshot values, native projection reads, regular-file identity and atomic transactions into explicit internal ownership boundaries. Require complete native views for full reads and verification; make storage planning accept explicit format evidence.
- Skip unrequested native Basic/custom/artwork/date projections, use validation-only reads for transaction preflight, and request only the needed view from direct bridge Basic/raw/structured readers. Bound facade native-read temporaries with a local autorelease pool.
- Remove uncalled retention/verification helpers, redundant constructor/read arities, Bool-only write wrappers, the unused facade extraction mask, and obsolete canonical-alias/collision registry shapes. Native-file aliases and explicit numbering recovery remain supported.
- Require all selective-projection contracts in the strict gate, including all 32 masks across 19 fixtures and three rich copies, facade value lifetime, and invalid-input atomicity. Retain all 48 baseline/final I/O measurements and observed regressions; see the [architecture record](docs/records/remediation/REM-2026-11-14-package-architecture.md).

### Performance and verification

- Reduce discarded transaction-readability projections and reuse same-open-file Xiph/APE property evidence, retaining parser credibility, version guards and complete semantic verification. Add 1/2/4/8-worker durable-write profiles and required preflight regressions.

- Cache immutable format descriptors while retaining per-extension support levels. Use per-read raw/MP4 indexes, including custom-field arrays, and remove a redundant pre-read identity lookup without caching concrete files.
- Require named cache/lookup preservation regressions in the full gate, retain Unicode/first-owner/array behavior, and add repeatable multi-container warmed Release I/O profiles.
- Require the checksum-pinned namespaced TagLib framework directly instead of silently accepting a legacy host framework.

### Contract test system

- Replace the matrix-only acceptance gate with a five-layer package contract system: a 907-row public-surface inventory, 34 contracts and 75 scenarios, 62 public adapters, independent native builders and oracles, 13-mutant defect calibration, and source-bound fail-closed evidence. `scripts/validate-contracts.sh` is now the canonical Debug/Release lane. See the [acceptance record](docs/records/remediation/REM-2026-11-15-test-system-acceptance.md).
- Require complete policy, inventory/catalog, scenario/adapter, manifest, and calibration evidence; reject filters, shards, stale or mixed logs, unexpected skips, unchanged placeholders, and partial calibration.
- Strengthen both package-owned consumers to perform real writes through declared products and verify independent native metadata and encoded audio.

### Documentation

- Finalize the guide, reference, operations, and records pages for the `0.8.0` release boundary, including the breaking-removal table, the contract acceptance lane, and the archived assignments.
- Refresh the README, documentation hub, installation, status, testing, mapping acceptance, migration, and records index for `0.8.0`.

## [0.7.3] - 2026-11-12

### Fixed

- Route MP4 Comment/Lyrics through native atoms; preserve exact untouched MP4 and ID3 date owners, including absence, across PropertyMap replay.
- Keep low-level YEAR/DATE reads independent on MP4, ID3, Xiph and APE; prevent scalar custom-field replay from collapsing unchanged native arrays.
- Preserve existing MP4 custom-field name spelling, structured string-list whitespace and unchanged arrays during whole-map read/modify/write.
- Keep Artist independent from ARTISTS; verify ASF native Date removal without falling back to WM/Year, and keep YEAR/DATE separate in raw replacement comparison.
- Route ASF semantic custom fields through native attributes, reconcile edited case aliases, and verify their actual native values.

### Tests

- Add 8,282 independent native-state cases across MP4, ASF and thirteen additional containers, covering sparse dates, all MP4 fields together, adversarial date arrays and eleven explicitly inventoried public write families.
- Require new matrices and reviewed declaration floors in the mixed-framework gate; add tampering regressions without relaxing existing failures or skips.

### Documentation

- Finalize the guide/reference set for the `0.7.3` release boundary, including native-owner preservation across PropertyMap replay and low-level reads, MP4 Comment/Lyrics native routing, ASF custom-field ownership, and the sparse-state gate evidence.
- Refresh the README, documentation hub, installation, status, testing, mapping acceptance, migration, and records index for the `0.7.3` release.

## [0.7.2] - 2026-11-11

### Fixed

- Preserve unchanged Basic date arrays, malformed existing text, duplicate values, whitespace and absence across MP4, ID3, Xiph and APE-backed formats; bind the preservation read to the transaction version.
- Separate ID3/ASF Encoded By from Encoder Settings, retire explicitly edited MP4 compatibility aliases in Basic and low-level writes, and retain untouched MP4 owners exactly.
- Decode MP4 track/disc pair components as unsigned 16-bit values across Basic, structured and number-text reads, including 32768…65535.
- Verify Basic standalone Date and Content Group, structured ID3 text removals, ASF Content Group projections and APE Album Artist/Remixer engine aliases correctly.
- Write generic ID3-container Basic dates through native owners instead of creating a spurious `TXXX:YEAR`.
- Preserve independent Content Group, Grouping and Work ownership in ID3 and Xiph/APE reads and semantic verification; do not confuse TIT1's WORK engine projection with TXXX:WORK.
- Keep Encoded By and Encoder Settings independent in MP4 and native text reads; allow the MP4 ENCODING projection only with exact untouched-native-owner verification.
- Write MP4 Movement Number/Count to independent integer atoms ©mvi/©mvc in semantic, Basic and number-pair bridge paths; retire only edited legacy aliases and preserve sibling components during mixed patches.
- Reject unrepresentable MP4 movement values outside 0...32767 before writing rather than truncate or substitute freeforms.
- Permit MP4 Content Group-only set/replace/remove by recognizing the engine's GROUPING projection of ©grp, while verifying untouched native Grouping and Work atoms independently.
- Keep absent MP4 Content Group empty instead of falling back to an independent Grouping value during reads and removal verification.

### Tests and capabilities

- Add independent APE, Ogg Vorbis/Opus, ASF and ID3-container lifecycle matrices, Basic native-date preservation matrices, MP4 pair boundary coverage across four writers, and malformed/extended-size MP4 probe vectors.
- Require named evidence for all audit regressions and added matrices; compile both test configurations with warnings as errors except intentional deprecated-API diagnostics in the test target.
- Enable native ID3 frame upserts for DSF/DSDIFF; retain explicit rejection of unsupported comment/lyric collection replacement.

### Documentation

- Finalize the guide/reference set for the `0.7.2` release boundary, including Basic date preservation, ID3v2.3 date read-only behavior, MP4 movement/pair bounds, encoder and Content Group ownership, and DSD structured frame upserts.
- Add the mapping test acceptance strategy to the documentation hub and document the full-suite gate, named evidence rules, and current limits.

## [0.7.1] - 2026-11-10

### Added

- Optional primary ID3 tag version evidence on `StructuredMetadata`, retaining the existing initializer signature.

### Fixed

- Gate unverified ID3v2.3 semantic date edits as read-only before mutation instead of permitting destructive/coercing writes.
- Keep native YEAR and DATE independent during Xiph/APE reads, semantic writes, raw deltas, full raw replacement, and Basic/number/advisory PropertyMap replay. Preserve untouched native date spelling, value arrays, malformed text and item types.
- Verify untouched ID3/MP4 date owners instead of treating the engine DATE projection as a second independently stored field; allow only value-preserving legacy YEAR promotion when creating the first ID3v2 tag.
- Verify FLAC comments through their active Xiph surface rather than requiring a secondary ID3 comment collection.
- Route qualified MusicBrainz recording identifiers through the UFID owner codec for set/replace/remove, rather than treating the owner URL as a frame ID.
- Infer semantic write capability from the primary write family, not every secondary readable tag surface.

## [0.7.0] - 2026-11-09

### Added

- Package-side implementation of `AM-TLAM-MAPPING-2.2`: an explicit semantic/native target registry, declarative `MetadataMappingCatalog`, native target capability states, and a 101-case `MetadataFieldKey` surface.
- `year` (canonical YEAR) and `standaloneDate` (independent DATE), plus `contentGroup`, `artists`, `replayGainTrackPeak`, and `replayGainAlbumPeak`.
- MP4-exclusive identities for director, account, composer/country IDs, gapless, HD video, owner, rating, show movement, store description, TV episode/network/season/show/sort, and native media kind. `rate` is read-only for typed writes.
- Gated MKV target registrations for TV episode and season (`PART_NUMBER@TargetTypeValue=50/60`), with no advertised write capability.
- `numberingInventory(at:)`, `planNumberNormalization(at:policy:groups:)`, and `applyNumberNormalization(_:to:expectedVersion:)`, with exact native/legacy/private component states and version-guarded retirement.
- `explicitAdvisoryRawValue` for unknown existing advisory codes and exact native provenance.

### Changed

- YEAR is complete stored text and is no longer truncated to four characters. YEAR, DATE, RELEASEDATE, and ORIGINALDATE are independent in reads, writes, Basic updates, and verification. MP4 `©day` is YEAR; RELEASEDATE and DATE use explicit freeform extensions.
- `updateBasicMetadata` and `replaceBasicMetadata` no longer reconcile MP4 dates; `MetadataValidationError.conflictingMP4Date` is retained only for source compatibility.
- Conductor writes `©con`, publisher `©pub`, work `©wrk`, content group `©grp`, grouping `GROUPING`, encoded-by `©enc`, encoder settings `©too`, and media type `MEDIA` on MP4.
- Basic preservation uses exact native collections instead of whole-map engine `PropertyMap` replay.
- Typed pair edits recover a sole valid orphan total before writing the native pair.

### Documentation

- Rebuilt the documentation system around the code: guides, generated API/model/field/format references, an authoritative Swift mapping catalog and generated matrix, corrected contracts, and stronger documentation checks.

### Removed

- Default-write creation and renaming of the private `AUDIOMATOR_*_TEXT` and `TAGLIBAUDIOMETADATA_*_TEXT` MP4 namespaces, including formatted-number convenience APIs.

### Fixed

- Field write-capability queries honor read-only and unavailable native targets instead of treating a PropertyMap alias as write permission. MP4 `RATE` remains readable but reports `.unsupported` for writes; PropertyMap-only tracker allowlists retain their behavior.
- Number normalization preserves native Xiph/APE/ASF fields, isolates track/disc removals and checks untouched native arrays.
- Plans remain bound to their captured version; a newer expected token cannot authorize a stale plan. Selected replacements, nil/absence verification and empty group plans now follow their explicit scope.
- Native-versus-legacy conflicts require explicit resolution; private-only pairs can be recovered before their exact source atoms are retired.
- Track/disc edits no longer resolve an unselected ambiguous group. Formatted convenience writes preserve recoverable orphan totals.
- MP4 total-only pairs and ID3 /total text retain totals when only the number is removed; native MP4 pair bounds are checked before staging.

- Advisory present `0` is distinct from absence and is not lost on unrelated writes; unknown codes such as MP4 `4` are preserved rather than recoded.
- MP4 store IDs, TV numbers, Boolean atoms, and exclusive text/atom fields read back through their exact native locations.
- ID3 date writes preserve the existing tag major version and replace frame values instead of appending a second value.
- Supplying both the deprecated `.date` YEAR spelling and `.year` in one typed patch now rejects before staging with `MetadataPatchValidationError.conflictingYearRepresentations`.
- Stale summary assertions for MP4 single-date ownership, private-number migration, legacy advisory recoding, and padded MP4 text were replaced with target-contract assertions.

## [0.6.0] - 2026-10-25

Changes since `0.5.3`.

### Added

- Opt-in audio-content continuity: `MetadataAudioContentIdentity` tokens on full and Basic snapshots for RIFF WAVE, AIFF/AIFF-C, and native FLAC, with bounded SHA-256 streaming and container-specific metadata exclusions. Typed and raw rebase overloads require both the baseline audio token and the exact current file version. See [the continuity contract](docs/explanation/AUDIO_CONTENT_CONTINUITY.md).
- `MetadataValidationError`, `operationFailed`, role-qualified and partial-pair patch errors, `ArtworkVerificationExpectation.skip`, and `operationFailedWithUnderlying`/`underlyingError` for preserving native and filesystem causes.
- `expectedVersion` on structured, whole-map raw, and low-level tag writes.
- Dedicated structured artwork paths for raw AAC, APE/WavPack/Musepack, ASF, and TrueAudio; artwork verification checks container-supported MIME type, picture type, description, and image data.
- Regression and fixture coverage: pinned DSF, DSDIFF, APE, and Musepack fixtures; a generated AIFF fixture; independent ASF, MP4, ID3, and RIFF checks; 22 clean-room regressions; 14 audio-identity cost and race tests; opt-in corpus and benchmark coverage. TrueAudio structured ID3 collections are exposed, and legacy reader, erase, deprecated, and version-aware source-compatibility coverage is expanded.
- A complete public reference layer: the Swift API reference, generated metadata field schema, and dedicated Objective-C bridge reference, backed by structural documentation checks and an indexed engineering-record archive.

### Changed

- Raised the minimum Swift tools requirement from 6.0 to 6.4. Swift 6.0/6.1 reject the source syntax and Swift 6.3 cannot import macOS 26.5/27 SDK modules, so only the current Swift 6.4 toolchain can compile the package against current Apple SDKs. README, installation, API, development, migration, consumer manifests, and CI were aligned.
- Unified native ID3 numbering across MPEG/AAC, WAV, AIFF, TTA, DSF, and DSDIFF. Native number pairs are authoritative over conflicting freeform aliases, and qualified scalar comment/lyric patches now replace or remove the complete represented collection.
- MP4 freeform patches use schema-native storage with semantic verification and alias cleanup. Basic updates reconcile single-field dates, and raw native atom keys reject in favor of structured atoms.
- Basic writes now preserve full recording-date arrays and aliases, native ID3 comment and lyric languages/descriptions, omitted artwork, schema-known fields outside `BasicMetadata`, and custom-field case identity. Intentional edits clear stale aliases.
- Structured `properties` writes are deltas against the current PropertyMap; non-empty properties require `includeProperties`, empty arrays delete one key, and verification compares the requested values.
- WAV typed writes target ID3v2 while preserving RIFF INFO; `.id3v2Only` strips it, and raw merges preserve hidden MP4 atoms and WAV INFO. Whole-map `.replace` no longer injects private number-formatting atoms.
- ASF structured attributes upsert without clearing siblings, and native erase clears the complete attribute map. Privileged files are rejected before transactional staging, and unreconciled TrueAudio APEv2 metadata rejects before commit.
- Restored the deprecated `.warn` source spelling without permitting an unverified commit; verification mismatches continue to abort. Durability uses `F_FULLFSYNC` with an `fsync` fallback, and `.durable` is documented as an OS-level flush rather than a hardware guarantee.
- Documentation is organized around canonical owners for installation, usage, API, fields, formats, preservation, transactions, architecture, testing, status, migration, and development. Historical audits, reviews, remediation, verification, migrations, and maintenance logs live under `docs/records/`.

### Fixed

- WAVE `bext`/`iXML` metadata is excluded from the audio identity so TagLib chunk relocation does not invalidate metadata-only continuity. Three regressions cover relocation, consecutive guarded writes, and audio/format rejection.
- MP4 freeform identity, native alias cleanup, custom-field case, track/disc preservation, date reconciliation, and artwork verification no longer disagree between Basic, Patch, and native storage.
- Qualified ID3 comment and lyric scalar patches own the complete represented collection; opaque APIC/COMM/USLT frame edits are rejected in `id3v2Frames`. MPEG and TrueAudio writes promote visible legacy fields before creating ID3v2 and retain secondary tags.
- Number-total canonical keys, stale MP3/WAV total frames, partial paired-component removal, and native ID3/MP4 pair updates are repaired; unrepresentable partial removal rejects before mutation.
- ASF WORD updates no longer add conflicting DWORD siblings, ambiguous widths and overflow reject, totals persist in native number/total text pairs, and unsupported GUID encoding rejects before mutation.
- Basic custom-field deletion and verification compare values rather than key presence; embedded NULs and role-qualified typed patch fields reject before mutation; raw merge keys normalize case and conflicting variants reject.
- WAV INFO/ID3 surface handling, RIFF policy persistence, ALAC codec/bit-depth reporting, multi-value capability flags, MP4 date schema filtering, AAC artwork, and ASF Basic custom/advisory persistence are corrected.
- Native and filesystem errors retain their underlying cause, and legacy writer function-reference signatures remain available through forwarding overloads alongside version-aware APIs.

## [0.5.3] - 2026-09-22

Tag target `03473c9`; changes since `0.5.2` (`62dcf9b`). The summary was reconstructed from the tag boundary during verification hardening; the tag target date is not asserted to be the publication date. Entries that were beneath `Unreleased` at the tag are included because they were present in the tagged source; their exact earlier boundary was not reconstructed.

### Added

- Focused Basic snapshots through `readBasicSnapshot(from:)`, with `updateBasicMetadata(at:_:)` routed through that path instead of constructing a comprehensive structured inspection.
- Explicitly named `replaceBasicMetadata` and version-checked `updateBasicMetadata`.
- `bestEffortMetadata`, `bestEffortRawMetadata`, `bestEffortRawMetadataText`, and `bestEffortStructuredMetadata` conveniences.
- Throwing `probeFile(at:)`, plus `capability(forExtension:)`, `isReadableExtension`, and `isWritableExtension` for declared extension discovery.
- Same-volume copy-on-write staging through `copyfile`, with ordinary-copy fallback, retaining ACL, xattr, and stat preservation and the atomic verification/commit sequence.
- `MetadataWriteResult.commitStatus` for committed parent-directory durability uncertainty, and a typed low-level committed-but-durability-uncertain error contract.

### Changed

- Deprecated ambiguous whole-object write names that could make a sparse `BasicMetadata.empty` value look like a partial update.
- Removed the obsolete `failurePolicy` parameter from primary verified-write APIs; verification mismatches always abort. Deprecated overloads and the one-case policy type remain for source compatibility.
- Deprecated the lossy `isExplicit` setter; the Boolean remains a read projection while mutations use the four-state `explicitAdvisory` model.
- Deprecated ambiguous optional read names that silently collapse read errors, and ambiguous legacy extension lookup names.
- Removed transaction-bypassing in-place mutators and coordination helpers from the public Low-Level header; the facade imports them from a dedicated non-product implementation target.
- Unified `artistType` on `MUSICBRAINZ_ARTISTTYPE` as the canonical PropertyMap key.
- Full PropertyMap replacement verification compares the complete visible result, including removal of omitted keys; multi-value writes expose explicit `.replace` and `.merge` modes.
- Made capability lookup expressions explicit enough to compile consistently across supported CI Swift toolchains.

### Fixed

- Formatted track and disc patch intent is independent, including unchanged, set, and remove semantics, so editing one pair cannot rewrite the other.
- Unsupported RIFF INFO synchronization fails before mutation begins.
- Preserved the untouched total component when patching WAV track or disc numbers stored in native ID3v2 number pairs, and verified both components after partial pair updates.
- Native MP4/M4A `trkn` and `disk` pairs are authoritative over conflicting legacy freeform number aliases; number writes remove those aliases so totals cannot become stale.

### Documentation

- Documentation and maintenance records were completed at the tagged baseline.

## [0.5.2] - 2026-09-18

Tag target `62dcf9b`; changes since `0.5.1` (`cafcf40`). The summary was reconstructed from the tag boundary.

### Changed

- Clarified write contracts and separated unsafe in-place bridge APIs into the internal module.

### Fixed

- Distinguished read-content identity changes from status-only changes.

### Documentation

- Finalized the maintenance journal at the tagged baseline.

## [0.5.1] - 2026-09-16

Tag target `cafcf40`; changes since `0.5.0` (`283caba`). The summary was reconstructed from the tag boundary.

### Added

- Exact raw deltas, stale-snapshot checks, stable same-entry coordination, and precommit verification.
- Content-based Ogg detection and bounded identification reads.
- Transactional FLAC artwork and WAV INFO preservation.
- Formatted number-patch support and exact WAV number text.
- Opt-in snapshot throughput and corpus checks.

### Changed

- Separated recording and release date storage.

### Fixed

- Repaired split number storage and preserved totals during partial updates.

### Documentation

- Documented transaction guarantees.

## [0.5.0] - 2026-09-01

### Added

- Added `MetadataSnapshot` and `MetadataPatch` for one-session comprehensive
  reads and omission-safe, verified partial edits.
- Added evidence-based format support levels and fixture-backed Ogg FLAC and XM
  round-trip coverage.
- Added the explicit `TagLibAudioMetadataLowLevel` product and cross-language
  metadata-schema consistency tests.
- Added schema-aware typed patch validation and a typed
  `committedButDurabilityUncertain` post-rename transaction outcome.
- Added container-native Patch mutation for MP4 track/disc pairs and advisory
  values, plus schema-aware custom-key and numeric constraint validation.

### Changed

- Upgraded the published dynamic binary from TagLib 2.1.1 to 2.3.1 and
  namespaced its framework, install name, bundle identifier, headers, and module
  map.
- Removed nested facade transactions so edits use one staging copy, and unified
  basic/raw/structured extraction into one TagLib session.
- Added selective projection extraction and consolidated Basic/PropertyMap
  post-write verification into one parser session.
- Split PropertyMap preservation extraction from raw ID3 frame enumeration so
  Basic reads and ordinary verification avoid unused raw-frame construction.
- Narrowed the process-wide lock to TagLib object lifetimes and moved transaction
  filesystem work outside it.
- Split the bridge transaction coordinator into a dedicated Objective-C++
  translation unit and centralized dual-version TagLib header selection.

### Fixed

- Structured ID3v2 text and `TXXX` writes now preserve native ordered value
  lists. `TXXX` descriptions remain frame identity rather than being duplicated
  into `StructuredID3v2Frame.values`, and post-write verification compares value
  cardinality, ordering, and contents instead of joined display strings.
- Structured ID3v2 and ASF artwork now preserve valid picture type code `0`
  (`Other`). Artwork verification checks container-supported MIME type, picture
  type, description, and image data rather than image bytes alone.
- Earlier work advertised PropertyMap-level TrueAudio/TTA Structured writes, which
  matches its implemented mutation path; Structured reads continue to expose its
  ID3v2 container.
- Preserved rich metadata omitted from basic writes, including raw multi-values,
  structured entries, artwork MIME information, and four-state advisory data.
- Preserved untouched standard multi-value fields during Basic writes without
  splitting normalized display strings, and made patch Boolean false distinct
  from field removal.
- Preserved schema-known fields outside `BasicMetadata`, defined Basic custom-key
  absence as preservation rather than deletion, and made preservation provenance
  caller read-only.
- Preserved omitted MP4 track/disc pair components, updated track totals in the
  native pair, and prevented contradictory native/freeform advisory values.
- Kept generic PropertyMap track/disc numbers and totals in separate canonical
  keys instead of redundantly encoding totals in both fields.
- Removed all recognized conflicting MP4 advisory aliases when making native
  `rtng` authoritative.
- Canonicalized MP4 advisory writes across Basic and Patch APIs, and prevented
  ordinary Basic writes from introducing private AudioMator track/disc formatting
  atoms into standard-only files.
- Restored the distinct absent, not-explicit, explicit, and clean advisory states;
  canonical MP4/M4A writes now emit `rtng` values `0`, `1`, and `2` respectively
  for the three present states while retaining legacy `rtng = 4` read compatibility.
- Synchronized existing AudioMator MP4 track/disc formatting provenance after
  Basic numeric edits while keeping native `trkn`/`disk` authoritative and
  preserving unchanged formatted text during unrelated edits.
- Made `.remove` the explicit unset operation for track/disc pair components,
  rejected integer zero for those fields, and preserved omitted native ID3
  movement number/count components in `MVIN`.
- Rejected typed Patch fields before staging when a format publishes a reliable
  explicit writable-field allowlist, without restricting Raw APIs.
- Normalized Patch text and arrays once for mutation and verification, rejected
  empty values in favor of `.remove`, and stopped ordinary MP4 number patches
  from injecting new AudioMator-specific formatting atoms.
- Separated semantic equality from ephemeral UI identity and rejected numeric
  overflow at bridge boundaries.
- Flushed committed directory entries and reported post-rename durability
  failures without claiming rollback.

## [0.4.5] - 2026-08-27

### Fixed

- Serialized all Objective-C++ entry into TagLib to prevent concurrent M4A
  imports from racing TagLib 2.1.1's lazily initialized global MP4 item maps.
- Added a 12-worker, six-file M4A read stress test covering 300 facade reads.
- Audited equivalent mutable global state in ID3v2, RIFF/WAV, ASF/WMA, common
  handlers, and FileRef; documented the package concurrency contract and added
  concurrent cross-format read/write regression coverage.
- Kept mutex acquisition inside every Objective-C++ exception boundary so lock
  failures are converted to the established NSError or safe-return behavior.

## [0.4.4] - 2026-07-28

### Changed

- Completed the checksum-pinned TagLib binary release workflow and pointed the
  package manifest at the published immutable XCFramework asset.
- Prevented binary-release-only changes from unnecessarily triggering the main
  package CI workflow.

## [0.4.3] - 2026-07-25

### Added

- Added public-API compatibility regression tests for the Objective-C selector
  surface and the Swift facade's existing model nesting and write-result types.
- Added coverage for verification rollback, read-only capability schemas, raw
  merge preservation, structured ID3v2 chapter/table-of-contents/podcast
  round trips, unsigned ASF values, and concurrent destination changes.
- Added strict warning builds, a five-target Apple platform matrix, a remote
  SemVer consumer check, and release-archive slice validation to CI.

### Changed

- Moved the TagLib XCFramework out of the source repository and into a
  checksum-pinned GitHub Release asset that is immutable by project policy.
- Added a single version configuration and release workflow so future TagLib
  upgrades rebuild, verify, and publish the Apple binary independently from the
  Swift package source.
- Split the 8,000-line Objective-C++ bridge and 2,600-line Swift manager into
  focused implementation files without changing the compiled bridge translation
  unit or public headers and signatures.
- Strengthened mutation identity checks with size and nanosecond modification
  and change times, including the interval between the Swift facade's two read
  snapshots.

### Fixed

- Preserved untouched multi-value fields when applying raw property-map merges.
- Kept structured container advisories visible without treating them as failed
  read-back verification under `failurePolicy: .throw`.
- Added structured write and verification support for ID3v2 `CHAP`, `CTOC`, and
  `PCST` frames, including validation of unsigned numeric bounds.
- Preserved the full unsigned 64-bit range for ASF QWord attributes and rejected
  numeric overflow instead of passing values through signed `NSInteger`.
- Returned the established unsupported-format error for erase requests against
  non-writable formats and stopped advertising storable schemas for read-only
  formats.
- Prevented manual binary-release runs from publishing a branch commit under an
  unrelated tag; the workflow now verifies the requested tag and peeled commit.

## [0.4.2] - 2026-07-25

### Fixed

- Packaged the macOS TagLib framework with the required versioned bundle
  layout so Xcode application validation accepts embedded copies.

## [0.4.1] - 2026-07-25

### Fixed

- Declared the vendored TagLib XCFramework directly in the root package so
  tagged and revision-based remote SwiftPM consumers can resolve the package.

## [0.4.0] - 2026-07-24

### Added

- Added `StructuredMetadataReplaceableCollection` and the `replacingCollections`
  argument to structured writes so callers can explicitly remove the final
  artwork, lyrics, or comment entry with an empty collection.
- Added typed chapter and table-of-contents fields to `StructuredID3v2Frame`,
  including element IDs, timing/offset values, child IDs, ordering flags, and
  embedded-frame counts.
- Added registry consistency tests and broader fixture coverage for advanced
  fields, structured artwork, boolean atoms, malformed APE items, and direct
  bridge mutation failures.

### Changed

- Structured MP4 and ASF writes now apply top-level artwork collections,
  including multiple images and explicit removal.
- Structured post-write verification now compares typed values and collection
  cardinality instead of accepting key-only or count-only matches.
- Swift and bridge mutation coordinators now reject symbolic-link destinations,
  validate transactional copies, and refuse to commit if the destination file
  identity changed during the operation.
- Xiph extraction now uses the shared guarded PropertyMap reader instead of a
  duplicate unchecked parser.

### Fixed

- Fixed ID3v2 movement numbering by storing movement number and count together
  in the valid `MVIN` frame (for example, `2/4`) instead of using the invalid
  three-character `MVC` identifier.
- Fixed structured MP4 boolean writes so textual true/false values preserve the
  requested value.
- Fixed extended `BasicMetadata` verification and round trips for release,
  work, people, ReplayGain, iTunes, MusicBrainz, AcoustID, movement, BPM, and
  compilation fields.
- Fixed original release dates being reported as current release dates.
- Fixed structured MPEG saves to preserve ID3v2-only output without duplicating
  legacy tags.
- Fixed binary APE items using familiar text keys from being interpreted as
  text values.

## [0.3] - 2026-07-23

### Summary

This release is the initial public extraction of the TagLib bridge from the AudioMator app codebase into a standalone Swift Package. Every commit since the initial extraction (`5185e5d`) adds new API surface; nothing was removed from the pre-extraction internal bridge.

### Added

#### Documentation
- Added `docs/SUPPORT.md` as the current source-of-truth API guide, covering basic metadata, raw property maps, structured metadata, format capabilities, verification, erase behavior, field registry usage, bridge APIs, and practical integration recipes.
- Replaced the long README API reference with a concise project overview, installation instructions, quick-start examples, and links to the current support guide and license notes.

#### Format capability descriptors (`8ce60e96`)
- Added `FormatCapability` and `StructuredMetadataSupport` Swift APIs.
- Added `TagLibMetadataManager.formatCapability(for:)` and `formatCapabilities`.
- Added ObjC++ bridge capability dictionaries so readable/writable extension lists, support checks, and UI capability metadata are derived from one descriptor table.
- Added `MetadataFieldRegistry.schemas(withMappingsFor:)`, `schemas(storableIn:)`, and `schema(_:hasMappingFor:)`.
- Added unit tests that keep extension support, writable support, structured support caveats, and field schema filtering aligned with the capability table.
- Reduced repeated pure-PropertyMap write logic for tracker/module formats through a shared helper.

#### Fixture coverage (`8272d9f7`)
- Registered test audio and artwork resources in `Package.swift` so fixture-based tests run under SwiftPM.
- Added fixture round-trip tests across MP3, M4A, FLAC, AAC, OGG, and WAV.
- Added coverage for basic metadata writes and clears, artwork writes/removal, raw property map replace/merge behavior, multi-value property writes, structured metadata writes, and erase verification.

#### Format capability APIs (`53487c34`)
- `TagLibMetadataManager.isReadableFormat(_:) -> Bool`
- `TagLibMetadataManager.isWritableFormat(_:) -> Bool`
- `TagLibMetadataManager.readableExtensions: [String]`
- `TagLibMetadataManager.writableExtensions: [String]`
- Extended readable format set to include: `m4r`, `m4v`, `3g2`, `aifc`, `afc`, `dsdiff`, `shn`, `mod`, `module`, `nst`, `wow`, `s3m`, `it`, `xm`.
- `shn` (Shorten) is readable only — TagLib 2.1.1 does not support writing it.
- MOD-family formats (`mod`, `s3m`, `it`, `xm`) are now writable via the unified PropertyMap pipeline.
- `TagLibMetadataExtractor.isWritableFormat(_:)` and `writableExtensions()` added to the ObjC++ bridge header.

#### Verification and error handling (`18fa3357`)
- `TagLibMetadataManager.readMetadataResult(from:) throws -> BasicMetadata` — throwing read; replaces the optional-returning `readMetadata(from:)` at call sites that need error propagation.
- `TagLibManagerError.failedToReadWithUnderlying(String)` — new error case carrying the underlying description.
- `TagLibManagerError.verificationFailed([String])` — new error case carrying verification warning strings.
- `TagLibManagerError.failedToRead` — **deprecated**; use `failedToReadWithUnderlying(_:)`.
- `TagLibMetadataManager.RawPropertyMapWriteMode` — `.replace` (previous behavior) and `.merge` (read-modify-write on existing PropertyMap).
- `TagLibMetadataManager.VerificationFailurePolicy` — `.warn` (log only) or `.throw` (throw `verificationFailed`).
- `TagLibMetadataManager.MetadataWriteResult` — returned by all write functions; carries `warnings: [String]`.
- `TagLibMetadataManager.MetadataWriteVerificationContext` — explicit expectations for post-write reads.
- `TagLibMetadataManager.ArtworkVerificationExpectation` — `.unchanged`, `.present`, `.absent`.
- `writeMetadataWithVerification(_:to:failurePolicy:) throws -> MetadataWriteResult`
- `writeTagMetadata(_:to:verification:failurePolicy:) throws -> MetadataWriteResult`
- `writeTrackNumberText(_:discNumberText:to:verifyAfterWrite:failurePolicy:) throws -> MetadataWriteResult`
- `writeRawMetadataPropertyMapWithVerification(_:to:mode:verifyAfterWrite:failurePolicy:) throws -> MetadataWriteResult`
- `eraseAllMetadataWithVerification(from:failurePolicy:) throws -> MetadataWriteResult`
- `rawMetadataResult(from:) throws -> RawMetadataDump`
- Normalized exact-match key aliasing in `rawContainsCustomKey` (replaces previous fuzzy `contains` match).

#### Extended `BasicMetadata` fields (`583e93ac`)
New fields added to `BasicMetadata` and `TagLibAudioMetadata`:
- `musicBrainzAlbumArtistID`, `musicBrainzReleaseTrackID`, `musicBrainzWorkID`
- `acoustIDFingerprint`, `musicIPPUID`
- `asin`, `releaseStatus`, `originalAlbum`, `originalArtist`
- `discSubtitle`, `work`, `movementNumber`, `movementCount`
- ID3v2 direct frame parsing extended: `MVIN`, `TSST`, `TOAL`, `TOPE`.

#### Metadata field schema (`9b19fe52`)
- `MetadataFieldKey` — exhaustive enum of all known field identifiers (80+ values).
- `MetadataFieldCategory` — categorises fields for UI grouping.
- `MetadataFieldFormat` / `MetadataFieldStorageKind` / `MetadataFormatMapping` — per-format storage descriptors.
- `MetadataFieldSchema` — per-field descriptor with display name, property map keys, format mappings, and flags (`isMultiValue`, `isPeopleField`, `isRoleQualified`, `isArtworkField`).
- `MetadataFieldRegistry` — static lookup tables (`allSchemas`, `schemasByKey`, `canonicalPropertyMapKeys`, `multiValuePropertyMapKeys`, `peoplePropertyMapKeys`).
- `MetadataFieldRegistry.schema(for:)` and `schema(forPropertyMapKey:)` lookups.
- `MetadataFieldRegistry.shouldDisplayRawPropertyAsMultiValue(_:)`.
- `RawPropertyEntry.schema` and `RawPropertyEntry.shouldDisplayAsMultiValue` — schema helpers on the raw dump model.
- Table-driven ID3v2 and MP4 write helpers in the ObjC++ bridge (`ApplyWritableTextMappingsToID3v2Tag`, `ApplyWritableTextMappingsToMP4Tag`).
- `KnownMetadataFieldKeys()` now derived from the mapping table.

#### Structured metadata APIs (`06f447be`)
- `readStructuredMetadataResult(from:) throws -> StructuredMetadata`
- `readStructuredMetadata(from:) -> StructuredMetadata?`
- `writeStructuredMetadataWithVerification(_:to:riffPolicy:includeProperties:verifyAfterWrite:failurePolicy:) throws -> MetadataWriteResult`
- `writeRawMetadataPropertyMapValuesWithVerification(_:to:verifyAfterWrite:failurePolicy:) throws -> MetadataWriteResult` — multi-value PropertyMap write; preserves Xiph/Vorbis multi-value fields instead of collapsing to a semicolon-joined string.
- New Swift model types: `StructuredMetadata`, `StructuredPropertyEntry`, `StructuredID3v2Frame`, `StructuredMP4Atom`, `StructuredASFAttribute`, `StructuredArtwork`, `StructuredLyrics`, `StructuredComment`.
- `RIFFMetadataWritePolicy` — `.id3v2Only`, `.preserveInfo` (default), `.syncBasicFieldsToInfo` (documented, not yet applied; emits a warning).
- `MetadataValueSource` and `MetadataFieldProvenance` — track where track number text, disc number text, explicit flag, and artwork were sourced from.
- ID3v2 structured read extended: `UFID`, `WXXX`/URL frames, `COMM`, `USLT`, `APIC`, `CHAP`, `CTOC`, `PCST`.
- ID3v2 structured write: text/`TXXX`, `UFID`, `WXXX`/URL, `COMM`, `USLT`, `APIC`.
- MP4 typed atom read/write for common iTunes atoms; unknown freeform atoms preserved by default.
- ASF typed attribute read/write including `WM/Picture` artwork.
- FLAC/Xiph structured artwork reading.
- WAV write updated to `ID3v2` with `StripNone` to preserve existing RIFF INFO chunks.
- ObjC++ bridge: `structuredMetadata(for:)` and `writeStructuredMetadata(_:to:)` added.
- ObjC++ bridge: `writeRawPropertyMapValues(_:to:)` added for multi-value PropertyMap writes.

### Changed

- Consolidated stale and overlapping documentation into `docs/SUPPORT.md`.
- `writeMetadata(_:to:) throws -> Bool` — now internally calls `writeMetadataWithVerification`; warnings are printed rather than thrown by default. Return type and signature unchanged.
- `writeRawMetadataPropertyMap(_:to:mode:) throws -> Bool` — now internally calls `writeRawMetadataPropertyMapWithVerification`; warnings printed only.
- `eraseAllMetadata(from:) throws -> Bool` — now internally calls `eraseAllMetadataWithVerification`; warnings printed only.
- `rawContainsCustomKey` — matching changed from fuzzy `contains` to normalized exact match with explicit MP4 freeform prefix aliasing. Custom field verification results may differ for keys previously matched by substring.

### Fixed

#### Metadata write reliability (`8272d9f7`)
- Fixed MP3 and MP4 clear semantics so nil or empty `BasicMetadata` fields clear existing values instead of preserving stale metadata.
- Fixed `writeMetadataWithVerification` so `BasicMetadata.artworkData` is written through the bridge and verified after save.
- Fixed structured writes so including `properties` no longer prevents ID3v2 frames, MP4 atoms, artwork, comments, or lyrics from being applied.
- Expanded post-write verification to compare text fields and artwork presence, making incomplete writes easier to detect.

#### Metadata wipe reliability (`d7dcbc47`, `87a897ef`)
- Fixed MP4/M4A erase behavior by adding a native container-level strip path that removes leftover MP4 ItemMap atoms such as `atID`, `geID`, and `©pub`.
- Exposed `TagLibMetadataExtractor.wipeMetadata(from:)` through the bridge header for Swift erase flows.
- Extended `eraseAllMetadataWithVerification` to run a native wipe for MP3 and MP4-family formats after the standard clear flow.
- Strengthened native wipe support for FLAC, APE, WavPack, Musepack, WAV, TrueAudio, and DSDIFF, where clearing only the `PropertyMap` can leave residual container metadata.
- Kept generic empty-`PropertyMap` erase behavior for formats where TagLib clears the underlying storage through that path.

### Removed

- Removed outdated duplicate documentation files: `docs/API_OVERVIEW.md`, `docs/INTEGRATION_GUIDE.md`, `docs/INTEGRATION_NOTES.md`, `docs/METADATA_FIELDS.md`, `docs/SUPPORTED_FORMATS.md`, and `docs/TROUBLESHOOTING.md`.

### Deprecated

- `TagLibManagerError.failedToRead` — use `failedToReadWithUnderlying(_:)` at new call sites.

## [0.1.0] — 2026-04-25

Initial extraction of the TagLib bridge from AudioMator into a standalone Swift Package (`5185e5d`).

- `CTagLibBridge` target: TagLib 2.1.1 vendored source + ObjC++ bridge (`TagLibMetadataExtractor`).
- `TagLibAudioMetadata` target: Swift facade (`TagLibMetadataManager`, `BasicMetadata`, `RawMetadataDump`, `RawPropertyEntry`, `RawID3v2FrameEntry`).
- Initial supported formats: `mp3`, `mp2`, `aac`, `m4a`, `m4b`, `m4p`, `mp4`, `ogg`, `oga`, `opus`, `spx`, `flac`, `ape`, `wv`, `mpc`, `wma`, `asf`, `tta`, `wav`, `aiff`, `aif`, `dsf`, `dff`.
