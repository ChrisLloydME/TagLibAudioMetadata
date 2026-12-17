# Format capability and limitations

This is the canonical reference for declared format coverage. It describes the capability registry in `Sources/CTagLibBridge/TLFormatRegistry.mm`, the container masks in `Sources/CTagLibBridge/Internal/TLMetadataCore.inc`, the evidence labels and field allowlists in `Sources/CTagLibBridge/Internal/TLRawInspection.inc`, and the field schema in `Sources/TagLibAudioMetadata/MetadataFieldSchema.swift`.

Version `0.8.7` is the latest published release; it keeps the TagLib 2.3.1-r3 binary and mapping contract `AM-TLAM-MAPPING-2.2` while recovering `BasicMetadata.duration` from validated complete frames and Ogg page/granule continuity for unknown-sample-count native FLAC and Ogg FLAC streams on top of the `0.8.6` snapshot numbering inventory, FLAC unknown sample-count support, exact MP4 semantic atom removals and canonical freeform precedence, pinned-directory commits and expanded encoded audio-content identities, the `0.8.5` ownership, write-boundary and reader corrections, the `0.8.4` native MP4 editor and byte-preserving `ilst` writes, the `0.8.3` Store ID validation fix, the `0.8.2` MP4 diagnostic formatting fix, the `0.8.1` automatic numbering resolution, explicit-zero intent and opaque-recovery rejection, the `0.8.0` breaking API cleanup, destination-aware write validation and contract test system, the `0.7.2` native-mapping repairs and the `0.7.3` native-owner state preservation. The package side of mapping contract `AM-TLAM-MAPPING-2.2` was introduced in `0.7.0`. The matrix below is generated from the source registry. A declared label is not proof that every file, field, codec variant, or platform works: query the capability API for the extension and field in question, then validate a concrete file.

## How to read capability evidence

```swift
let family = TagLibMetadataManager.capability(forExtension: "m4a")
let concrete = try TagLibMetadataManager.probeFile(at: url)
let fieldSupport = concrete.writeSupport(for: .artwork)
```

| API | What it answers |
| --- | --- |
| `capability(forExtension:)` | Declared family metadata for an extension. Does not open a file. |
| `probeFile(at:)` | Opens and parses a concrete file, then returns its declared family capability. Does not test POSIX write permission, ACLs, disk space, or sandbox access. |
| `supportLevel` | Evidence level for the capability's requested extension, or the primary extension for `formatCapabilities`. |
| `supportLevel(forExtension:)` | Evidence level for another alias in the same family. |
| `readSupport(for:)` / `writeSupport(for:)` | Family flags, field mappings, artwork flags, explicit allowlists, schema-level withholding, and primary-native-family capability. A secondary readable tag surface does not authorize a semantic write. This is a declared capability, not a typed-write promise; `.rate` is read-only despite having a readable mapping, and a concrete ID3v2.3 tag must be checked for date editability. |
| `canWriteArtwork` | Artwork write availability; separate from `structuredWriteSupport`. |
| `structuredReadSupport` / `structuredWriteSupport` | Non-artwork structured frames, atoms, and attributes. A `.propertyMap` level can still support structured artwork. |
| `preservesMultiValueProperties` | Family-level repeated-`PropertyMap` support, not a per-field guarantee. |
| `readableFields` / `writableFields` | Optional explicit allowlists; `nil` means infer from schema mappings. Currently used by tracker formats. |
| `metadataFieldFormats` | Derived from declared containers: always includes `.tagLibPropertyMap`; adds `.id3v2`, `.mp4`, `.xiph`, `.ape`, and `.asf` when those container names are present; adds `.flac` for the FLAC family. It does not add `.riffInfo` or `.matroska`, so RIFF INFO and Matroska query paths require the raw/structured APIs. |

### Evidence levels

| Level | Meaning |
| --- | --- |
| `fixtureCovered` | The repository contains a fixture and regression tests for this extension. Not every alias, field, or codec variant is tested. |
| `experimental` | Available for evaluation, but container-specific behavior is incomplete. |
| `upstreamSupported` | TagLib exposes the format, but this package has no round-trip fixture for it. Treat it as an unverified parser path. |
| `readOnly` | Readable by the package, with no supported save path. |
| `unsupported` | No supported parser or field mapping exists. |
| `verified` | Deprecated spelling; never returned by capability lookup. Use `fixtureCovered` or a concrete probe. |

The level is configured per extension. For a capability from `capability(forExtension:)`, `supportLevel` is the level of that extension; `formatCapabilities` uses the primary extension. Use `extensionSupportLevels` or `supportLevel(forExtension:)` to compare aliases.

## Format matrix

<!-- BEGIN GENERATED FORMAT MATRIX -->
<!-- Generated from TLFormatRegistry.mm, TLMetadataCore.inc, and TLRawInspection.inc. -->

The registry contains 22 families and 37 extensions. R/W means a declared save path exists; it does not promise every metadata surface or every file layout. Artwork R/W is independent of non-artwork structured support.

| Evidence level | Families |
| --- | --- |
| `fixtureCovered` | 16 |
| `experimental` | 2 |
| `upstreamSupported` | 2 |
| `readOnly` | 2 |

| Family (identifier) | Extensions | R/W | Declared containers | Structured read/write | Primary evidence | Artwork | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- |
| MPEG Audio / ID3 (`mpeg-id3`) | `mp3`, `mp2` | R/W | tag, propertyMap, id3v1, id3v2, ape | container / container | fixtureCovered | R/W | ID3v2 is the preferred rich metadata container; ID3v1 is treated as a low-fidelity fallback. |
| Raw AAC (`mpeg-aac`) | `aac` | R/W | tag, propertyMap, id3v2 | container / container | fixtureCovered | R/W | Raw AAC uses MPEG ID3v2 frames, comments, lyrics, artwork, and PropertyMap deltas. |
| MP4 / MPEG-4 Audio (`mp4`) | `m4a`, `m4r`, `m4b`, `m4p`, `mp4`, `m4v`, `3g2` | R/W | tag, propertyMap, mp4 | container / container | fixtureCovered | R/W | MP4 atoms and iTunes freeform atoms are exposed for structured editing. |
| FLAC (`flac`) | `flac` | R/W | tag, propertyMap, xiph, id3v1, id3v2 | container / propertyMap | fixtureCovered | R/W | Structured reads expose FLAC pictures; structured writes support PropertyMap deltas and complex-property artwork. |
| Ogg Vorbis (`ogg-vorbis`) | `ogg` | R/W | propertyMap, xiph | container / propertyMap | fixtureCovered | R/W | Xiph comments preserve repeated PropertyMap values. |
| Ogg Opus (`ogg-opus`) | `opus` | R/W | propertyMap, xiph | container / propertyMap | fixtureCovered | R/W | Xiph comments preserve repeated PropertyMap values. |
| Ogg FLAC (`ogg-flac`) | `oga` | R/W | propertyMap, xiph | container / propertyMap | fixtureCovered | R/W | Xiph comments preserve repeated PropertyMap values. |
| Ogg Speex (`ogg-speex`) | `spx` | R/W | propertyMap, xiph | container / propertyMap | upstreamSupported | R/W | Xiph comments preserve repeated PropertyMap values. |
| Monkey's Audio (`ape`) | `ape` | R/W | tag, propertyMap, ape | propertyMap / propertyMap | fixtureCovered | R/W | APE item metadata is currently surfaced through PropertyMap values. |
| WavPack (`wavpack`) | `wv` | R/W | tag, propertyMap, ape | propertyMap / propertyMap | fixtureCovered | R/W | APE item metadata is currently surfaced through PropertyMap values. |
| Musepack (`musepack`) | `mpc` | R/W | tag, propertyMap, ape | propertyMap / propertyMap | fixtureCovered | R/W | APE item metadata is currently surfaced through PropertyMap values. |
| WAV / RIFF (`wav`) | `wav` | R/W | tag, propertyMap, id3v2, riffInfo | container / container | fixtureCovered | R/W | Structured properties update existing owners under preserveInfo. Native frames use ID3v2, and id3v2Only removes RIFF INFO. |
| AIFF (`aiff`) | `aiff`, `aif`, `aifc`, `afc` | R/W | tag, propertyMap, id3v2 | container / container | upstreamSupported | R/W | Structured writes use ID3v2. |
| TrueAudio (`trueaudio`) | `tta` | R/W | tag, propertyMap, id3v1, id3v2 | container / container | fixtureCovered | R/W | Structured reads and writes support ID3v2 frames, comments, lyrics, artwork, and PropertyMap deltas. |
| ASF / WMA (`asf`) | `wma`, `asf` | R/W | tag, propertyMap, asf | container / container | fixtureCovered | R/W | ASF attributes are exposed for structured editing. |
| DSF (`dsf`) | `dsf` | R/W | tag, propertyMap, id3v2 | container / container | fixtureCovered | R/W | DSF uses ID3v2 tags internally; structured editing supports ID3 frame upserts, PropertyMap deltas and artwork; comment/lyric collection replacement is unsupported. |
| DSDIFF (`dsdiff`) | `dff`, `dsdiff` | R/W | tag, propertyMap, id3v2 | container / container | fixtureCovered | R/W | DSDIFF uses ID3v2 tags internally; structured editing supports ID3 frame upserts, PropertyMap deltas and artwork; comment/lyric collection replacement is unsupported. |
| Shorten (`shorten`) | `shn` | read-only | tag, propertyMap | propertyMap / none | readOnly | — | Read-only format. |
| MOD Tracker Module (`mod`) | `mod`, `module`, `nst`, `wow` | read-only | tag, propertyMap | propertyMap / none | readOnly | — | Read allowlist: title, comment, trackerName. MOD metadata is limited to title, comment, and a format-derived tracker name. |
| Scream Tracker 3 Module (`s3m`) | `s3m` | R/W | tag, propertyMap | propertyMap / propertyMap | experimental | — | Read allowlist: title, comment, trackerName. Write allowlist: title, comment. Writes are limited to title and comment; fixed-width tracker storage may normalize text. |
| Impulse Tracker Module (`it`) | `it` | R/W | tag, propertyMap | propertyMap / propertyMap | experimental | — | Read allowlist: title, comment, trackerName. Write allowlist: title, comment. Writes are limited to title and comment; fixed-width tracker storage may normalize text. |
| FastTracker Module (`xm`) | `xm` | R/W | tag, propertyMap | propertyMap / propertyMap | fixtureCovered | — | Read allowlist: title, comment, trackerName. Write allowlist: title, comment, trackerName. Writes are limited to title, comment, and tracker name; fixed-width instrument/sample fields normalize comment text and may pad the tracker name. |
<!-- END GENERATED FORMAT MATRIX -->

## Cross-format behavior

### Number pairs

| Storage family | Track/disc representation |
| --- | --- |
| ID3-backed: MPEG/MP2, raw AAC, WAV, AIFF/AIFF-C, TrueAudio, DSF, DSDIFF | Combined `TRCK` / `TPOS`; movement number/count uses `MVIN`. Standalone `TXXX:TRACKTOTAL`, `TXXX:TOTALTRACKS`, `TXXX:DISCTOTAL`, and `TXXX:TOTALDISCS` are readable legacy aliases. |
| MP4 | Native `trkn` / `disk` integer pairs. `----:com.apple.iTunes:TRACKTOTAL` and sibling freeforms are legacy aliases, never the write target. |
| MP4 movement | Independent integer atoms `©mvi` / `©mvc`; movement is not a shared `trkn`-style pair. |
| FLAC, Ogg Vorbis/Opus/FLAC/Speex | Separate `TRACKNUMBER` / `TRACKTOTAL` and `DISCNUMBER` / `DISCTOTAL` keys. |
| APE, WavPack, Musepack | Separate `TRACK` / `TRACKTOTAL` and `DISC` / `DISCTOTAL` keys. |
| ASF | `WM/TrackNumber` and `WM/PartOfSet` text pairs; normalized writers combine `number/total` in the native attribute. |

- Track and disc components accept `0...Int32.max` as write intent, with native MP4 pairs limited through `65535`. A zero clears the selected component; an omitted component preserves its current value. A zero number with a positive total is a total-only pair where supported, and a zero total keeps a positive number. ASF rejects the zero-number/positive-total case. `.remove` also unsets a component; BPM and movement numbering begin at zero. MP4 movement and BPM values are bounded to `0...32767` and reject before staging when outside the range.
- Removing a first component while retaining a total is supported on MP4 (`0/total` sentinel), ID3-backed formats (`/total` text), and separate-key Xiph/APE layouts. **ASF rejects a number-zero-plus-total request** because its number codec has no verified total-only representation. Remove both components to clear an ASF pair.
- Native pair components are authoritative. A sole valid orphan total is exposed as `.recoveredLegacy` by `numberingInventory(at:)`; contradictory or malformed aliases are `.ambiguous`/`.invalid`.
- A typed pair edit resolves an explicit component first, then a valid canonical native value, then a sole unambiguous legacy candidate. The untouched group is preserved; missing components with opaque or conflicting private evidence reject instead of guessing. The edited group's recognized aliases and private provenance retire in the same transaction. Unrelated Basic edits preserve orphan totals and private provenance.
- Presence is intent: `n/0` and a slash followed by an empty total store an explicit zero and never recover the old total. Only an omitted total resolves. The rule holds through the facade, direct bridge, MP4 native and PropertyMap paths and for package-written ID3 text.
- Exact MP4 text padding has no standard portable representation. `numberText` and `writeTrackNumberText` write the native pair and report the normalized display; they never create private atoms.

### Dates

| Semantic field | ID3v2.3 | ID3v2.4 | MP4 | Xiph/APE | ASF | RIFF INFO |
| --- | --- | --- | --- | --- | --- | --- |
| `.year` (canonical YEAR) | `TYER (read)` | `TDRC` | `©day` | `YEAR` | `WM/Year` | `ICRD` |
| `.standaloneDate` | `TDAT (read)` | `TXXX(DATE)` | `DATE` freeform | `DATE` | `DATE` extension | — |
| `.releaseDate` | `EXTFRAME(TDRL) (read)` | `TDRL` | `RELEASEDATE` freeform | `RELEASEDATE` | — | — |
| `.originalReleaseDate` | `TORY` (read; year only) | `TDOR` | `ORIGINALDATE` freeform | `ORIGINALDATE` | `WM/OriginalReleaseYear` | — |

YEAR, DATE, RELEASEDATE, and ORIGINALDATE are independent. `BasicMetadata.year` is complete stored text, not a four-character projection. MP4 `©day` is the YEAR slot; a release date lives in the `RELEASEDATE` freeform, never `©day`. Changing or clearing one date field never rewrites another. `MetadataValidationError.conflictingMP4Date` remains only for source compatibility and is not thrown by current writers.

INFO-only WAV reports no ID3v2 tag. WAV reads Basic YEAR from RIFF INFO `ICRD` when ID3v2 provides no year. ID3v1-only MPEG and TrueAudio read Basic YEAR from ID3v1, while a non-empty ID3v2 tag remains authoritative and suppresses secondary APEv2/ID3v1 fallback. ASF structured `properties` reject `YEAR` and `DATE` before mutation; use typed date fields or exact `asfAttributes` for `WM/Year` and `DATE`. The ambiguous typed `.date` YEAR alias has been removed; use `.year` or `.standaloneDate` explicitly. Existing ID3v2.3 tags are read-only for all independent date writes: typed patches reject on the staged copy before native mutation, and a Basic replacement rejects when a date value changes. Read `StructuredMetadata.id3v2MajorVersion` before presenting date editability for a concrete file; an extension-level ID3v2 capability may reflect the verified v2.4 codec. RIFF INFO has no native DATE key. WAV writes `.standaloneDate` through its ID3v2 surface and does not store it in INFO; AIFF/AIFF-C write through ID3v2 and have no INFO surface.

### Advisory

`ExplicitAdvisory` has four semantic states: absent (`unspecified`), present `0` (not explicit), present `1` (explicit), and present `2` (clean). Zero is a present value, not absence. MP4 uses native `rtng`; ID3 and generic text surfaces use `ITUNESADVISORY`. Unknown existing codes (for example MP4 `4`) are retained as `explicitAdvisoryRawValue` with `.unspecified` semantics; they are not recoded as explicit. The Boolean `explicitContent` projection is lossy and is not an instruction to rewrite an unknown source.

### Multi-value fields

`BasicMetadata` scalar text fields are display projections. ID3 generally joins values with `", "`; MP4 artist/genre and generic/Xiph projections use `"; "`, while some native MP4 fields and freeforms use `", "`. Use raw or structured metadata when arrays are authoritative. `RawPropertyEntry.values` and structured collection entries retain cardinality.

## Structured write surfaces

The capability level is not enough to know which structured collections a format accepts. The bridge dispatches by format:

| Format family | Properties | ID3v2 frames | MP4 atoms | ASF attributes | Lyrics/comments | Artwork |
| --- | --- | --- | --- | --- | --- | --- |
| MPEG/ID3, raw AAC | Yes | Yes (ID3 types) | — | — | Yes | Yes |
| MP4 | Yes | — | Yes | — | Rejected before staging; typed `.comment`/`.lyrics` patches use `©cmt`/`©lyr` | Yes (`covr`) |
| WAV, AIFF/AIFF-C | Yes | Yes | — | — | Yes | Yes |
| TrueAudio | Yes | Yes | — | — | Yes | Yes |
| ASF/WMA | Yes | — | — | Yes | — | Yes |
| FLAC, Ogg Vorbis/Opus/FLAC/Speex | Yes | — | — | — | Structured `comments`/`lyrics` are rejected | Yes (complex pictures) |
| APE, WavPack, Musepack | Yes | — | — | — | Structured `comments`/`lyrics` are rejected | One front image |
| DSF, DSDIFF | Yes | Yes (upserts) | — | — | Rejected | Yes (ID3 picture path) |
| Shorten, MOD, S3M, IT, XM | Read-only or PropertyMap-only; no structured collections beyond the fallback delta | — | — | — | — | — |

For DSD, the descriptor reports `container` structured write support: native ID3 frame upserts, PropertyMap deltas and artwork are supported. Comment/lyric collection replacement remains unsupported. On MP4, a non-empty structured `comments` or `lyrics` array is rejected before staging with `unsupportedWritePolicy`; the same applies to the matching replace-collection requests. This does not limit the typed `.comment` and `.lyrics` fields, which use the native `©cmt` and `©lyr` atoms.

## Format-specific limitations

### ID3v2 and mixed tag surfaces

- `APIC`, `COMM`, and `USLT` are not exposed as editable entries in `id3v2Frames`. Use the dedicated artwork, comments, and lyrics collections.
- Typed Patch edits to `.comment` and `.lyrics` own the complete represented scalar collection, including qualified descriptions and languages. Raw patches remain key-specific.
- Creating the first preferred ID3v2 tag on an ID3v1-only or APEv2-only MPEG file, or an ID3v1-only TrueAudio file, promotes the visible legacy fields before saving. Secondary on-disk tags remain intact.
- An existing primary ID3v2.2 tag rejects ordinary writes; `eraseAllMetadataWithVerification` is the supported removal path. An existing ID3v2.3 tag on TrueAudio also rejects ordinary writes because the pinned writer cannot save it without upgrading.
- On MPEG audio and raw AAC (`ID3v2 > APEv2 > ID3v1`) and TrueAudio (`ID3v2 > ID3v1`), a non-empty ID3v2 tag is authoritative over secondary APEv2 and ID3v1 tags. Removing the last remaining ID3v2 field while a non-empty secondary tag exists rejects before staging/commit rather than silently exposing or stripping the secondary tag; keep at least one ID3v2 field or call `eraseAllMetadataWithVerification`.
- A mixed TrueAudio file with unmodeled APEv2 fields rejects before commit because the pinned handler cannot reconcile both surfaces. Encoder-only APEv2 provenance is preserved. Reconcile the secondary tag with an APE-aware tool before editing.
- Opaque/unknown ID3 frames are inspection-only. Omit them from structured writes; omitted frames remain on disk.

### MP4

- `MetadataSnapshot.editableMP4Fields` exposes the 15 writable non-PropertyMap native atoms: Album/Artist/Catalog/Genre/Composer/Storefront IDs, media type, purchase date, account, HD video, store description, advisory, director, publisher and conductor. `applyMP4MetadataEditorPatch` edits those atoms and an optional exact raw delta in one version-guarded transaction.
- Untouched `ilst` atoms are replayed byte-for-byte in original relative order, including duplicate same-key occurrences, case-colliding freeforms, binary/non-UTF-8 `data` payloads, non-zero locales and mixed UTF-16BE sequences. A save rejects before commit when an atom cannot be preserved, an explicit write or deletion targets an unparsed atom, an empty `stringList` shell would be emitted, or a PropertyMap edit is ambiguous over multiple physical freeforms.
- Raw PropertyMap APIs accept prefixless TagLib keys, not native `----:` atom identifiers. Use `StructuredMetadata.mp4Atoms` for exact, case-sensitive freeform keys. This restriction is enforced at every raw entry point, including merge and replace.
- Raw and structured `properties` writes reject non-canonical native-atom alias keys (such as `ITUNESGAPLESS`, `SHOWMOVEMENT`, `YEAR`, `TRACK` or `DISC`) unless a freeform with that exact description already exists. Non-shadowed freeforms are reconciled by TagLib's projected key so separate visible keys do not cross-delete or cross-overwrite.
- Native `trkn`/`disk` are authoritative. Recognized number aliases and private provenance are cleaned up when the corresponding pair changes through typed, Basic or `numberText` facade edits; unrelated edits and low-level bridge/raw/structured writes preserve them. Movement Number/Count use independent `©mvi`/`©mvc` atoms and are bounded to `0...32767`; track/disc components accept the unsigned 16-bit maximum `65535`. A zero is a native retained-total component and a submitted zero is removal intent for that component.
- Content Group (`©grp`), Grouping (`----:com.apple.iTunes:GROUPING`) and Work (`©wrk`) are independent; a missing Content Group does not fall back to Grouping. Encoded By (`©enc`) and Encoder Settings (`©too`) are independent native owners.
- Typed `.comment` and `.lyrics` patches use the ordinary `©cmt` and `©lyr` atoms; they are not routed through the ID3 qualified-comment path. Structured `comments`/`lyrics` collections remain a separate, unsupported surface on MP4.
- Unedited native date items are retained exactly through PropertyMap replay. A scalar engine `DATE` projection does not authorize creating, changing, or removing an independent `©day`, `DATE`, `RELEASEDATE`, or `ORIGINALDATE` owner.
- `.year` writes `©day` (YEAR); `.standaloneDate` and `.releaseDate` use their freeform extensions. The typed `.date` alias is removed; the old serialized `date` key is rejected rather than reinterpreted.
- Native advisory is `rtng`; recognized freeform aliases (`ITUNESADVISORY`, `ADVISORY`, `EXPLICITCONTENT`, `EXPLICIT`) are removed when the advisory changes. `BasicMetadata` replacement is diff-based, so an unchanged advisory preserves its native code and aliases; an explicit advisory change retires them.
- `covr` is returned both as an artwork entry and as a `coverArtList` MP4 atom. Use the artwork collection to replace it; `coverArtList` is inspection-only for direct atom writes.
- Structured atom writing supports `stringList`, `bool`, `int`, `uint`, `byte`, `longLong`, and `intPair`. Other item types are rejected by structured-payload validation; they are inspection-only and must be omitted.
- The `rate` atom is readable and preserved, but `.rate` has no preferred typed write target because no verified native rating type and scale are registered.

### WAV, AIFF, and RIFF INFO

- Basic and typed Patch WAV writes target ID3v2 and leave RIFF INFO untouched. Structured WAV writes use the `riffPolicy`: `.preserveInfo` (default) keeps INFO, `.id3v2Only` removes it after writing ID3v2, and `.syncBasicFieldsToInfo` is reserved and rejects before staging.
- Raw PropertyMap edits on WAV follow key ownership: existing INFO keys update INFO, ID3v2 keys update ID3v2, and new keys go to ID3v2. An existing INFO owner is single-valued; a raw multi-value request for that key rejects before mutation and leaves the bytes and owner unchanged.
- Basic and typed WAV deletions reject before staging whenever RIFF INFO currently supplies that field (including `title`/`INAM`, `artist`/`IART`, `album`/`IPRD`, `genre`/`IGNR`, `comment`/`ICMT`, `copyright`/`ICOP`, `composer`/`IMUS`, `track`/`IPRT`, and `year`/`ICRD`), leaving original file bytes untouched. The track-number text convenience API also rejects an explicit empty track value when INFO supplies IPRT, including with readback verification disabled. Deletions succeed when RIFF INFO does not supply the field; use a raw or structured property edit/removal to modify or clear INFO owners explicitly.
- AIFF/AIFF-C structured writes use ID3v2. They have no RIFF INFO surface and do not advertise `riffInfo`; `.id3v2Only` has no additional effect there, and `.syncBasicFieldsToInfo` still rejects as unsupported.
- `RIFFMetadataWritePolicy` is ignored by formats other than WAV and AIFF/AIFF-C. Passing `.syncBasicFieldsToInfo` to MP4, ASF, or Xiph does not throw, but it also does not synchronize anything.
- AIFF/AIFF-C have a generated PCM fixture and focused tests, but the family label remains `upstreamSupported`.

### ASF text values

ASF Content Description stores one value each for Title, Author, Description, and Copyright. Mapped repeatable attributes and Typed custom fields can store arrays with duplicates in request order when the layout permits it. The object placement rules of the pinned writer can make some mixed-size arrays unrepresentable. Raw PropertyMap arrays require a mapped key. Structured `asfAttributes` address the native attributes with their own type, language, and stream.

### Native FLAC and APE-family tags

- A non-empty FLAC XiphComment is authoritative. With no non-empty XiphComment, FLAC falls back to ID3v2 and then ID3v1. Xiph writes preserve both secondary ID3 tags byte for byte.
- Native FLAC and Ogg FLAC may declare an unknown STREAMINFO sample count; when `STREAMINFO`, complete audio frames (header CRC-8, subframe coding/residuals, byte-alignment zero padding, block-size bounds, frame CRC-16) and Ogg page/granule continuity (standalone BOS identification page, page CRC-32, sequence, serial, packet continuation, granule progression) validate, they read and edit with `BasicMetadata.duration` recovered from verified samples instead of zero, while invalid or missing audio fails closed and edits preserve STREAMINFO and encoded frames.
- Non-empty APEv2 is authoritative on Monkey’s Audio, WavPack and Musepack. ID3v1 supplies the legacy projection when APEv2 is absent or empty. Ordinary APEv2 writes preserve the ID3v1 footer byte for byte.
- When ID3v1 supplies the visible metadata on native FLAC or an APE-family file, its year is exposed as `YEAR` and carried forward into the first preferred text tag during a delta. The independent native `DATE` key retains its own value and identity.
- Clearing the last primary item while a non-empty secondary tag remains fails with `unsupportedWritePolicy`. Exact removals, including known custom, number-text, and APE cover clears, reject before staging when the complete request leaves no primary item. Other cases retain the bridge’s atomic save guard. A FLAC picture block is independent of the Xiph text tag. Use explicit erase when both tag surfaces should be cleared.

### APE-family (APE, WavPack, Musepack)

- Typed and Structured writes accept a single front cover, with an optional UTF-8 description. A missing or empty description is stored as an empty description and reads back as absent in Swift. Unrelated edits preserve both front and back artwork. Explicit collection replacement or clearing owns both roles. The Low-Level Basic writer still replaces the primary image and preserves the back cover.
- APE items are surfaced through PropertyMap; there is no separate item-level structured mutation API.
- Unchanged native `Date`/`Year` spelling is preserved through number, Basic, and raw delta replay.
- Structured writes reject frames, MP4 atoms, ASF attributes, lyrics, and comments; only PropertyMap values and artwork are supported.

### ASF/WMA

- Structured attributes preserve name, type, language, and stream identity.
- Semantic custom fields use native Unicode attributes because TagLib's ASF PropertyMap cannot represent arbitrary attributes. A set, replace, or remove reconciles only the edited field's case aliases; unchanged attributes, Content Description fields, and the packet tail remain intact.
- Common ASF fields duplicated as custom attributes are treated as semantic aliases and cleared only when the corresponding common field changes. Unrelated attributes such as `PUBLISHER` are preserved.
- `int` projects WORD and DWORD. An update retains an existing unambiguous native width; a new attribute uses DWORD. A WORD overflow or an ambiguous same-identity WORD/DWORD update rejects.
- GUID attributes are inspection-only with the pinned encoder. Omit them from write payloads to preserve them; they are never silently encoded as binary.
- ASF structured attributes are upserts, not replace-all collections, and have no individual deletion operation. Verified full erase clears the complete native attribute and picture map.
- Normalized number writers persist totals inside `WM/TrackNumber` and `WM/PartOfSet` text pairs.
- A total-only ASF number pair (`number = 0`, `total > 0`) is unsupported and rejects before staging; remove both components to clear it.

### DSD (DSF, DSDIFF)

- Structured reads expose native ID3v2 frames, comments, lyrics, artwork, and opaque frames.
- Structured writes accept native ID3 frame upserts, PropertyMap deltas and artwork. Whole native frame collection replacement and comment/lyric collection replacement are unsupported.
- A Basic edit that would require replaying existing DSD comments or lyrics rejects safely rather than normalizing them. Use a raw delta for an unrelated field.
- DSDIFF tests cover uncompressed DSD; DST-compressed DSDIFF is not verified.

### Tracker modules

- MOD is read-only. S3M and IT are experimental: readable fields are `title`, `comment`, and `trackerName`; writable fields are `title` and `comment` only. XM is fixture-covered and additionally allows `trackerName` writes. Verified erase blanks tracker titles and comments, including an IT song message, and clears the writable XM tracker name. Empty native slots and the format-derived S3M or IT tracker name are reported as structural residuals.
- `BasicMetadata` has no `trackerName` property; use `MetadataPatch(fields: [.trackerName: ...])` or structured properties where the capability allows it.
- Fixed-width storage can normalize text; no artwork path exists.
- These labels are not runtime proof for arbitrary tracker files.

### Audio properties

`BasicMetadata` reports duration, bitrate, sample rate, channels, bit depth, and format from TagLib's available properties. Zero or an empty value means the parser did not expose it. Bit depth is a declared/available sample width, not evidence that a codec is lossless; this is especially important for compressed ASF audio. Ogg FLAC, APE, WavPack, and ASF project available bits-per-sample where TagLib exposes them.

### Source-only or unverified families

Speex, Shorten, MOD, uncommon aliases, minimum-OS runtime, device runtime, and x86_64 runtime lack runtime verification in this repository. Focused S3M and IT comment tests cover the committed silent modules. Do not present their configured labels as tested behavior. Shorten and MOD are additionally read-only.

## Audio-content identity availability

`MetadataAudioContentIdentity` supports verified layouts in FLAC (including ID3v2-prefixed files), MPEG audio, MP4 AAC/ALAC, Ogg Vorbis/Opus, and single-data-chunk RIFF WAVE / AIFF / AIFF-C. See [Audio-content continuity](../explanation/AUDIO_CONTENT_CONTINUITY.md) for layout requirements and exclusions.

## Fixtures and independent evidence

Fixture provenance, hashes, and licensing are in [Tests/TagLibAudioMetadataTests/Audio/README.md](../../Tests/TagLibAudioMetadataTests/Audio/README.md). Highlights:

- Generated PCM tones cover AAC, FLAC, M4A (AAC and ALAC), MP3, Ogg Vorbis, Opus, WAV, ASF/WMA, TrueAudio, WavPack, XM, and AIFF.
- Pinned upstream files cover DSF, DSDIFF, APE, Musepack, and Ogg FLAC.
- `info-only.wav` protects RIFF INFO visibility after ID3v2 creation.
- `clean-room.aiff` is generated PCM with one `COMM` and one `SSND` chunk.
- Independent oracles include bounded RIFF INFO, ID3v2, MP4 atom, APEv2, Ogg comment/packet, FLAC metadata-block, and ASF parsers, plus independent MP4/FLAC/ID3 lifecycle matrices. Fixture acquisition and historical verification campaigns used FFprobe/FFmpeg; those tools are not invoked by the current test suite. See [Testing](../operations/TESTING.md), [Mapping test acceptance](../operations/MAPPING_TEST_STRATEGY.md), and the historical verification records.

Fixture coverage is finite. It does not establish universal codec conformance, every metadata variant, or every platform runtime.

## Related references

- [Field reference](FIELDS.md) — semantic keys and exact native targets.
- [Field-level write validation](WRITE_VALIDATION.md) — accepted input and rejection rules for every key and format.
- [Mapping contract](MAPPING_SPEC.md) — native mapping policy and generated matrix.
- [Capabilities guide](../guide/CAPABILITIES.md) — querying support from application code.
- [Write semantics](../explanation/PRESERVATION.md) — preservation and verification.
- [Mapping test acceptance](../operations/MAPPING_TEST_STRATEGY.md) — lifecycle evidence and gate limits.
