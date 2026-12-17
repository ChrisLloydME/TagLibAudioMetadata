# Native mapping contract

Contract ID: `AM-TLAM-MAPPING-2.2`. Decision date: `2026-11-09`. This page describes the package-side mapping contract introduced in `0.7.0`. `0.7.1` added date/ownership corrections; `0.7.2` finalized the native read/write/verification consistency repairs; `0.7.3` added native-owner state preservation; `0.8.0` added destination-aware write validation and the contract test system; `0.8.1` adds automatic numbering resolution and explicit-number-intent semantics; `0.8.2` fixes MP4 diagnostic text formatting; `0.8.3` corrects Store ID validation and preservation; `0.8.4` adds the MP4 metadata editor, byte-preserving `ilst` replay with fail-closed handling, and projected-key freeform reconciliation; `0.8.5` moves the binary to TagLib 2.3.1-r3 and keeps the contract ID while correcting the ASF Content Description shape, the RIFF INFO track target and the AIFF RIFF INFO surface, narrowing MP4 integer widths and treating flagged ID3v2.3 date frames as read-only; `0.8.6` keeps the contract ID and binary while adding `MetadataSnapshot.numberingInventory`, accepting unknown-sample-count FLAC/Ogg FLAC with framing validation, verifying exact MP4 semantic removals and canonical freeform precedence, and extending encoded audio-content identities; `0.8.7` keeps the contract ID and binary while validating complete frames and Ogg page/granule continuity to recover duration for unknown-sample-count FLAC/Ogg FLAC. See [Migration](../operations/MIGRATION.md) for release-specific changes.

The package-side source of truth is code:

- `Sources/TagLibAudioMetadata/MetadataFieldSchema.swift` owns the public field keys, categories, property aliases, and typed-patch policy.
- `Sources/TagLibAudioMetadata/MetadataMappingCatalog.swift` owns the exact semantic-to-native target table.
- `Sources/TagLibAudioMetadata/MetadataNativePlanning.swift` translates a validated patch value to the selected native mechanism.
- The bridge owns the concrete codecs, container dispatch, and verification paths.

The [generated mapping matrix](MAPPING_MATRIX.md) is a view of the Swift catalog. Markdown is never parsed to generate production mapping code. The Objective-C++ bridge has a parallel ordered table for its own projections, checked by cross-language parity tests; where the bridge table and Swift catalog differ, the Swift catalog and the version-specific codec tests determine typed-write behavior.

## 1. Scope and precedence

This contract applies to package APIs and native metadata targets. Application edit intent, presentation labels, import/export profiles, and cross-repository synchronization are outside this repository. The package exposes semantic operations; the application chooses when to call them.

Resolve a write in this order:

1. The exact native target declared by `MetadataMappingCatalog` for the field, family, and tag version.
2. The field schema's preferred write target and patch constraints.
3. An explicitly registered conventional extension, when the native slot is absent or unavailable.
4. Reject the operation with a typed validation error. Never invent a private field or fall back to a different semantic target after a verification failure.

A canonical semantic key is a stable package identity. It does not force TagLib's `PropertyMap` projection to use the same spelling, and a raw key is not automatically a semantic field. `MetadataFieldRegistry.schema(forPropertyMapKey:)` owns that translation.

## 2. Identities and registry

The registry distinguishes:

- **Semantic key** — `MetadataFieldKey`, stable in Swift source.
- **Native target** — exact ID3 frame, MP4 atom or freeform description, Xiph/APE text key, ASF attribute, RIFF INFO key, or Matroska tag with target level.
- **Display and import aliases** — `propertyMapKeys`, labels, and application-facing names. Aliases do not create additional stored fields.

`MetadataFieldSchema.nativeTargets` is the explicit target list. `MetadataFieldSchema.mappings` is a compatibility projection derived from those targets and must not be hand-maintained. Exactly one target per field and family is the preferred write location, except for the two components of one native number pair. A previous-version or read-only alias can be registered without becoming a write target.

Capability state is separate from existence:

| State | Meaning |
| --- | --- |
| `native` | A preferred target is a native slot for the family. |
| `conventionalExtension` | A preferred target is a declared freeform/user-text/extension convention, not a standard slot. |
| `readOnly` | A target is readable or preservable, but no verified typed write is advertised. |
| `unsupported` | No target for this family, or a gated family such as Matroska. |
| `ambiguous` | Evidence does not establish a single safe target. |

A registered location never proves round-trip behavior. Native codec tests, verification, and container-specific fixtures remain the evidence.

## 3. Dates are independent

YEAR, DATE, RELEASEDATE, and ORIGINALDATE are independent stored fields and independent edit intents. No field is synthesized from, reconciled with, truncated to, or automatically cleared because another changes. On Xiph and APE, structured PropertyMap deltas preserve an omitted date owner exactly while applying an explicit set or empty removal only to the named date. On ASF, structured PropertyMap `YEAR`/`DATE` requests reject before mutation: the ASF projection drops `YEAR` and maps `DATE` to `WM/Year`, so the exact owners require typed date fields or `asfAttributes`.

- `.year` is the canonical YEAR identity.
- The typed `.date` YEAR alias is removed in `0.8.0`. Use `.year` for YEAR; the old serialized `date` field key is rejected rather than reinterpreted.
- `.standaloneDate` is the independent DATE identity. `BasicMetadata.date` carries this standalone DATE projection.
- `.releaseDate` is RELEASEDATE.
- `.originalReleaseDate` is ORIGINALDATE.

MP4 uses `©day` for YEAR. DATE and RELEASEDATE use explicit `DATE` and `RELEASEDATE` freeform extensions. The registry records version-appropriate ID3 locations (`TYER`/`TDRC`, `TDAT`/`TXXX(DATE)`, `TDRL`, `TORY`/`TDOR`). ID3v2.4 writes use the verified codecs. Independent date writes on existing ID3v2.3 tags are currently read-only: typed and structured date edits reject before mutation, Basic rejects when a date value changes, and the transaction baseline rejects any date-frame change from raw facade writes. Low-level bridge direct writes reject every v2.3 mutation. Date frames with status, format, or grouping headers are read-only for facade writes and reject before staging; nonstandard v2.3 UTF-8 date text is accepted on read. `StructuredMetadata.id3v2MajorVersion` exposes the observed primary version for concrete-file capability UI; it is not a version-conversion request. WAV uses the RIFF INFO `ICRD` year when ID3v2 supplies no year. ID3v1-only MPEG reads the ID3v1 year. Xiph/APE use the declared text keys. ASF uses its registered attributes. RIFF INFO has no independent DATE target.

YEAR may contain complete stored date text. Read it as-is; never take the first four characters. `replaceBasicMetadata` and `updateBasicMetadata` validate YEAR text with the frozen Basic-specific `isRepresentableYearText` prefix filter (unsigned year, or four digits followed by `-`, `/` or `.`); it is not a calendar grammar, and the typed patch path does not run it. `MetadataValidationError.invalidYearText` is the Basic rejection.

No automatic fallback supplies one date field from another. When two requested fields cannot coexist in a layout, reject that operation before mutation.

## 4. Numbers, totals, and legacy recovery

Native pairs are authoritative:

| Family | Number/total representation |
| --- | --- |
| ID3v2.3/2.4 | Combined `TRCK` / `TPOS`; movement uses `MVIN`. |
| MP4 | Native `trkn` / `disk` integer pairs; movement number/count use independent `©mvi` / `©mvc` integer atoms. |
| Xiph | Separate `TRACKNUMBER`/`TRACKTOTAL` and `DISCNUMBER`/`DISCTOTAL`. |
| APE-family | Separate `TRACK`/`TRACKTOTAL` and `DISC`/`DISCTOTAL`. |
| ASF | `WM/TrackNumber` and `WM/PartOfSet` text pairs. |
| RIFF INFO | `IPRT`; no typed total target in this profile. RIFF INFO targets are read/preserve registrations, not typed write destinations. |

Track and disc components accept zero as explicit removal and otherwise begin at one; an omitted component retains its current value. BPM and movement numbering begin at zero. MP4 track/disc components accept unsigned 16-bit values through `65535`; MP4 movement atoms and the MP4 `tmpo` BPM codec accept `0...32767` and reject larger values before staging. Removing a first component while retaining a total is supported on MP4 (`0/total` sentinel), ID3-backed formats (`/total` text), and separate-key Xiph/APE layouts. ASF rejects a number-zero-plus-total pair; remove both components instead.

`numberingInventory(at:)` reports native components, legacy standalone aliases, and both private MP4 formatting namespaces with exact values and identities. `MetadataSnapshot.numberingInventory` derives the same inventory from an existing snapshot's raw and structured metadata without reopening the file, carrying the snapshot's captured file version when available. States:

- `native` — one consistent native value;
- `recoveredLegacy` — a sole valid legacy candidate;
- `ambiguous` — multiple disagreeing or malformed candidates;
- `invalid` — candidates exist but cannot be parsed safely;
- `absent` — no value.

`planNumberNormalization(at:policy:groups:)` captures the file version and returns an immutable plan. `applyNumberNormalization(_:to:)` requires the same version, writes the native pair first, retires only the selected aliases and private identities, and verifies persistence and removal. Untouched groups are not resolved or cleaned. `.useNative` cannot discard malformed or multi-valued native data; `.useLegacy` falls back to a native component only when there are no legacy candidates, otherwise the ambiguity must be resolved with `.replace(number:total:)`.

No default write surface creates or renames `AUDIOMATOR_*_TEXT` or `TAGLIBAUDIOMETADATA_*_TEXT` MP4 atoms. As amended on 2026-11-16 and 2026-11-17 and released in `0.8.1`, ordinary typed/Basic numbering edits and `MetadataPatch.numberText` resolve an explicit component first, then a valid canonical native value, then unambiguous legacy evidence, and retire exact private provenance of the edited group on the same staged file as all other requested fields. Presence is intent: `n/0` and a slash followed by an empty total store an explicit zero and never recover the old total; only an omitted total resolves. Non-strict or malformed private evidence cannot supply a missing canonical component, and such an edit rejects with `ambiguousNumberRecovery` unless the caller supplies the value or replaces the pair explicitly. Untouched groups preserve provenance. No UI storage-source choice or separate migration step is required. Explicit normalization plans remain optional maintenance APIs. Custom-field writes are not a cleanup mechanism; avoid package-reserved names in custom data.

## 5. Explicit advisory

`ExplicitAdvisory` has four semantic states:

| State | Meaning | MP4 `rtng` | Text surfaces |
| --- | --- | --- | --- |
| `unspecified` | No representation | absent | absent |
| `notExplicit` | Present, not explicit | `0` | `"0"` |
| `explicit` | Explicit | `1` | `"1"` |
| `clean` | Clean | `2` | `"2"` |

Zero is a present value, not absence. Unknown existing codes are retained in `explicitAdvisoryRawValue` with `.unspecified` semantics and are not recoded during an unrelated save. An explicit replacement to one of the four states is allowed and verified.

The Boolean `explicitContent` / `isExplicit` projection is lossy. `isExplicit = false` records `.clean`; it does not mean absence or `.notExplicit`.

## 6. MP4-exclusive and gated Matroska identities

The registry includes the MP4-exclusive identities for director, account, composer/country IDs, gapless, HD video, owner, rating, show movement, store description, TV episode/network/season/show/sort, and media kind. Store IDs, TV numbers, and Boolean atoms use exact native values. Unknown media-kind codes round-trip.

Album, Artist, Catalog and Genre Store IDs are nonnegative Swift `Int` values in a typed patch. ID3, Xiph and APE destinations store their decimal text and accept values through `Int.max`. MP4 `plID` and `cnID` use eight-byte signed type-21 atoms and retain nonnegative values through `Int.max`. MP4 `atID`, `geID`, `cmID`, `sfID`, `tves` and `tvsn` use four-byte signed type-21 atoms, so the concrete MP4 limit is `Int32.max`; values above it would be negative to external readers and are rejected before staging. The direct bridge full-model writer applies the same limits for its `atID` and `geID` fields. The one-byte `stik` API range remains `0...255`; `128...255` is not verified as external numeric interoperability and is recorded as a deferred adjacent limitation.

Movement Number and Count use independent `©mvi` and `©mvc` integer atoms; they are not components of a shared track/disc pair. The native range is `0...32767`, while MP4 track/disc components retain the unsigned 16-bit range through 65535. Content Group, Grouping and Work are independent native owners, and Encoded By and Encoder Settings are independent native owners; verification checks the exact untouched sibling rather than a fallback projection.

`.rate` is registered read-only for typed writes: the atom is readable and preserved, but no verified native rating type or scale is available. `.itunesMediaType` (`stik`) round-trips as an integer; the package does not bind a label vocabulary to numeric codes.

Two Matroska registrations exist for `tvEpisode` and `tvSeason` (`PART_NUMBER@TargetTypeValue=50/60`). They report `.unsupported` and have no preferred write target until a verified native codec and fixture coverage exist. They are target registrations, not advertised MKV support.

## 7. Aliases, custom fields, and preservation

Read-side aliases are compatibility candidates, not write fan-out instructions. The exact native target is written; recognized old aliases are retired only for an explicitly changed field. Untouched physical spellings are preserved where the container permits it.

Raw APIs use prefixless TagLib `PropertyMap` keys. Native MP4 `----:` atom keys are rejected by raw APIs and must use `StructuredMetadata.mp4Atoms`. `RawMetadataPatch` is a delta over the visible PropertyMap; it verifies the complete visible map and is not an oracle for opaque native data.

Custom fields are arbitrary keys, but schema-known names are rejected from `MetadataPatch.customFields` so one semantic field cannot be written through two representations. The current bridge still permits reserved hidden formatting names through low-level custom-field writes; clients must not use them.

On MP4, a custom field that already exists as a freeform atom and whose scalar projection is unchanged retains its original name spelling, locale and native value array. Untouched `ilst` atoms are replayed byte-for-byte in original order, or the save rejects before mutation. Changed freeforms are reconciled by TagLib's projected `PropertyMap` key: distinct visible keys remain separate even when they share a projected alias, and an edit or removal that cannot identify one physical freeform rejects. On ASF, a semantic custom field is a native Unicode attribute rather than a PropertyMap-only key; only the edited field's case aliases are reconciled. These rules preserve state that a scalar read/modify/write cannot represent.

Semantic `.comment` and `.lyrics` use their native container owner: qualified ID3 collections on ID3-backed formats and the ordinary MP4 `©cmt`/`©lyr` atoms on MP4. The structured `comments`/`lyrics` collections are a separate API surface and are not a substitute for those typed fields.

## 8. Format behavior and evidence

The package exposes ID3v2, MP4, Xiph, APE, ASF, RIFF INFO, and fallback PropertyMap surfaces according to the selected format family. Typed and Basic writes never select `.riffInfo`: `FormatCapability.metadataFieldFormats` omits it, so WAV semantic writes use ID3v2 while RIFF INFO is preserved, and AIFF/AIFF-C have no RIFF INFO surface. A raw merge can still update an INFO key that TagLib exposes through its PropertyMap (for example `TITLE`), and a raw RIFF ID such as `INAM` is not an INFO PropertyMap key. Container dispatch and the declared support matrix are in [Formats](FORMATS.md) and [Bridge reference](BRIDGE.md).

Evidence is layered:

- **fixtureCovered** — the repository has a fixture and regression tests for a declared family/extension; not every field or variant is proven.
- **experimental** — a save path exists but container behavior is incomplete.
- **upstreamSupported** — TagLib exposes the format; this package has no round-trip fixture.
- **readOnly** — no save path.

A capability label is not a release verdict. Cross-tool conformance, minimum-OS runtime, device runtime, sanitizers, and application adoption are separate evidence. See [Testing](../operations/TESTING.md), [Mapping test acceptance](../operations/MAPPING_TEST_STRATEGY.md), and [Status](../operations/STATUS.md).

## 9. Implementation boundaries

Implemented in the current source tree:

- the explicit native target registry and generated field reference;
- independent YEAR/DATE/RELEASEDATE/ORIGINALDATE targets, with existing ID3v2.3 tags read-only for independent date writes;
- native number pairs, independent MP4 movement atoms, inventory states, and explicit normalization plans;
- four-state advisory storage with raw unknown-code preservation;
- the MP4-exclusive typed fields, with `.rate` read-only;
- the `0.8.4` MP4 metadata editor for the 15 writable non-PropertyMap atoms, byte-preserving `ilst` replay with fail-closed unparsed/ambiguous outcomes, and projected-key freeform reconciliation;
- the `0.8.5` correction set: authoritative tag ownership and read precedence, legacy-preserving promotion, primary-tag write boundaries, narrowed MP4 integer widths, ASF/RIFF target descriptors and flagged ID3v2.3 date read-only behavior;
- the `0.8.6` additions: `MetadataSnapshot.numberingInventory`, unknown-sample-count FLAC/Ogg FLAC acceptance with framing validation, exact MP4 semantic atom removal verification with canonical freeform Basic precedence, pinned-directory commit handling and expanded encoded audio-content identity coverage;
- the `0.8.7` update: unknown-sample-count native FLAC and Ogg FLAC duration recovery from validated complete audio frames and Ogg page/granule continuity;
- gated Matroska target registrations with no advertised write support;
- native-owner preservation across PropertyMap replay on MP4 and ID3-backed files, independent low-level YEAR/DATE reads, exact untouched MP4 custom-field spelling/arrays, and native ASF custom attributes (added in `0.7.3`).

Known boundaries:

- `.rate` typed writes are withheld.
- Matroska `tvEpisode`/`tvSeason` writes are not implemented.
- The bridge and Swift catalog are separate representations; parity tests guard them.
- `replaceBasicMetadata` differences use the same planner/capability rules as typed fields, including MP4-exclusive fields; `.rate` remains read-only.
- Extension-level capability cannot identify a concrete tag version; inspect `StructuredMetadata.id3v2MajorVersion` before offering ID3 date edits.
- ASF has no verified total-only number representation.
- MP4 atoms that the bridge cannot capture or replay fail closed; explicit edits/deletions of unparsed atoms and ambiguous multi-freeform projections reject. The byte-preservation evidence covers committed and constructed layouts, not arbitrary external MP4 variants.
- Cross-tool fixtures for YEAR/DATE/RELEASEDATE independence are limited to the formats covered by [mapping test acceptance](../operations/MAPPING_TEST_STRATEGY.md).

The generated matrix lists every profile and exact target. Any normative change must update the Swift catalog, the bridge codec where applicable, the field reference, the matrix, and the relevant tests together.

## Conformance repairs after 0.7.0

### 0.7.2 release

Version `0.7.2` separates native Xiph/APE YEAR and DATE ownership from engine aliases in reads, semantic writes, raw replacement/delta, and generic map replay. Untouched native date arrays and malformed values are verified without collapsing them. ID3/MP4 date preservation is checked against native frames/atoms; a changed engine DATE projection does not authorize changing an unedited native owner. Encoded By and Encoder Settings are independent, MP4 movement uses `©mvi`/`©mvc`, and MP4 Content Group/Grouping/Work are verified separately. The existing native layouts and contract ID were unchanged.

FLAC scalar comments use the Xiph verification path even when a secondary ID3 surface is supported. Qualified MusicBrainz recording identifiers use the UFID owner codec. Semantic write capability follows the primary write family; secondary readable tags do not authorize semantic writes.

ID3v2.3 date targets are registered read-only until a verified native codec exists. These changes do not establish an ID3v2.3 TDAT/TDRL codec, arbitrary unknown-advisory assignment, MKV writes, or a RATE scale. Unknown advisory preservation and typed known-state edits remain distinct from assigning a new unknown native code.

### 0.7.3 release

Version `0.7.3` extends the same contract without new native identifiers. It preserves untouched MP4 item and ID3 frame date owners, including native absence, during raw, semantic-custom and structured PropertyMap replay; reads independent YEAR/DATE values from native owners in the low-level model on MP4, ID3, Xiph and APE; retains unchanged MP4 custom-field name spelling and arrays; routes MP4 `.comment`/`.lyrics` through `©cmt`/`©lyr`; and verifies ASF native absence and custom attributes. None of this makes an existing ID3v2.3 tag writable for independent date edits.

### 0.8.0 release

Version `0.8.0` keeps contract 2.2 and the same native target registrations. The 2026-11-15 public write-contract repairs add destination-aware validation and preservation to existing targets and make previously advertised routes executable, including the XM tracker-name typed route and canonical-key MP4 freeform raw edits. They add no mapping-contract identity and no new writable family; native `----:` MP4 keys remain rejected at raw boundaries. See [Migration](../operations/MIGRATION.md#migrating-from-0-7-3-to-0-8-0) and the [remediation record](../records/remediation/REM-2026-11-15-public-write-contract.md).

### 0.8.1 release

Version `0.8.1` keeps contract 2.2 and every native target registration. It changes track/disc resolution and private-provenance retirement as described in section 4, adds explicit-zero intent through the facade, direct bridge, MP4 native and PropertyMap paths, and rejects opaque partial recovery that cannot name a canonical component. There is no new public API, mapping identity or binary dependency. Release source `558df00` has package-only Debug acceptance; see [Migration](../operations/MIGRATION.md#migrating-from-0-8-0-to-0-8-1) and the [repair record](../records/remediation/REM-2026-11-17-numbering-contract-repairs.md).

### 0.8.2 release

Version `0.8.2` keeps contract 2.2 and every native target registration. It changes only human-readable diagnostics: MP4 ItemMap values are formatted by native item type, and `covr` reports the number of cover images and each image's byte size. There is no new public API, mapping identity or binary dependency. See [Migration](../operations/MIGRATION.md#migrating-from-0-8-1-to-0-8-2), [Reading raw metadata](../guide/READING.md#read-raw-metadata) and the [changelog](../../CHANGELOG.md).

### 0.8.3 release

Version `0.8.3` keeps contract 2.2 and every native target registration. It corrects Store ID validation and preservation: text-backed tags retain the full nonnegative `Int` range, MP4 `plID` and `cnID` use 64-bit signed atoms, and MP4 `atID` and `geID` retain the then-advertised unsigned 32-bit bound. The `0.8.5` repair below supersedes that MP4 `atID`/`geID` limit. The typed schema exposes the format-independent range and the patch writer applies the concrete MP4 limit. There is no new public API, mapping identity or binary dependency. See [Migration](../operations/MIGRATION.md#migrating-from-0-8-2-to-0-8-3) and the [changelog](../../CHANGELOG.md).

### 0.8.4 release

Version `0.8.4` keeps contract 2.2 and every native target registration. It adds the public `MP4MetadataEditorField` projection and `applyMP4MetadataEditorPatch` transaction for the 15 writable non-PropertyMap atoms, replays untouched `ilst` atoms byte-for-byte in original order or rejects before mutation, reconciles non-shadowed freeforms by TagLib's projected `PropertyMap` key, and rejects non-canonical native-alias synthesis on raw and structured MP4 writes. It removes no public signature and changes no mapping identity or binary dependency. No full acceptance campaign is recorded for this source; see [Migration](../operations/MIGRATION.md#migrating-from-0-8-3-to-0-8-4), [Preservation](../explanation/PRESERVATION.md#mp4-ilst-byte-preservation) and the [remediation record](../records/remediation/REM-2026-11-29-mp4-editor-preservation.md).

### 0.8.5 release

Version `0.8.5` keeps contract 2.2 and every native target registration. It moves the dependency to `taglib-binary-2.3.1-r3`, makes read ownership authoritative, preserves legacy owners during first promotion, rejects unsupported primary-tag writes before staging, completes native ID3/FLAC/XM erase, and applies the target, integer-width and read-only corrections below. It adds `MetadataValidationError.unsupportedVerificationTextField` and removes no public signature. No full acceptance campaign is recorded for source `14e8d7c`; see [Migration](../operations/MIGRATION.md#migrating-from-0-8-4-to-0-8-5), [Status](../operations/STATUS.md) and the [MP4 integer evidence](../records/verification/VER-2026-12-08-mp4-integer-evidence.md).

### 0.8.7 release

Version `0.8.7` keeps contract 2.2, every native target registration, the TagLib 2.3.1-r3 binary and every public signature while recovering `BasicMetadata.duration` from validated complete frames and Ogg page/granule continuity for native FLAC and Ogg FLAC files with an unknown (`0`) `STREAMINFO` sample count, rejecting truncated, short nonfinal, or corrupt streams fail-closed. No separate acceptance campaign is recorded for source `6ae1ff6`; the latest canonical-Debug-accepted source is `0.8.6` campaign source `91bf130` (tree `6d5dbf3`). See [Migration](../operations/MIGRATION.md#migrating-from-0-8-6-to-0-8-7), [Reading metadata](../guide/READING.md#read-structured-metadata) and [Status](../operations/STATUS.md).

### 0.8.6 release

Version `0.8.6` keeps contract 2.2, every native target registration, the TagLib 2.3.1-r3 binary and every public signature while adding `MetadataSnapshot.numberingInventory`. It accepts native and Ogg FLAC files with a valid unknown STREAMINFO sample count when audio framing and Ogg ending/serial state validate, verifying exact MP4 semantic atom removals while retaining case-distinct freeforms and preferring canonical freeforms in Basic reads, pinning transaction commits to the validated parent directory, and extending encoded audio-content identities to ID3v2-prefixed FLAC, MPEG audio, MP4 AAC/ALAC and Ogg Vorbis/Opus. Canonical Debug and 45/45 calibration accepted campaign source `91bf130` (tree `6d5dbf3`); no Release, ASan, TSan, consumer or platform campaign is recorded. See [Migration](../operations/MIGRATION.md#migrating-from-0-8-5-to-0-8-6), [Status](../operations/STATUS.md) and [VER-2026-12-16-debug-gate](../records/verification/VER-2026-12-16-debug-gate.md).

### 0.8.5 MP4 integer repair

The F-10 repair on `fix-and-rework` narrows the MP4 destinations for `atID`, `geID`, `cmID`, `sfID`, `tves` and `tvsn` from the prior `UInt32.max` advertisement to `0...Int32.max`. The pinned TagLib codec renders these owners as four-byte QuickTime signed type-21 integers; the package's own unsigned readback was masking the external negative interpretation. `plID` and `cnID` remain eight-byte type-21 owners through `Int.max`. The repair applies to typed patches, Basic through the typed planner, the MP4 editor for its exposed IDs, direct structured atoms and the low-level full-model writer for `atID`/`geID`. The one-byte `stik` signed-wire finding is explicitly deferred; see [the repair record](../records/remediation/REM-2026-12-08-mp4-integer-repair.md) and [the evidence record](../records/verification/VER-2026-12-08-mp4-integer-evidence.md).

### 0.8.5 ownership and target corrections

Version `0.8.5` keeps contract 2.2 and the same semantic field identities, but corrects target descriptors that did not match the pinned codecs:

- ASF `Author` (`ARTIST`) and `Description` (`COMMENT`) register as single-valued Content Description attributes instead of text arrays. Repeatable ASF attributes remain available through typed custom fields, raw arrays and `StructuredMetadata.asfAttributes`.
- The RIFF INFO track target is `IPRT`, not the nonstandard `ITRK` reading.
- AIFF/AIFF-C no longer register a RIFF INFO surface; they retain ID3v2.
- MP4 `atID`, `geID`, `cmID`, `sfID`, `tves` and `tvsn` are capped at `Int32.max`; `plID`/`cnID` remain 64-bit; BPM and movement are capped at `32767`.
- The track/disc schema minimum moved from `1` to `0` so a zero component can express removal. Zero is not a stored track/disc value; the component is cleared, and the pair rules in section 4 decide whether a total-only pair survives.
- ID3v2.3 date frames carrying status, format or grouping flags are read-only and report `read_only_reject`, not `supported`.
- The dependency pin moved to `taglib-binary-2.3.1-r3`. This changes the resolved binary, not the mapping contract or native target set.

These are corrections to the existing contract, not a new contract ID or native target namespace. The generated [mapping matrix](MAPPING_MATRIX.md) and [field reference](FIELDS.md) are the exact current targets. Read ownership is also stricter: MPEG uses `ID3v2 > APEv2 > ID3v1`, TrueAudio uses `ID3v2 > ID3v1`, canonical ID3v2 frames outrank `TXXX` aliases, and MP4 native atoms outrank registered freeform aliases. See [Migration](../operations/MIGRATION.md#migrating-from-0-8-4-to-0-8-5) for consumer actions.

## Related references

- [Native mapping matrix](MAPPING_MATRIX.md) — generated from `MetadataMappingCatalog.swift`.
- [Field reference](FIELDS.md) — public field semantics and typed-patch policy.
- [Formats](FORMATS.md) — declared capability and container limits.
- [Write semantics](../explanation/PRESERVATION.md) — preservation and verification.
- [Migration](../operations/MIGRATION.md) — changes from the tagged releases.
