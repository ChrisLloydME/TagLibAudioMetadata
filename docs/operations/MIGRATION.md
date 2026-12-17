# Compatibility and migration

This guide describes source-compatibility expectations and the changes a consumer may need to make between tagged releases. Version `0.8.7` (2026-12-17) is the latest published release; `0.8.6` (tag `0.8.6`, 2026-12-16), `0.8.5` (tag `0.8.5`, 2026-12-11), `0.8.4` (tag `ff49c1f`, 2026-11-30), `0.8.3` (tag `ebd21c7`, 2026-11-25), `0.8.2` (tag `6b03cb9`, 2026-11-23), `0.8.1` (tag `b8ed547`, 2026-11-17) and `0.8.0` (tag `9e986eb`, 2026-11-15) are previous releases. Sections are newest first, and the `0.8.1` section supersedes earlier numbering guidance. Review the behavioral changes that apply to your starting version.

Version `0.8.7` is a behavior update over `0.8.6`. It keeps mapping contract 2.2, the TagLib 2.3.1-r3 binary and every public signature while recovering `BasicMetadata.duration` from validated complete frames and Ogg pages for native FLAC and Ogg FLAC streams whose `STREAMINFO` declares an unknown sample count. No separate acceptance campaign is recorded for the `0.8.7` release source `6ae1ff6`; the latest canonical-Debug-accepted source is `0.8.6` campaign source `91bf130` (tree `6d5dbf3`), and the latest complete package campaign accepted `a84e23d`. Use `0.8.7` for production and see [Status](STATUS.md) for the evidence limits.

## Migrating from 0.8.6 to 0.8.7

Version `0.8.7` keeps mapping contract 2.2, the TagLib 2.3.1-r3 binary, every registered native target and every public signature while replacing the zero technical duration reported in `0.8.6` for unknown-sample-count FLAC and Ogg FLAC with recovered frame duration and stricter stream-wide validation.

| Area | Consumer-visible change |
| --- | --- |
| FLAC unknown-count duration | Native FLAC and Ogg FLAC streams whose `STREAMINFO` declares `totalSamples == 0` now report recovered `BasicMetadata.duration` computed from validated audio frames rather than `0`. |
| FLAC and Ogg stream validation | Extraction validates every complete frame header, subframe coding, residual syntax, byte-alignment zero padding, block-size bounds, and frame CRC-16, and for Ogg FLAC requires a standalone BOS identification page, valid page CRC-32s, packet continuation, and consistent granule progression (accounting for nonzero initial granule origin). Invalid or truncated streams fail closed and reject snapshots and metadata writes that require a valid snapshot. |
| Extraction I/O cost | Unknown-sample-count FLAC and Ogg FLAC files scan the encoded audio once per extraction in bounded memory while leaving full PCM decoding and `STREAMINFO` MD5 checks to audio decoders. |

### Unknown-sample-count FLAC duration recovery

In `0.8.6`, native FLAC and Ogg FLAC files with a valid unknown (`0`) `STREAMINFO` sample count reported a technical duration of zero when basic framing checks passed. In `0.8.7`, extraction scans the encoded audio once per extraction, validates complete frame headers (CRC-8), subframe syntax and residuals, byte-alignment zero padding, block-size bounds across frames, and frame CRC-16, and sets `BasicMetadata.duration` from the verified sample count divided by sample rate. For Ogg FLAC, the identification packet must occupy the beginning-of-stream (`BOS`) page on its own, and validation streams one page at a time while checking page CRC-32, sequence numbers, serial consistency, packet continuation, and granule progression (subtracting any nonzero initial granule origin). Truncated frames, corrupt CRCs, short nonfinal blocks, shared Ogg BOS pages, or inconsistent Ogg granules now fail closed on read and reject snapshot-backed writes without modifying bytes. See [Reading metadata](../guide/READING.md) for the validation and I/O behavior.

#### Migration actions

1. Remove any `0.8.6` workaround that treated `BasicMetadata.duration == 0` as the signal for an unknown-sample-count FLAC or Ogg FLAC file; use the recovered duration as you would for a file with a declared sample count.
2. Expect corrupt, truncated, or non-conforming zero-sample-count streams that might have passed first-frame checks in `0.8.6` to reject fail-closed in `0.8.7`.
3. Account for one sequential stream scan per extraction on zero-sample-count FLAC and Ogg FLAC files when scheduling large library imports.

## Migrating from 0.8.5 to 0.8.6

Version `0.8.6` keeps mapping contract 2.2, the TagLib 2.3.1-r3 binary and every registered native target while adding `MetadataSnapshot.numberingInventory` and applying the corrections below. The table summarizes the consumer-visible changes; the sections after it own the detail and the migration actions.

| Area | Consumer-visible change |
| --- | --- |
| Public API | `MetadataSnapshot.numberingInventory` derives track/disc components and legacy provenance from existing raw and structured snapshot metadata without reopening the file; the inventory carries the snapshot's captured file version when available. `TagLibMetadataManager.numberingInventory(at:)` uses the same implementation. No signature is removed. |
| FLAC sample counts | Native FLAC and Ogg FLAC with a valid unknown STREAMINFO sample count now read and edit with a technical duration of zero when framing and Ogg ending/serial state validate. Missing or corrupt audio still rejects; edits preserve STREAMINFO and encoded frames. |
| MP4 removals and freeforms | Typed MP4 semantic removals verify the exact target and registered removal aliases; case-distinct freeform siblings retain their bytes and may still supply the Basic display fallback. When present and nonblank, the exact canonical freeform takes precedence over case-distinct siblings in Basic reads. |
| Transactions | Destinations are standardized before splitting parent and basename. The parent directory is pinned, destination and staged versions are revalidated with descriptor-relative checks immediately before `renameat`, and staging, commit and directory flush stay bound to the pinned directory. A moved parent path cannot redirect the commit to a replacement directory. |
| Audio-content identity | Opt-in identities now cover ID3v2-prefixed FLAC, MPEG audio, MP4 AAC/ALAC, and Ogg Vorbis/Opus in addition to single-data-chunk WAVE/AIFF/AIFF-C. Unsupported or ambiguous layouts still return nil; the streaming read descriptor is close-on-exec. |
| Calibration tooling | Isolated calibration package copies and compiled products are removed after each run while `calibration.json` and logs are retained at their evidence paths. |

### Snapshot numbering inventory

`MetadataSnapshot.numberingInventory` derives the same track/disc components, legacy candidates and private provenance as `TagLibMetadataManager.numberingInventory(at:)` from the snapshot's raw and structured metadata, without reopening or inspecting the file. The returned inventory carries the snapshot's captured file version when available and remains consistent after the source file is removed. `numberingInventory(at:)` now reads the snapshot and returns that same property. This is an additive public property; no existing signature changes.

#### Migration actions

1. Use `snapshot.numberingInventory` when a full snapshot is already in hand; no additional caller action is required for the URL-based API.

### FLAC unknown STREAMINFO sample counts

Native FLAC and Ogg FLAC files can declare an unknown sample count in STREAMINFO. When the parser, audio framing, and Ogg ending/serial state validate, these files now return a write-authoritative snapshot with a technical duration of zero instead of failing credibility checks; sample rate and channels remain reported. Missing audio, a corrupt first-frame header, a zero final Ogg granule, a missing end-of-stream flag, and other invalid framing still reject with `TagLibManagerError`. Version-guarded metadata edits preserve STREAMINFO (including the unknown sample count) and the encoded frames. Focused coverage is in `UnknownFLACSampleCountTests`.

#### Migration actions

1. Treat a zero `BasicMetadata.duration` on FLAC/Ogg FLAC as a technical unknown-duration value, not an empty or corrupt file, only after a successful snapshot.
2. Re-check caller code that rejected zero-duration FLAC files; missing or corrupt streaming layouts still fail with a read error.

### MP4 semantic removals and freeform precedence

Typed MP4 semantic atom removals now verify absence of the exact planned target and its registered removal aliases, so a failed removal cannot pass verification by displaying an unrelated case variant. Case-distinct freeform items retain their original bytes and may still supply the Basic display fallback after the exact canonical freeform is removed. When a present nonblank canonical freeform and a case-distinct sibling coexist, Basic reads prefer the exact canonical spelling; semantic text edits update that canonical item and leave case-distinct siblings intact. This applies to typed removals such as Grouping and to other MP4-only mappings covered by `MP4MetadataEditorTests`.

#### Migration actions

1. To remove case-distinct freeform siblings as well as the canonical item, address their exact raw freeform keys or `StructuredMetadata.mp4Atoms`; a typed removal targets only the registered semantic owner and its removal aliases.
2. Re-read Basic metadata after a typed MP4 removal when case variants exist, because the retained sibling may still be displayed.

### Pinned-directory commits and path standardization

Both transaction engines now standardize a file URL before splitting its parent and basename, pin the parent directory with `O_RDONLY | O_DIRECTORY | O_CLOEXEC`, and validate the destination with descriptor-relative `fstatat`. Staging copies from a validated source descriptor using `fclonefileat(CLONE_ACL)` or an exclusive `openat` plus `fcopyfile(COPYFILE_ALL)`; the staged file is opened relative to the pinned directory for `F_FULLFSYNC`/`fsync`. The final check confirms the parent path still resolves to the pinned directory, the staged entry matches the flushed file, and the destination version is unchanged via `fstatat` immediately before `renameat`; the directory flush uses that same descriptor. A parent path moved after final validation cannot redirect the commit into a replacement directory at the old path. The bridge reports error `9108` when the destination, staged file, or parent resolution changes before commit and `9109` when the parent directory cannot be opened for a reason other than a missing path.

#### Migration actions

1. Update bridge error handling that enumerates implementation codes to distinguish `9108` (destination or staged file changed before commit; reload and retry) and `9109` (parent directory open failure).
2. Do not rely on a replacement directory at the old path receiving a staged commit; the transaction remains bound to the directory it validated.

### Encoded audio-content identity coverage

`MetadataAudioContentIdentity` now supports verified layouts in FLAC (including ID3v2-prefixed files), MPEG Layer I/II/III audio, unfragmented single-track MP4 AAC/ALAC, and Ogg Vorbis/Opus, in addition to single-data-chunk WAVE/AIFF/AIFF-C. The readers hash encoded audio and decode parameters while excluding tags, comments, Ogg page boundaries/serials/CRCs, MP4 chunk offsets/unused media bytes/top-level box order, and FLAC metadata blocks including stored audio MD5. Layout validation requires credible FLAC frames, at least two consistent MPEG frames, valid MP4 sample tables and supported sample entries/grouping, or a complete single Ogg logical stream with valid page CRCs/sequence/continuation and supported codec headers. MPEG in-band seek headers (Info/Xing/LAME/VBRI) are part of the complete frames, so external tools that rewrite them can change the token. The streaming read descriptor is opened with `O_CLOEXEC`.

Unavailable layouts still return nil on read and throw `MetadataAudioContentError.unavailable` from a guarded write; raw AAC, Ogg FLAC/Speex, ASF, APE-family, WavPack, Musepack, TrueAudio, DSD, trackers, RF64, RIFX, chained or multiplexed Ogg, fragmented/multi-track MP4 and unsupported sample layouts remain unavailable. A nil identity never establishes continuity. Calls that previously observed an unavailable MP4, MPEG, Ogg, or non-native FLAC identity now receive a non-nil token for supported layouts, and the MP4 editor's audio guard can report `changed` for distinct identifiable streams instead of `unavailable`.

#### Migration actions

1. Re-check UI or state that treated audio identity as unavailable for MP3, MP4/M4A, Ogg Vorbis/Opus, or ID3v2-prefixed FLAC; supported layouts now return tokens.
2. Continue to require explicit reload when either identity is nil, and do not persist tokens as stable recording identifiers across package versions.
3. Expect in-band container rewrites outside the documented excluded regions, such as MPEG seek-header edits, to change the identity.

## Migrating from 0.8.4 to 0.8.5

Version `0.8.5` keeps mapping contract 2.2 and the same semantic field identities while moving the binary to r3 and applying the corrections below. The table summarizes the consumer-visible changes; the sections after it own the detail and the migration actions.

| Area | Consumer-visible change |
| --- | --- |
| Binary identity | Version `0.8.5` pins TagLib 2.3.1-r3; `0.8.4` and earlier releases use r2. The r3 iOS slices carry deployment and supported-platform metadata. |
| Read ownership | MPEG follows `ID3v2 > APEv2 > ID3v1`; TrueAudio follows `ID3v2 > ID3v1`; canonical ID3v2 frames outrank `TXXX`; MP4 native atoms outrank freeforms; WAV uses RIFF INFO `ICRD` only when ID3v2 has no year; AIFF/AIFF-C have no RIFF INFO surface. |
| Legacy promotion | First MPEG and FLAC edits promote legacy date owners without discarding the original secondary tag bytes. FLAC erase does not promote legacy dates. |
| Tag boundaries | Ordinary writes reject a primary ID3v2.2 tag, an existing ID3v2.3 TrueAudio tag, and a clear that would leave a primary ID3, Xiph or APEv2 tag empty while a secondary tag remains. WAV clears that would expose retained RIFF INFO values reject before staging. |
| Number intent | Typed track/disc `.integer(0)` removes the selected component; it is not a stored zero. A zero number with a positive total keeps the total-only pair where supported, and both zero clear the pair. Low-level `writeTrackNumberText` uses `nil` for unchanged and an empty string for removal. |
| Native widths | MP4 `atID`/`geID`/`cmID`/`sfID`/`tves`/`tvsn` are limited to `0...Int32.max`; MP4 BPM and movement to `0...32767`. `plID`/`cnID` remain eight-byte signed atoms through `Int.max`. |
| Structured and container writes | Duplicate normalized structured property keys reject; ID3 frame grammar is enforced; empty text means removal; typed fields beat auxiliary `fields`; structured Xiph/APE `YEAR`/`DATE` is a delta over the named owner; ASF structured `YEAR`/`DATE` rejects; multi-value WAV INFO raw writes reject; repeated ASF attributes preserve order where representable; S3M/IT comments use fixed slots and the IT song message. |
| Erase and hardening | Native ID3 frames and artwork, FLAC `PICTURE` blocks and XM fields are removed by verified erase. Nonregular reads reject before the TagLib lock, symlink probes do not follow the link, pathless file URLs reject, and staging names no longer embed the source basename. |
| Errors | `MetadataValidationError` gains `unsupportedVerificationTextField` for low-level verification contexts, and structured reads report `TagLibManagerError.fileChanged` for a mid-extraction change. Exhaustive switches need a new case or a wildcard. |

### MP4 integer repair

The F-10 repair narrows MP4 `atID`, `geID`, `cmID`, `sfID`, `tves` and `tvsn` to `0...Int32.max`. These six owners use four-byte QuickTime signed type-21 atoms; the former `UInt32.max` allowance produced negative signed values for external readers even though the package's TagLib-based readback returned the original positive number. Typed `MetadataPatch`, Basic through the typed planner, `applyMP4MetadataEditorPatch` for its exposed IDs, low-level full-model `writeMetadata` for `atID`/`geID`, and structured `mp4Atoms` writes now enforce the same limit. Values above `Int32.max` reject before staging and leave the original file unchanged.

`plID` and `cnID` retain their eight-byte signed type-21 representation and nonnegative input range through `Int.max`. Non-MP4 text-backed destinations keep their existing wider schema ranges. The one-byte `stik` media-kind value remains `0...255` for API compatibility and is explicitly deferred: external readers may interpret `128...255` as negative. MP4 BPM (`tmpo`) and movement (`©mvi`/`©mvc`) reject above `32767` before staging. See [the evidence record](../records/verification/VER-2026-12-08-mp4-integer-evidence.md) and [the repair record](../records/remediation/REM-2026-12-08-mp4-integer-repair.md).

#### Migration actions

1. Reject or clamp UI input for MP4 `atID`, `geID`, `cmID`, `sfID`, `tves` and `tvsn` at `Int32.max` instead of `UInt32.max`.
2. Keep MP4 Album and Catalog IDs (`plID`/`cnID`) on their existing nonnegative `Int` range.
3. Expect `MetadataPatchValidationError.integerOutOfRange` for typed/Basic/editor overflows and an explicit low-level or structured rejection for the corresponding bridge surfaces.
4. If you use `stik` values above `127`, revalidate them with the external reader you depend on; the package has not changed that adjacent representation.

### ID3v2.3 flag and UTF-8 policy

Date frames carrying ID3v2.3 status, format, or grouping flags remain readable, but facade writes reject before staging and leave the original bytes unchanged. Unrelated writes report `unsupportedWritePolicy`; typed date edits still report the earlier date-field rejection. The pinned TagLib save path cannot retain those frame headers. The contract entry `C-ID3-V23-FLAGS` now advertises this as a `read_only_reject` outcome instead of `supported`.

Nonstandard ID3v2.3 date text using encoding byte `3` (UTF-8) is accepted on read. Unrelated writes preserve the date values when TagLib can retain them, while independent date edits remain read-only. This is a compatibility decision for non-strict taggers, not a claim that UTF-8 is the standard v2.3 date encoding.

#### Migration actions

1. Treat flagged ID3v2.3 date frames as read-only and surface the rejection instead of retrying with a different encoding.
2. Do not use nonstandard UTF-8 v2.3 date text as evidence that an independent date edit is supported.

### Tag ownership and read precedence

MPEG containers (MP3, MP2 and raw AAC) now select one highest-priority non-empty tag: ID3v2, then APEv2, then ID3v1. A non-empty ID3v2 tag does not leak absent fields or years from a secondary APEv2 or ID3v1 tag. ID3v1-only MPEG and TrueAudio read Basic YEAR from ID3v1, and an APEv2-only MPEG reads its literal YEAR and DATE independently. TrueAudio uses `ID3v2 > ID3v1`. Canonical ID3v2 frames (`TPUB`, `TPE3`, `TSRC`, `UFID`, and `TRCK`/`TPOS`/`MVIN` slash totals) outrank synonymous `TXXX` aliases regardless of physical frame order. On MP4, native atoms outrank registered freeform aliases; exact spelling and registered order break ties. A present native `rtng` code remains authoritative even when unknown.

FLAC, APE-family files and raw AAC keep one authoritative tag while preserving secondary tags during ordinary edits. WAV reads Basic YEAR from RIFF INFO `ICRD` only when ID3v2 supplies no year. AIFF/AIFF-C no longer advertise a RIFF INFO surface. FLAC reports `id3v2MajorVersion == nil` when its primary surface is Xiph and a legacy ID3 tag is present.

#### Migration actions

1. Stop reconstructing a complete model from a secondary tag; absent ID3v2 fields now stay absent.
2. Query the concrete `StructuredMetadata.id3v2MajorVersion` and raw key owners instead of inferring ownership from an extension-level capability.
3. If you edit raw MP4 keys, address the exact visible freeform or native atom; alias precedence is read-side, not permission to synthesize a duplicate.

### Legacy promotion and date preservation

The first MPEG edit promotes the authoritative ID3v1 year and the independent APEv2 YEAR/DATE, WORK and CONTENTGROUP values into ID3v2 frames. Explicit YEAR and DATE values are written independently, and the original ID3v1/APEv2 bytes are retained. Removing the visible raw `DATE` key from an ID3v1-only file clears the inherited year in the new ID3v2 tag. On FLAC, a first text edit promotes dates from the authoritative legacy tag into Xiph while retaining the original ID3 bytes; ambiguous ownership such as concurrent `TDAT` and `TXXX(DATE)` sources rejects before staging. FLAC verified erase does not promote legacy dates.

#### Migration actions

1. Re-read the file after the first promotion instead of assuming the original secondary tag disappeared.
2. Resolve ambiguous FLAC legacy dates explicitly; do not retry around the rejection.
3. Use explicit year/date fields when the desired owner differs from the legacy value.

### Write boundaries, structured payloads and tracker slots

Ordinary writes reject a primary ID3v2.2 tag on the ID3 containers and an existing ID3v2.3 TrueAudio tag; verified erase remains the supported removal path. A write that would leave a primary ID3, Xiph or APEv2 tag empty while a non-empty secondary tag remains rejects before staging. WAV typed/Basic clears that would expose a retained RIFF INFO value reject; raw multi-value requests for a single-valued INFO key reject before mutation. FLAC legacy-date promotion that cannot preserve the existing owners rejects.

Typed track/disc `.integer(0)` is explicit removal of that component, not a stored zero. A zero number with a positive total keeps a total-only pair where the container supports it; a zero total keeps a positive number; both zero clear the pair. Basic and low-level components follow the same intent, but an unchanged zero in a Basic snapshot is not a new removal request. Low-level `writeTrackNumberText` uses `nil` for unchanged and an empty string for removal.

Structured `properties` keys are trimmed and duplicate normalized keys reject. ID3 frame IDs must be four uppercase ASCII letters or digits, and frame payloads must match their type. Empty text removes the frame identity; it is not an empty-valued write. `StructuredID3v2Frame.fields` carries only auxiliary keys: reads exclude reserved/typed keys, writes merge non-reserved keys first, and typed properties always win. Structured Xiph/APE `YEAR`/`DATE` set/removal is a delta over the named owner; an omitted date retains its native values. ASF structured `YEAR`/`DATE` properties reject; use typed dates or exact `asfAttributes`. Repeated ASF attributes and artwork preserve request order where the object layout can represent it, and unrepresentable order/cardinality rejects before staging.

The low-level full-model writer uses canonical `TIT1`/`GRP1` Content Group and Grouping owners on ID3-backed formats and retires the old `TXXX` fallbacks. APE front-cover descriptions persist, and MP4 freeform names containing `:` parse as ordinary freeform keys.

S3M and IT comments address fixed instrument/sample name slots; IT uses the remaining lines as the song message. XM uses the same slot rules for Raw and Structured `COMMENT` edits. Names cannot round-trip NUL or byte `FF`. Text beyond the available slots or message space rejects before staging, including with verification disabled.

#### Migration actions

1. Handle `unsupportedWritePolicy` for primary-tag and WAV/FLAC boundary cases; do not silently fall back to `eraseAllMetadataWithVerification` unless full removal is intended.
2. Deduplicate structured property keys after normalization and send reserved/typed values through their typed properties.
3. Validate tracker comment slot widths and line counts in the UI before writing.
4. Treat ASF order/cardinality rejection as a safe failure, not a retryable transient error.
5. Treat typed track/disc zero as removal; use `nil`, not an empty string, when a low-level track text call should leave the pair unchanged.
6. Expect `TIT1`/`GRP1` from the low-level Content Group/Grouping writer; do not rely on the retired `TXXX` fallbacks.
7. Handle `TagLibManagerError.fileChanged` from a structured read that observed a concurrent change.

### Binary r3 and reader hardening

Version `0.8.5` pins `taglib-binary-2.3.1-r3` with checksum `91412f2b444baee4069a37eb38250d195e45e8a0ee629b50d437aa9fc2864aa5`. The r3 iOS framework slices add `MinimumOSVersion` and `CFBundleSupportedPlatforms`; the macOS slice adds `LSMinimumSystemVersion` and its platform key. The public API and mapping contract are unchanged, but the resolved binary differs from the `0.8.4` release.

Nonregular paths (FIFOs, sockets, devices) are rejected before parser selection and before the process-wide TagLib lock. Format probes do not follow a final symlink. File URLs without a filesystem path reject, and staging filenames no longer embed the source basename, so a long valid filename cannot overflow the sibling name. The low-level `expectedTextFields` verifier rejects unknown, raw or Basic-only MP4 keys with `MetadataValidationError.unsupportedVerificationTextField` before staging.

#### Migration actions

1. Update binary-identity checks and caches to r3; do not substitute an r2 artifact.
2. Expect `invalidFile`/`unsupportedFormat` for nonregular or symlinked read inputs rather than a parser error or a hang.
3. Update exhaustive switches for the new validation error case.
4. Keep the low-level verification field list to supported camel-case Basic projections.

## Migrating from 0.8.3 to 0.8.4

Version `0.8.4` (2026-11-30) is a feature update over `0.8.3`. It adds public API without removing any, and changes no dependency, mapping-contract identity or TagLib binary. It adds the native MP4 editor and changes MP4 write preservation so untouched `ilst` atoms are replayed byte-for-byte or the save rejects. No full acceptance campaign is recorded for this source; see [Status](STATUS.md), [Writing](../guide/WRITING.md#edit-native-mp4-fields-and-raw-properties-together) and [Preservation](../explanation/PRESERVATION.md#mp4-ilst-byte-preservation).

### MP4 editor and preservation

`MetadataSnapshot.editableMP4Fields` exposes the 15 writable non-PropertyMap native atoms, and `applyMP4MetadataEditorPatch` applies native atom edits and an exact raw delta in one version-guarded transaction. An empty editor patch still checks `expectedVersion`, optional audio identity and file readability. Untouched MP4 `ilst` atoms are replayed byte-for-byte in original relative order or the save rejects. Explicit writes or deletions of unparsed atoms, ambiguous PropertyMap edits over multiple physical freeforms, empty `stringList` shells, and non-canonical native-atom aliases on raw or structured MP4 writes also reject before mutation. See [Writing](../guide/WRITING.md#edit-native-mp4-fields-and-raw-properties-together), [Preservation](../explanation/PRESERVATION.md#mp4-ilst-byte-preservation), and the [remediation record](../records/remediation/REM-2026-11-29-mp4-editor-preservation.md).

### Migration actions

1. Use `snapshot.editableMP4Fields` and `applyMP4MetadataEditorPatch` for the 15 native MP4 atoms instead of constructing native atom rows or routing them through raw `----:` keys.
2. Address freeform text by its exact raw key; expect an atomic rejection when a key projects ambiguously across multiple physical freeforms.
3. Handle validation or unsupported-write errors on MP4 saves that cannot preserve an atom. The original file is unchanged.
4. Pin production dependencies to a tagged release; use `0.8.4` or later rather than an untagged branch state.

## Migrating from 0.8.2 to 0.8.3

Version `0.8.3` (2026-11-25) is a patch release over `0.8.2`. It removes no public API and changes no dependency, mapping-contract identity or TagLib binary. It corrects Store ID validation and preservation: Album, Artist, Catalog and Genre Store IDs remain nonnegative Swift `Int` values in typed patches, text-backed tags preserve the full decimal value, and MP4 uses its native atom widths. See [native Store ID ranges](../reference/MAPPING_SPEC.md#6-mp4-exclusive-and-gated-matroska-identities).

### Store ID ranges

This section describes the `0.8.3` release. The `0.8.5` repair supersedes the MP4 `atID`/`geID` limit and adds the composer, country and TV limits.

`MetadataFieldSchema.integerConstraint` reports `0...Int.max` for `.itunesAlbumID`, `.itunesArtistID`, `.itunesCatalogID` and `.itunesGenreID`. That is a format-independent schema bound; a concrete destination can be narrower. On MP4, `plID` and `cnID` use 64-bit signed integer atoms with nonnegative inputs, so Album and Catalog IDs through `Int.max` round-trip. `atID` and `geID` use unsigned 32-bit atoms and reject above `UInt32.max` before staging. ID3, Xiph and APE destinations store the IDs as decimal text and accept the full nonnegative `Int` range. The direct bridge full-model writer applies the same MP4 atom widths.

### Migration actions

1. Remove any shared `UInt32` cap on Album, Artist, Catalog or Genre Store ID inputs. Accept nonnegative `Int` at the shared schema or UI layer and surface `MetadataPatchValidationError.integerOutOfRange` for a concrete destination that is narrower.
2. Expect MP4 Album and Catalog IDs above `UInt32.max` to round-trip through 64-bit atoms. This historical `0.8.3` statement left MP4 Artist and Genre at `0...UInt32.max`; the `0.8.5` repair narrows them to `0...Int32.max`.
3. Continue to use `MetadataPatch` with `.integer(Int)`; the direct bridge uses decimal strings and the same native widths.
4. Pin production dependencies to a tagged release; use `0.8.3` or later rather than an untagged branch state.

## Migrating from 0.8.1 to 0.8.2

Version `0.8.2` (2026-11-23) is a patch release over `0.8.1`. It removes no public API and changes no dependency, mapping-contract identity or TagLib binary. It changes only diagnostic text: `bestEffortRawMetadataText(from:)` and the bridge's `dumpMetadataText(from:)` now format MP4 ItemMap values by native type, including cover artwork summaries. See [Reading raw metadata](../guide/READING.md#read-raw-metadata) for the display format.

### Diagnostic formatting

MP4 ItemMap values are dispatched by their native item type instead of being probed through scalar accessors. String lists, integers, bytes, unsigned integers, 64-bit integers, integer pairs, Booleans and cover-art lists each use their own representation. In particular, `covr` now reports the number of embedded images and each image's byte size in item order, for example `<CoverArt: 2 images, 1200 bytes, 840 bytes>`, rather than a type-specific placeholder. Other MP4 value types that the bridge does not format are reported as `<unavailable>`.

This is display-only behavior. The public read models, artwork bytes, native ownership, write contracts and verification are unchanged.

### Migration actions

1. Refresh any test, fixture, log or UI snapshot that compares `bestEffortRawMetadataText(from:)` or `dumpMetadataText(from:)` output; MP4 values now use their native item type and `covr` reports cover count and sizes.
2. Read artwork and other values through `readStructuredMetadataResult(from:)` when the data drives behavior rather than display.
3. Pin production dependencies to a tagged release; use `0.8.2` or later rather than an untagged branch state.

## Migrating from 0.8.0 to 0.8.1

Version `0.8.1` (2026-11-17) is a patch release over `0.8.0`. It removes no public API and changes no dependency, mapping-contract identity or TagLib binary. It does change numbering behavior, and some previously accepted ambiguous recovery now rejects. Release source `558df00` has package-only Debug acceptance. See [Status](STATUS.md) and [REM-2026-11-17-numbering-contract-repairs](../records/remediation/REM-2026-11-17-numbering-contract-repairs.md).

### Automatic numbering and provenance retirement

Ordinary track/disc edits no longer require a normalization preview. Typed, Basic and `MetadataPatch.numberText` edits, plus the direct `writeTrackNumberText` API, resolve each component in this order: an explicit value or removal, then a valid canonical native sibling, then unambiguous legacy evidence. A component whose untouched evidence is opaque or conflicting is rejected rather than guessed; a genuinely absent component resolves to zero.

Recognized private MP4 formatting atoms (`AUDIOMATOR_*_TEXT` and `TAGLIBAUDIOMETADATA_*_TEXT`) belonging to an edited group are retired in the same staged transaction as the requested fields. Untouched groups, foreign namespaces and unrelated fields preserve their provenance. Reads do not migrate a file, and no default surface creates or renames these atoms.

The explicit `planNumberNormalization`/`applyNumberNormalization` APIs remain available for headless maintenance and preview workflows. They are no longer a required UI step for ordinary edits.

### Explicit zero is authoritative

Presence is intent. `5/0`, and a slash followed by an empty total, store an explicit zero and never recover the previous total. Only an omitted total resolves from the canonical sibling or unambiguous legacy evidence. The same rule applies through the Swift facade, direct bridge, MP4 native and PropertyMap paths; package-written ID3 `5/0` text reopens as number `5` with the total absent and supports a later total-only edit.

### Opaque partial evidence fails closed

Malformed or multi-value private evidence is group-level opaque. It cannot supply a missing canonical component. A typed or number-text edit that needs that component rejects with `MetadataPatchValidationError.ambiguousNumberRecovery` before staging. Valid native components remain authoritative, and an explicit full replacement still succeeds.

### Retained boundaries

A Basic full-model edit that leaves an already-zero total unchanged is not clear intent and can still recover eligible private evidence. Low-level bridge/raw writes preserve unmodeled private owners; only the facade convenience/edit surfaces retire selected exact provenance. These are deliberate boundaries, not regressions.

### Migration actions

1. Remove any mandatory normalization-preview step from ordinary track/disc editing. Present the edited pair directly; keep normalization for headless cleanup.
2. Express a cleared total as an explicit zero (`5/0` or `5/`) where the container supports it. Do not rely on an omitted total to clear it.
3. If a component is missing and private evidence is ambiguous, supply both components explicitly or surface the `ambiguousNumberRecovery` error for user resolution.
4. Pin production dependencies to a tagged release; use `0.8.1` or later rather than an untagged branch state.

## Migrating from 0.7.3 to 0.8.0

Version `0.8.0` intentionally removes compatibility-only API. It is not a patch-compatible replacement for `0.7.3`; review the removals and the migration actions below before upgrading. Native target layouts and canonical mapping contract 2.2 are unchanged, and no user-file migration is automatic.

| Removed surface | Current API |
| --- | --- |
| `MetadataFieldKey.date` (meaning YEAR), `isLegacyYearAlias`, and its obsolete `conflictingYearRepresentations` error | `.year` for YEAR; `.standaloneDate` for independent DATE. Persisted field-key token `date` is rejected, never silently reinterpreted. `BasicMetadata.date` still means independent DATE. |
| `writeMetadata`, `writeMetadataWithVerification` facade aliases | `replaceBasicMetadata` for full replacement or `updateBasicMetadata` for a captured-version update |
| Optional `readMetadata`, `rawMetadata`, `readStructuredMetadata`, `rawMetadataText` aliases | Throwing `*Result` APIs or explicitly named `bestEffort*` functions |
| `failurePolicy` overloads and `VerificationFailurePolicy` | Verified mismatches always abort; handle typed errors and commit status |
| Old function-reference arities without `expectedVersion` | Bind the current version-aware function signature; ordinary calls may still use documented defaults |
| Writable Boolean `isExplicit` / bridge `explicitContent` and Boolean verification expectations | Set and verify the exact four-state `explicitAdvisory`; Boolean properties are read-only projections |
| `ArtworkVerificationExpectation.unchanged` | `.skip` (this concerns verification, not the separate artwork mutation `.unchanged`) |
| `isReadableFormat`, `isWritableFormat`, `formatCapability(for:)`, `FormatSupportLevel.verified`, `failedToRead` | Explicit extension lookup, `fixtureCovered`, and throwing error with underlying detail |

Existing native-file aliases and the legacy numbering inventory/explicit recovery plan remain supported. They preserve user data and do not reintroduce removed API meanings. Raw engine `DATE` can still denote YEAR on MP4/ID3; typed native ownership must be obtained from the catalog, not inferred from that engine key. Bridge `metadataFieldMappings()` now lists YEAR as the canonical PropertyMap spelling and DATE as its engine alias; consumers inspecting ordered descriptors must use that order. This is not a native-file rewrite. Old runtime bridge-selector probing and contradictory ignored native-target hints have been removed.

### Diagnostic repair follow-up

Basic replacement now diffs a versioned snapshot and uses the typed native planner. Nil artwork removes the collection; MP4-exclusive changes use typed targets or reject when unsupported. Existing v2.3 dates are literal owners, not synthesized timestamps. Full low-level Basic replacements of v2.3 files reject safely; use Basic updates/typed deltas or non-date structured edits on preservable layouts. All facade mutation paths now guard the staged v2.3 date owners, even when optional readback verification is disabled. Structured date edits reject before staging; `versionedText` does not override this policy. Public direct raw, structured and number bridge writes to concrete v2.3 tags reject with code `9290`; full-model replacement rejects with `9261`. Explicit wipe remains intentional removal. Versioned text verification resolves the selected native identity for supported versions. Unsupported MP4/ASF structured Comment/Lyrics collections reject before staging. Empty structured writes validate the file/version without rewriting it. All Swift transactions validate staged readability even when semantic verification is disabled.

### Further architecture cleanup (same 0.8.0 release)

The unused facade `MetadataExtractionOptions` type is removed. No public facade operation accepted it; direct bridge clients retain `TagLibMetadataExtractionOptions` through the low-level product.

- Use `allSchemas`; `canonicalSchemas`, `isCanonicalSemanticOwner` and the public shared/preferred/property-owner tables are removed. Every field schema now represents one canonical identity. `schema(forPropertyMapKey:)` keeps explicit engine/qualified aliases in a private single-owner index, and `canonicalSchema(forSemanticKey:)` remains the semantic lookup.
- `readSnapshot(from:includingAudioContent:)` and `readBasicSnapshot(from:includingAudioContent:)` are single functions with a default false flag. Full current function references include the Bool argument. Ordinary one-argument calls still compile through the default.
- Snapshot and Structured constructors have one current signature with default optional provenance/version values; old arity-only forwarding initializers are removed.
- Bool-only `eraseAllMetadata` and `writeRawMetadataPropertyMap` wrappers are removed. Use the verified result-bearing functions and inspect commit status, including committed-but-durability-uncertain outcomes.
- Uncalled retention/verification functions and the unused synchronized-number helper are removed. Native-file read aliases and explicit number recovery remain active.

### Public write-contract repairs (2026-11-15)

These behavior changes are part of the same release. They do not change public signatures, the binary pin, the mapping-contract ID, or the independent date model.

- **All public writers share native validation.** Scalar, whole-model, structured, and raw writes reject numeric input outside the destination's native representation, including MP4 pair, BPM, byte/media-kind, and store-ID limits. Structured atom validation uses the pinned engine's encoder class; a supplied type cannot override it, and missing scalar values are not implicit zero or empty writes. Explicit structured removals remain distinct.
- **Whole-model writes preserve unmodeled owners.** Schema-known but unmodeled native owners, unknown owners, and private numbering provenance survive a whole-model write; modeled `nil` still removes the modeled value. At `0.8.0`, private `AUDIOMATOR_*_TEXT` and `TAGLIBAUDIOMETADATA_*_TEXT` atoms were retired only by the explicit normalization plan; `0.8.1` adds retirement of the edited group's recognized provenance during ordinary edits.
- **Legacy readings are literal and protected.** Legal ID3v2.3 status/format/group flags are read literally, DSDIFF `ID3` is located only through declared `PROP` children, and WAV/AIFF saves retain the observed ID3 version. Reading legal protected dates remains supported; a write that cannot preserve them fails before commit. Independent date edits on a concrete v2.3 tag remain rejected.
- **Number formatting is bounded and preflighted.** Unsupported generated padding, including inherited width above 64, rejects instead of removing the number owner. `numberText` rejects malformed components before staging, and an explicit zero total is retained as that intent; only number-only input recovers an existing total.
- **Container-specific routes are explicit.** XM tracker names now use a narrowly allowlisted typed route, case-insensitive MusicBrainz TXXX alias cleanup writes the canonical UFID, and canonical-key MP4 freeform raw edits address the exact native item while native `----:` keys remain rejected at raw boundaries. Collections the destination does not consume reject before staging.

API signatures, dependency identity, date independence, and the breaking-release boundary are unchanged. See [package acceptance](../records/verification/VER-2026-11-15-public-write-release-acceptance.md) and [remediation](../records/remediation/REM-2026-11-15-public-write-contract.md).

### Registry introspection and exact advisory verification

At the earlier alias-removal stage, removing `.date` changed registry introspection: `propertyMapKeyOwners["DATE"]` and `["YEAR"]` each contain only `.year`; `sharedPropertyMapKeyOwners` and `preferredSharedPropertyMapKeyOwner` are empty. `canonicalSchemas` equals `allSchemas` for built-in entries. Engine lookup still resolves DATE/YEAR to YEAR; standalone DATE remains its own semantic field. Do not infer native storage from these formatless engine spellings. The subsequent strict-registry cleanup above removes these legacy alias/collision shapes; caller-created schemas now use the same canonical model.

`expectedExplicitAdvisory = .unspecified` now verifies absence of both the known state and unknown raw-code provenance. To verify preservation of an unknown existing code, also set `expectedExplicitAdvisoryRawValue` to that exact code. A non-nil raw expectation can be used on its own. Basic replacement supplies this expectation automatically for an unchanged unknown state and restores its native owners. An unrelated save must not turn an unknown code into absence. Erase verifies the final staged file after all clearing/wiping steps.

## Compatibility promises

- **Source compatibility:** breaking API removals require an explicitly breaking release and migration instructions. Compatibility-only aliases that contradict current field meanings were removed in `0.8.0`.
- **Behavioral compatibility:** native-file read aliases and explicit legacy recovery preserve data; they do not authorize ambiguous source-level aliases or verification bypasses.
- **Binary compatibility:** the package does not promise a stable Swift ABI or a stable C++ ABI. Rebuild consumers against the package version they use.
- **Dependency compatibility:** the TagLib binary is pinned by version, URL, and checksum. Substituting an arbitrary TagLib build at link time is unsupported.
- **Error compatibility:** error enums gained cases. Exhaustive switches must handle new cases or use an appropriate wildcard/default pattern.

## Migrating from 0.7.2 to 0.7.3

Version `0.7.3` contains native-owner state-preservation repairs. There is no version bump to the TagLib binary, no new mapping contract, and no automatic user-file migration. Public signatures are unchanged. The behavior changes below matter when an application depends on engine projections or scalar round trips rather than native-owner behavior.

### Behavior changes

- **Native date owners survive PropertyMap replay.** Unedited MP4 items and ID3 frames for YEAR, DATE, RELEASEDATE, and ORIGINALDATE are restored on raw, semantic-custom and structured writes, including native absence. The engine's `DATE` projection no longer authorizes creating, changing, or removing another native date owner.
- **Low-level date reads use native owners.** The bridge model resolves YEAR and standalone DATE from MP4/ID3/Xiph/APE-native storage rather than filling one from another engine projection. A file with DATE but no YEAR now returns an absent YEAR. That absence is intentional evidence, not a regression in the model.
- **MP4 typed comments and lyrics use native atoms.** `.comment` and `.lyrics` patches address `©cmt` and `©lyr`; they no longer enter the generic PropertyMap path that was appropriate for ID3's qualified collections. Structured `comments`/`lyrics` collections remain unsupported on MP4.
- **ASF semantic custom fields use native attributes.** A set, replace, or remove addresses the native Unicode attribute and reconciles only that field's case aliases. Verification uses the native attribute collection, so a same-named engine projection cannot hide a failed removal.
- **Untouched MP4 custom fields retain native state.** A changed custom field keeps the existing freeform name spelling and reconciles case aliases; an unchanged scalar projection does not collapse the native value array. A whole-map raw replacement retains arrays whose submitted values exactly equal the current visible array rather than normalizing them.
- **ARTIST and ARTISTS remain independent.** Generic PropertyMap replay no longer lets ARTISTS satisfy an ARTIST read. An application that relied on that fallback must read or write the field it actually means.

### Migration actions

1. If you compare low-level date values, expect native-owner absence rather than an inferred YEAR from DATE. Read the field whose owner you need.
2. If you inspect MP4 comments or lyrics outside the package, expect `©cmt`/`©lyr`; do not infer support for structured comment/lyric collections.
3. On ASF, do not assume a raw PropertyMap operation clears the native custom attribute. Patch the exact custom field and verify its native attribute if the distinction matters.
4. Do not assume a whole-map `.replace` normalizes an array that is already equal to the current visible value. Edit the array explicitly when normalization is intended.
5. Keep production dependencies on a tagged release. The `0.7.3` gate evidence does not make an untagged `main` state a release.

## Migrating from 0.7.1 to 0.7.2

Version `0.7.2` contains audit-integrity, native-mapping follow-up, package test-system and MP4 Content Group repairs. There is no automatic user-file migration. These changes are source-compatible unless an application depended on the old ownership or range behavior described below.

### Ownership and preservation corrections

- **Encoder fields are independent.** `encodedBy` owns ID3 `TENC`, MP4 `©enc` and ASF `WM/EncodedBy`; `encoderSettings` owns ID3 `TSSE`, MP4 `©too` and ASF `WM/EncodingSettings`. `ENCODEDBY`, `ENCODING` and `ENCODERSETTINGS` are read through their respective owners, not as fallbacks for one another. An application that previously relied on `ENCODING` to populate Encoded By must use `.encodedBy`.
- **MP4 movement is atomic.** Movement Number and Count use independent integer atoms `©mvi` and `©mvc`. A semantic edit changes only the requested component, including in a patch that also edits Track/Disc. Basic and low-level pair writes intentionally own both movement components. MP4 movement accepts `0...32767`; semantic, Basic and structured facade preflight reject larger values before staging.
- **MP4 track/disc pairs are unsigned.** Native `trkn`/`disk` components round-trip through `32768...65535`. The bridge normalizes the pinned engine's signed `IntPair` projection for Basic, number-text, structured and retention reads; external tools that decode the high half as signed may still display a different number.
- **Content Group, Grouping and Work are independent.** MP4 uses `©grp`, `----:com.apple.iTunes:GROUPING` and `©wrk`; ID3 uses `TIT1`, `GRP1` and `TXXX:WORK`; Xiph/APE use `CONTENTGROUP`, `GROUPING` and `WORK`. A missing MP4 Content Group no longer falls back to independent Grouping. Semantic verification permits the engine's overlapping PropertyMap projection for the edited owner while checking untouched native siblings.
- **Untouched Basic dates are preserved natively.** An unrelated Basic edit keeps existing date arrays, malformed text, duplicate values, whitespace and absence across MP4, ID3, Xiph and APE-backed formats. The preservation read is bound to the transaction version. Changing a date on an existing ID3v2.3 tag rejects before mutation; unchanged ID3v2.3 dates are preserved.
- **DSD structured writes accept ID3 frame upserts.** DSF and DSDIFF structured writes now support native ID3 text/user-text/URL/UFID/chapter frame upserts, PropertyMap deltas and artwork. Comment/lyric collection replacement remains unsupported and rejects without committing.
- **Structured ID3 text removal is verified as absence.** An ID3 `text` or `userText` entry with empty `values` and empty `value` removes that frame identity. Verification checks absence and preserves unrelated frames. URL/UFID removal has no empty-payload equivalent.

### Capability and test-operation changes

- `writeSupport(for:)` now requires a writable target in the primary write family. Secondary readable tags such as ID3 on FLAC or APE on MPEG do not authorize a semantic write. Formats with only a PropertyMap surface retain mapping and allowlist checks.
- `StructuredMetadata.id3v2MajorVersion` is optional read evidence. It does not convert a tag or make ID3v2.3 dates writable.
- That release line used `bash scripts/validate-tests.sh debug|release` and the gate-policy tests, not a bare aggregate `swift test` count. Its test target demoted only `DeprecatedDeclaration` under strict compilation because compatibility tests deliberately referenced obsolete API; production had no exception. The current source instead uses `bash scripts/validate-contracts.sh debug|release` and has removed those compatibility APIs.

### Migration actions

1. Stop using Encoded By and Encoder Settings as interchangeable keys; patch the semantic field you intend to edit.
2. If you inspect movement fields on MP4, expect `©mvi`/`©mvc` and validate the `0...32767` bound before offering an edit.
3. If you decode MP4 track/disc pairs outside the package, handle the stored unsigned 16-bit value rather than assuming a signed high half.
4. Read `StructuredMetadata.id3v2MajorVersion` before offering date edits on a concrete ID3 file. Do not convert ID3v2.3 tags automatically to make dates writable.
5. Do not rely on Basic replacement to normalize or collapse untouched native date arrays. Use a patch and verify the fields you intentionally change.

## Migrating from 0.7.0 to 0.7.1

The `0.7.1` release corrects Xiph/APE YEAR/DATE ownership in both native and visible-map paths, verifies date siblings natively, and fixes active-family comment verification and qualified UFID writes. No date companions or automatic user-file migration are required.

- `StructuredMetadata.id3v2MajorVersion` is optional read evidence. The existing initializer signature remains available, so existing source continues to compile.
- Date writes to concrete ID3v2.3 tags are explicitly read-only until a verified independent codec exists. Typed date patches and Basic date changes reject safely; unchanged dates are preserved.
- Semantic write capability follows the primary write family. A secondary readable tag surface does not authorize a write there.
- Do not convert tags automatically or claim ID3v2.3 date support from an extension-wide ID3v2.4 capability result.

## Migrating from 0.6.0 to 0.7.0

These changes implement the package-side `AM-TLAM-MAPPING-2.2` target described in the [mapping contract](../reference/MAPPING_SPEC.md). They are source-compatible unless noted; behavioral changes are intentional and require application review. The changes are introduced in `0.7.0` and are not part of `0.6.0`.

### New field identities

- `MetadataFieldKey.year` is the canonical YEAR identity. `date` remains a legacy YEAR-slot spelling for source compatibility. Supplying both in one patch throws `MetadataPatchValidationError.conflictingYearRepresentations`.
- `MetadataFieldKey.standaloneDate` is the independent DATE identity. It is not a YEAR projection. `BasicMetadata.date` carries this standalone DATE value; it is not the typed `.date` legacy YEAR alias.
- `contentGroup`, `artists`, `replayGainTrackPeak`, and `replayGainAlbumPeak` are new semantic fields.
- `director`, `itunesAccount`, `itunesComposerID`, `itunesCountryID`, `itunesGapless`, `itunesHDVideo`, `itunesOwner`, `rate`, `showMovement`, `storeDescription`, `tvEpisode`, `tvEpisodeID`, `tvNetwork`, `tvSeason`, `tvShow`, and `tvShowSort` register the MP4-exclusive identities. `rate` is read-only for typed writes; the media-kind label vocabulary is not bound to numeric codes.
- The MP4-exclusive properties are readable and writable through `BasicMetadata`; `replaceBasicMetadata`/`updateBasicMetadata` route changed fields through the same typed planner as `MetadataPatch`. `.rate` remains read-only for typed writes.

### Behavioral changes

- `BasicMetadata.year` returns the complete stored YEAR text. It is never truncated to four characters and never derived from `releaseDate` or MP4 `©day`-as-release-date logic.
- YEAR, DATE, RELEASEDATE, and ORIGINALDATE are independent. Changing or clearing one no longer rewrites another. `updateBasicMetadata` no longer reconciles MP4 dates, and `MetadataValidationError.conflictingMP4Date` is retained only for source compatibility.
- MP4 `©day` is the YEAR slot. RELEASEDATE is the `RELEASEDATE` freeform; DATE is the `DATE` freeform. Applications that previously wrote full release dates to `©day` must migrate to `.releaseDate`.
- `.date` is a legacy YEAR spelling and writes the same YEAR target as `.year` where that target is writable. It is not marked `@available(*, deprecated)` in the enum; treat it as legacy in new code.
- `publisher` writes MP4 `©pub`, `conductor` writes `©con`, `work` writes `©wrk`, `contentGroup` writes `©grp`, `grouping` writes `GROUPING`, `encodedBy` writes `©enc`, `encoderSettings` writes `©too`, and `mediaType` writes the `MEDIA` freeform.
- Both `AUDIOMATOR_*_TEXT` and `TAGLIBAUDIOMETADATA_*_TEXT` MP4 namespaces are legacy provenance. No default write surface, including formatted-number APIs, creates or renames them. At `0.7.0`, they remained readable and were preserved until an explicit normalization plan retired them; the `0.8.1` change also retires selected-group provenance during ordinary edits.
- Formatted MP4 number text no longer persists padding. It writes the native pair and displays the normalized pair. A number-only formatted value preserves the resolved existing total.
- Typed pair edits recover a sole valid orphan total before writing, so `TRCK=3` plus `TXXX:TRACKTOTAL=12` becomes `3/12`. Contradictory aliases are `.ambiguous` and block the edit without mutation.
- Removing a first track/disc component with a retained total remains supported on MP4 (`0/total`) and ID3-backed formats (`/total`). ASF is the format that rejects a number-zero-plus-total request; earlier documentation that listed most formats was incorrect.
- `replaceBasicMetadata` and `updateBasicMetadata` validate YEAR text and throw `MetadataValidationError.invalidYearText` for non-date text. The typed `.year` patch path does not run this Basic-specific validator.
- Basic replacement is diff-based: an unchanged advisory preserves its native code and recognized MP4 freeform aliases, while an explicit advisory change retires the aliases. Use the typed advisory field when alias retirement must be scoped.
- `StructuredID3v2Frame.fields` is merged into the bridge payload dictionary. The `0.8.5` F-02 repair supersedes the original collision behavior: reads filter reserved/typed keys, writes ignore reserved keys in `fields`, and typed properties always win. `versionedText` is a supported ID3 write type alongside `text`, `userText`, `url`, `ufid`, `chapter`, `tableOfContents`, and `podcast`.
- Structured comments/lyrics replace-all is limited to ID3-backed formats and TrueAudio. MP4 ignores structured comments/lyrics; APE-family and FLAC/Ogg reject them.

### New APIs

- `MetadataFieldRegistry.canonicalSchemas`, `schemasBySemanticKey`, `canonicalSchema(forSemanticKey:)`, and `duplicatePreferredWriteTargets`.
- `MetadataFieldSchema.semanticKey`, `nativeTargets`, `capability(for:)`, `writeTarget(for:)`, and `mappingContractVersion`.
- `MetadataMappingCatalog` and the `MetadataNativeFamily`/`MetadataNativeTarget`/`MetadataMappingCapability` vocabulary.
- `numberingInventory(at:)`, `planNumberNormalization(at:policy:groups:)`, and `applyNumberNormalization(_:to:expectedVersion:)`.
- `MetadataNumberResolutionPolicy` values `.useNative`, `.useLegacy`, and `.replace(number:total:)`.
- `explicitAdvisoryRawValue` and the native number-private-text inventory types.

### Application migration instructions

1. Replace `.date` with `.year` for Year edits and `.standaloneDate` for a standalone Date edit. Do not supply both `date` and `year`.
2. Stop inferring Year from Release Date. Display and validate the two fields independently.
3. Migrate MP4 Release Date edits from `©day` to `.releaseDate`; keep `.year` for `©day`.
4. Stop writing or renaming private `AUDIOMATOR_*_TEXT`/`TAGLIBAUDIOMETADATA_*_TEXT` atoms. At `0.7.0`, if cleanup was required, present `planNumberNormalization` output for preview and apply that exact plan under the captured version. The `0.8.1` change also retires selected-group provenance during ordinary edits; use the explicit plan only for headless cleanup.
5. Replace any assumption that zero is absence for `ITUNESADVISORY`, `pgap`, `hdvd`, or `shwm`. Present `0` as a present false/not-explicit value.
6. Read `numberingInventory` before a number edit when the file may contain legacy standalone totals; surface `.ambiguous` instead of choosing a value. Under the `0.8.1` behavior, complete canonical pairs resolve automatically; the inventory remains the read model for unresolved components.
7. Treat the MP4-exclusive fields as container-specific. Do not advertise them for non-MP4 families; `rate` is read-only for typed writes.
8. `replaceBasicMetadata`/`updateBasicMetadata` write changed MP4-exclusive fields through the typed planner; use `applyMetadataPatch` or structured writes when you need their explicit typed or native form.

## Migrating from 0.5.3 to 0.6.0

The `0.6.0` release added audio-content continuity, validated public API additions, and raised the minimum Swift tools to 6.4. These changes are historical for the tagged release; `0.7.x` adds contract 2.2 behavior and the date/ownership corrections on top.

### Minimum Swift tools

The package manifest requires Swift tools 6.4. Toolchains older than 6.4 are rejected at manifest resolution. Swift 6.0 and 6.1 reject the source syntax, and Swift 6.3 cannot import macOS 26.5/27 SDK modules because its Clang lacks the SDK's `-target-arch-variant` support, so the previous 6.0 declaration could admit consumers that could not compile the package. Update Xcode or the Swift toolchain before resolving this version.

### Audio-content continuity

- `readSnapshot(from:includingAudioContent:)` and `readBasicSnapshot(from:includingAudioContent:)` are additive. Default reads still return `nil` audio identity and do not scan audio.
- `applyMetadataPatch` and `applyRawMetadataPatch` gained guarded overloads requiring both `expectedVersion` and `expectedAudioContent`.
- Existing unguarded overloads retain behavior. Basic replacement, whole-map raw replacement, structured writes, and public bridge writes do not gain the audio guard.
- Availability is limited to WAV, AIFF/AIFF-C, and native FLAC. Unsupported layouts return `nil` on read and throw `MetadataAudioContentError.unavailable` from a guarded write. Two missing identities never establish continuity.
- WAVE `bext` and `iXML` are excluded from the identity because TagLib may relocate them during a metadata save. Other ancillary edits can still change the token.
- The deprecated typed `applyMetadataPatch(_:to:expectedVersion:failurePolicy:)` overload forwards to the unguarded path and cannot check audio identity.
- Empty typed/raw patches bypass the guards and return a no-op result.

See [Audio-content continuity](../explanation/AUDIO_CONTENT_CONTINUITY.md).

The `0.8.6` release expands audio-content identity availability beyond the `0.6.0` layouts; see [Migrating from 0.8.5 to 0.8.6](#migrating-from-0-8-5-to-0-8-6).

### Deprecated names and replacements

| Deprecated API | Replacement |
| --- | --- |
| `readMetadata(from:)` | `bestEffortMetadata(from:)` or `readMetadataResult(from:)` |
| `rawMetadata(from:)` | `bestEffortRawMetadata(from:)` or `rawMetadataResult(from:)` |
| `readStructuredMetadata(from:)` | `bestEffortStructuredMetadata(from:)` or `readStructuredMetadataResult(from:)` |
| `rawMetadataText(from:)` | `bestEffortRawMetadataText(from:)` |
| `writeMetadata(_:to:)`, `writeMetadata(_:to:expectedVersion:)`, `writeMetadataWithVerification` | `replaceBasicMetadata` or `updateBasicMetadata` |
| `failurePolicy:` overloads | Omit the parameter; verification mismatches always throw |
| `VerificationFailurePolicy` | No replacement needed; `.warn` has no bypass effect |
| `BasicMetadata.isExplicit` setter | `explicitAdvisory` |
| `isReadableFormat(_:)`, `isWritableFormat(_:)` | `isReadableExtension(_:)`, `isWritableExtension(_:)` |
| `formatCapability(for:)` | `capability(forExtension:)` |
| `FormatSupportLevel.verified` | `fixtureCovered` or a concrete `probeFile` |
| `ArtworkVerificationExpectation.unchanged` | `.skip` |
| `TagLibManagerError.failedToRead` | `failedToReadWithUnderlying(_:)` |
| Message-only `operationFailed` emission | `operationFailedWithUnderlying(_:)`; the old case remains for compatibility and is still emitted by one numbering guard |

Deprecated declarations remain callable where source compatibility is practical. Do not build new code on them. The complete compatibility-overload table is in the [manager API](../reference/API.md).

### Behavior changes to account for

1. **Basic replacement vs. update.** `replaceBasicMetadata` replaces the complete modeled Basic projection; empty/default fields clear values. `updateBasicMetadata` captures a version and is the safe read/modify/write form. An omitted `customFields` key keeps its stored value. Calling `removeValue(forKey:)` on the dictionary or passing `BasicMetadata.empty` therefore leaves stored custom fields in place. To delete a custom field, supply an explicit empty string for its Basic value, set `MetadataPatch.customFields[key] = .remove`, or remove the key through the appropriate Raw write surface.
2. **Verification always throws.** A mismatch aborts before commit. `warnings` on a successful result are residual container advisories.
3. **Low-level product.** Starting in 0.5, the facade does not re-export `CTagLibBridge`. Add `.product(name: "TagLibAudioMetadataLowLevel", ...)` and `import CTagLibBridge` if you name bridge types.
4. **Raw native keys.** Raw APIs accept prefixless TagLib `PropertyMap` keys. `----:` native MP4 atom keys reject; use `StructuredMetadata.mp4Atoms`.
5. **MP4 dates.** In `0.7.x`, MP4 YEAR is `©day`; `.date` is a legacy YEAR alias and `.standaloneDate`/`.releaseDate` use freeforms. The older 0.6.0 behavior treated `.releaseDate` as `©day`; that is historical, not current.
6. **Number pairs.** Native ID3 families write combined `TRCK`/`TPOS`; MP4 uses `trkn`/`disk`; generic/Xiph uses separate total keys; ASF uses native text pairs. Partial removal with a retained total is supported on MP4/ID3/Xiph/APE and rejected on ASF.
7. **Privilege-bearing files.** setuid/setgid files reject before staging. Clear the bits explicitly if editing is intended.
8. **TrueAudio mixed surfaces.** Files with unmodeled APEv2 fields reject rather than silently leaving a conflicting secondary tag.
9. **Durability status.** High-level writes return `commitStatus`. `.durabilityUncertain` means the rename already committed. Do not retry blindly.
10. **ASF and structured removal.** ASF attributes are upserts. ID3 URL/UFID frames have no individual structured removal; empty payloads reject. (Structured ID3 *text* removal uses empty values and is supported.)
11. **Structured writes are collection-scoped.** Omitted collections are preserved; non-empty artwork/lyrics/comments replace their collection where supported. Empty collections require `replacingCollections` to remove the final entries.
12. **`writeTagMetadata` is not a patch.** It writes the bridge model's mapped fields. Read current values first if you intend a partial edit, and supply a verification context if you need readback. The bridge model does not expose the MP4-exclusive facade fields; use `replaceBasicMetadata` or `applyMetadataPatch` for those.
13. **RIFF policy scope.** `RIFFMetadataWritePolicy` is meaningful only for structured WAV and AIFF/AIFF-C writes. `.syncBasicFieldsToInfo` rejects for those extensions; other formats ignore the policy value.

### Source-compatibility caveat: untyped function references

Adding overloads with the same base name can make an untyped reference ambiguous:

```swift
// May fail to compile because readSnapshot has multiple overloads.
let reader = TagLibMetadataManager.readSnapshot

// Supported: give the reference an explicit function type.
let reader: (URL) throws -> MetadataSnapshot = TagLibMetadataManager.readSnapshot
```

The same caveat applied to `readBasicSnapshot`, `applyMetadataPatch`, `applyRawMetadataPatch`, and `BasicMetadataSnapshot.init` at that release. In `0.8.0`, `readSnapshot` and `readBasicSnapshot` have one public signature with a default flag; the remaining untyped-reference caveat applies to the guarded/unguarded patch overloads. Typed references and direct calls are supported; untyped references are not guaranteed across overload additions.

## Migrating from 0.4 to 0.5

The 0.5 line introduced the current product split and the explicit low-level boundary.

| 0.4 use | 0.5 migration |
| --- | --- |
| `import TagLibAudioMetadata` and direct bridge types | Add the `TagLibAudioMetadataLowLevel` product and `import CTagLibBridge`; facade-only code should not name bridge types. |
| Generic `TagLib.framework` assumptions | Use the namespaced `TagLibAudioMetadataTagLib.framework` and its install name. |
| Whole-object write APIs as partial updates | Use `MetadataPatch`/`updateBasicMetadata`; whole-object writes replace modeled fields. |
| Warning-based verification policy | Remove `failurePolicy:`; mismatches throw. |
| Boolean-only explicit metadata | Use `ExplicitAdvisory` when absence, not-explicit, explicit, and clean must remain distinct. |

The dependency artifact changed from TagLib 2.1.1 to 2.3.1 during the migration. The framework name, install name, bundle identifier, and module map are namespaced to avoid collisions with a generic `TagLib.framework`. See [Installation](INSTALLATION.md) and [Third-party notices](THIRD_PARTY_NOTICES.md).

## Migration checklist

- [ ] Resolve the package at a tag or an explicit revision; do not rely on an unnamed branch state.
- [ ] Pin production dependencies to `0.8.6` or an earlier tagged release; do not rely on an untagged `main` state.
- [ ] Add the low-level product only if you directly use bridge declarations.
- [ ] Replace deprecated reads/writes with the named alternatives.
- [ ] Remove `failurePolicy:` arguments and handle thrown verification failures.
- [ ] Update exhaustive error switches for new cases.
- [ ] Use typed function references if you store API references.
- [ ] Pass `expectedVersion` when editing from a snapshot.
- [ ] Adopt the audio guard only if automatic conflict rebasing needs it; require explicit reload when an identity is missing.
- [ ] Check `RIFFMetadataWritePolicy` scope if you write structured metadata to non-RIFF formats.
- [ ] Move Year edits to `.year`, standalone Date edits to `.standaloneDate`, and MP4 Release Date edits to `.releaseDate`.
- [ ] Audit code that assumes `BasicMetadata` edits cover every Basic property; use `MetadataPatch` for the MP4-exclusive fields.
- [ ] Check concrete ID3v2.3 tags with `StructuredMetadata.id3v2MajorVersion` before offering date edits.
- [ ] Do not infer a YEAR from DATE in low-level reads; check the native owner and absence directly.
- [ ] If you inspect MP4 comments or lyrics, expect `©cmt`/`©lyr` from typed patches; structured comment/lyric collections are still unsupported on MP4.
- [ ] Verify the final app embeds and signs the namespaced framework.
- [ ] Run your own type, integration, and distribution checks; the package's tests do not validate your app.

## What is not promised

- A stable Swift ABI or C++ ABI.
- That every 0.4/0.5 source pattern compiles without adjustment.
- That a deprecated overload behaves like the replacement in every respect.
- That a package update changes an application's conflict policy automatically.
- That an untagged `main` state is a release.
- That `replaceBasicMetadata` writes every property present on `BasicMetadata`.
