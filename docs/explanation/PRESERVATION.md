# Write semantics and metadata preservation

This document is the canonical contract for what the package promises to preserve, what it verifies, and where those promises end. It sits behind the API examples in the [writing guide](../guide/WRITING.md). The source code is authoritative.

## Semantic preservation, not byte-for-byte archiving

The package edits metadata through TagLib and commits a sibling staging copy with an atomic rename. It does not serialize the whole audio file from a Swift model.

- Audio payload bytes are not intentionally changed by metadata writes. Tests compare encoded audio regions or independent packet/byte oracles for representative formats.
- Known metadata that the API does not explicitly change is preserved where the format and TagLib representation allow it. On MP4, the bridge captures and replays untouched `ilst` atoms byte-for-byte in original order and fails closed when it cannot; see [MP4 ilst byte preservation](#mp4-ilst-byte-preservation). Other containers may rebuild the native tag.
- Unknown or opaque native structures are often represented only by a display/type summary. If they are not edited, they normally remain on disk because TagLib saves the native tag. Rebuilding a native tag from a snapshot alone is not guaranteed to reproduce opaque bytes. On MP4, an atom that cannot be replayed byte-for-byte causes the save to reject.
- A `MetadataSnapshot` is a comprehensive semantic snapshot, not a lossless native archive.
- Whole-map raw replacement deliberately owns the visible `PropertyMap` and is not a native archive.

## Model layers and fidelity

| Layer | Types | Fidelity | Best use |
| --- | --- | --- | --- |
| Comprehensive snapshot | `MetadataSnapshot` | Basic + raw `PropertyMap` + structured projections from one extraction call. Still semantic, not byte-exact. | Editors that need all views and omission-safe patches. |
| Basic | `BasicMetadata`, `BasicMetadataSnapshot` | Normalized common-field projection. Multi-value scalars are display strings. | Library views and ordinary tag editing. |
| Raw | `RawMetadataDump`, `RawMetadataPatch` | Exact visible `PropertyMap` keys, value arrays, and raw ID3 frame summaries where exposed. Opaque native data may be summarized. | Power-user key/value editors and exact deltas. |
| Structured | `StructuredMetadata` | Container-aware frames, atoms, attributes, artwork, comments, lyrics, and observed primary ID3 version. Unsupported records are summarized or omitted. | Frame/atom-level editors. |

`BasicMetadata` cannot represent every frame, atom, attribute, comment, lyric, or artwork record. Its scalar multi-value fields are display strings; do not split them to reconstruct arrays. ID3 generally joins values with `", "`; MP4 artist/genre and generic/Xiph projections use `"; "`, while some native MP4 fields/freeforms use `", "`. Repeated ASF Unicode custom attributes use `"; "` for the Basic/Low-Level scalar display; Structured retains each language/stream-bearing attribute. ASF ReplayGain peaks read their native attributes before any raw fallback.

## Omission, removal, and empty values

The high-level patch APIs distinguish **unchanged**, **set**, and **removed**:

- A field absent from `MetadataPatch` is unchanged.
- `MetadataPatchValue.remove` removes the field.
- Empty text, empty arrays, and arrays containing empty elements are validation errors, not deletion aliases.
- `MetadataArtworkPatch.unchanged` leaves artwork alone; `.replace` replaces the top-level artwork collection; `.removeAll` removes it. `.replace([])` also removes everything.
- `MetadataNumberTextPatch` treats `nil` as unchanged, a nonempty string as set, and an empty string as remove for that pair.
- `explicitAdvisory = nil` is unchanged; `.unspecified` removes the representation; `.notExplicit`, `.clean`, and `.explicit` store the corresponding state.

An empty `MetadataPatch` or `RawMetadataPatch` is a no-op. It returns without staging, without checking `expectedVersion`, and without evaluating an audio guard. Validate that a patch has content before treating a guarded call as a continuity check. `applyMP4MetadataEditorPatch` is the exception: an empty editor patch still checks `expectedVersion`, the optional audio identity and file readability before returning.

`BasicMetadata` is a full projection, not a patch:

- `replaceBasicMetadata` has replacement semantics for fields the Basic replacement path actually writes. Empty strings and zero numeric values clear those fields where the container allows it. Exception (F-05): an already-zero total left unchanged in the Basic model is not an explicit clear; automatic recovery may still resolve eligible private evidence. Force zero or removal with `MetadataPatch.numberText`/`writeTrackNumberText`, typed `.remove`, or a normalization plan.
- `updateBasicMetadata(at:_:)` reads a focused Basic snapshot, applies the closure, and passes the captured version to the replacement.
- Removing a key from `BasicMetadata.customFields` does not request deletion. Use `MetadataPatch(customFields: [key: .remove])` or a raw API. An explicitly supplied empty custom value clears that entry.
- MP4-exclusive changes in Basic use the same typed native targets and capability rules as a patch. Unsupported changes fail rather than being silently ignored.

## Basic preservation rules

Basic replacement compares the requested normalized model with a versioned full snapshot and sends only differences through the same native planner and verification as `MetadataPatch`. It no longer reconstructs every field through the low-level Basic writer or replays read models as preservation payloads.

Unchanged native arrays, malformed existing dates, duplicate values, whitespace, qualified comments/lyrics, aliases and absent owners remain outside the requested delta. Basic does not split display strings to guess arrays. Explicitly changed custom arrays use `customFieldValues`; omitted custom dictionary keys remain unchanged. A changed `artworkData` replaces the entire embedded artwork collection with the single supplied image; nil clears all artwork; unchanged data/MIME preserves the existing collection, including additional images. MP4-exclusive fields use the same typed targets and capability rules, including rejecting `.rate` changes. An unchanged unknown advisory remains native provenance rather than an implicit removal request.

The captured version binds the diff to the eventual staged mutation. ID3v2.3 Basic updates reject actual date differences, while unrelated edits use typed deltas. Literal TYER/TDAT/TORY owners are read independently of TagLib's synthetic TDRC. A single legal trailing NUL on Latin-1 or UTF-16 date text is treated as the ID3v2.3 text terminator, not an empty date value; date signatures compare after that normalization, so an unrelated save that drops the terminator is not a protected date change. Nonstandard v2.3 UTF-8 (encoding 3) date text is decoded on read and survives unrelated writes when TagLib can retain the values. Date frames carrying status, format, or grouping flags are readable but reject facade writes before staging because TagLib cannot retain those frame headers. The native reader handles v2.3 extended headers, experimental flags and whole-tag unsynchronization. Compressed/encrypted date-frame payloads without a verified decoder fail explicitly rather than manufacturing a date. Full low-level Basic bridge replacement of existing v2.3 tags is rejected: callers use version-checked Basic updates, typed deltas or non-date structured edits on preservable layouts. Structured date edits reject before staging. Public direct raw, structured and number bridge mutations of concrete v2.3 tags reject with code `9290`; full-model replacement rejects with `9261`. Explicit wipe remains intentional removal.

Editing or adding a schema-known name through `BasicMetadata.customFields` is rejected; use the typed field or a raw/structured API. Existing native custom attributes whose names overlap the schema may be carried through unchanged when their value is unchanged. The current validation does not reject the package-reserved hidden formatting names in custom data; do not use those names.

`BasicMetadata.format` reports the parser's codec/format name; it is not a conformance claim. For example, an ALAC `.m4a` is reported as ALAC where the reader exposes that codec. `publisher` maps to the native MP4 `©pub` atom and ID3 `TPUB`.

### Basic replacement and dates

`replaceBasicMetadata` applies replacement semantics to modeled fields and verifies them. It preserves untouched multi-value arrays through exact native writes and never replays the whole engine `PropertyMap`, because that projection merges independent YEAR/DATE frames.

There is no Year/date reconciliation:

- changing `BasicMetadata.year` writes only YEAR;
- changing `BasicMetadata.date` writes only the independent standalone DATE slot;
- changing `BasicMetadata.releaseDate` writes only RELEASEDATE;
- changing `BasicMetadata.originalReleaseDate` writes only ORIGINALDATE;
- typed `.year` and `.standaloneDate` are distinct; the ambiguous typed `.date` YEAR alias has been removed;
- clearing one field never clears another;
- `YEAR=2004` and `RELEASEDATE=2017-06-09` are valid simultaneously;
- complete YEAR text such as `2021-07-15` round-trips without truncation.

`replaceBasicMetadata` and `updateBasicMetadata` validate an explicitly changed YEAR with the frozen Basic-specific `isRepresentableYearText` prefix filter (four digits plus `-`, `/` or `.`), not a calendar grammar, and throw `MetadataValidationError.invalidYearText` for new text outside that policy such as `"Spring 2021"` or `"2021x"`. An unchanged existing YEAR, including malformed text or a multi-value projection, is preserved without revalidation. All four untouched date owners retain native arrays, duplicates, whitespace and absence; no scalar Basic projection authorizes collapsing them. Native readback verifies this preservation before commit. The typed `applyMetadataPatch(.year:)` path does not run that Basic-specific validator; container/bridge validation still applies.

`replaceBasicMetadata` binds its preservation read to a file version even when the caller supplies no version. `updateBasicMetadata` additionally retains the caller-edit snapshot version. Neither performs cross-field intent resolution. On MP4, unchanged modeled native atoms and their compatibility aliases are replayed exactly; only explicitly edited owners retire their own aliases. Track/disc pairs retain their independent component rules and bounds.

**Concrete ID3v2.3 tags are read-only for independent date changes.** A Basic replacement compares the four date values with the current snapshot and rejects with `unsupportedFieldForFormat` when one changes; an unrelated Basic edit preserves the existing dates. A typed date patch rejects before mutation when the observed `StructuredMetadata.id3v2MajorVersion` is `3`, even if the requested value equals the current value. Inspect that evidence before offering date editing for a concrete file; an extension-level ID3v2 capability may reflect the verified v2.4 codec.

## Typed patch rules

`applyMetadataPatch` validates before staging:

- Field/value kinds are checked against `MetadataFieldRegistry`.
- Track/disc components and totals accept `0...Int32.max` at the schema layer, with native MP4 pairs further constrained to `0...65535`. A zero component is explicit removal; an omitted component preserves the current value.
- Movement numbering and BPM accept `0...Int32.max` at the schema layer. MP4 movement is further constrained to `0...32767`, and MP4 `tmpo` uses the same signed 16-bit ceiling, so typed and Basic BPM edits reject `32768` and above with `integerOutOfRange` before staging.
- Store IDs and TV episode/season numbers use their declared non-negative native widths. MP4 `plID`/`cnID` are eight-byte signed type-21 atoms; MP4 `atID`/`geID`/`cmID`/`sfID`/`tves`/`tvsn` are four-byte signed type-21 atoms and are capped at `Int32.max`. The MP4 media-kind byte remains `0...255`; external signed interpretation above 127 is a recorded limitation, not a claimed interoperability guarantee.
- `.artwork`, `.custom`, and `.explicitContent` must use their dedicated patch properties.
- Role-qualified fields such as `.performer`, `.involvedPeople`, and `.musicianCredits` are rejected; use `RawMetadataPatch` or `StructuredMetadata`.
- Known keys, aliases, case variants, and typed/custom collisions are rejected in `customFields`.
- A patch may combine `numberText` and typed track/disc fields only across different pairs; both representations for one pair are rejected.
- Empty text and value arrays are rejected after trimming.
- A capability with an explicit writable-field allowlist is checked before staging. Raw APIs are not restricted by that high-level preflight.
- Concrete ID3v2.3 date fields are rejected before staging, regardless of the requested value.

Applied changes use exact native targets: MP4 atoms/freeforms, ID3 text/user-text/versioned frames, or native Xiph/APE text keys. The bridge does not rebuild omitted Swift fields into a replacement map. Number pairs, advisory values, and artwork use container-aware paths.

Comment and lyric routing depends on the container. On ID3-backed formats, typed `.comment`/`.lyrics` edits own the qualified `COMM`/`USLT` collections, including their languages and descriptions. On MP4, typed `.comment`/`.lyrics` edits address the ordinary `©cmt`/`©lyr` atoms instead of entering the PropertyMap path. The structured `comments` and `lyrics` collections are a separate surface; MP4 still does not write them.

### Number pairs and native bounds

- ID3-backed formats use combined `TRCK`/`TPOS`; movement number/count uses `MVIN`. MP4 uses native `trkn`/`disk`; movement number/count uses independent `©mvi`/`©mvc` atoms. Xiph uses `TRACKNUMBER`/`TRACKTOTAL`; APE uses `TRACK`/`TRACKTOTAL`; ASF uses native text pairs.
- Positive native components remain authoritative even when legacy values disagree. An ordinary edit resolves an explicit component first, then the valid canonical native sibling, then a sole unambiguous legacy candidate; a missing or unreadable component with opaque or conflicting private evidence is `.ambiguous`/`.invalid`, and the edit rejects rather than guessing. Native Xiph/APE keys and ASF attributes are classified as native. Untouched groups are not resolved or cleaned. Explicit normalization remains available for headless resolution.
- Removing a number retains its total through MP4 `0/total`, ID3 `/total`, or separate Xiph/APE keys. ASF rejects a number-zero-plus-total pair without a verified codec. Bounds are checked before mutation. Normalization plans are immutable and permanently bound to their captured version.
- Presence is intent: `5/0`, or a slash followed by an empty total, stores an explicit zero and never recovers the old total. Only an omitted total resolves from the canonical sibling or unambiguous legacy evidence. This holds through the facade, direct bridge, MP4 native and PropertyMap paths and for package-written ID3 text.
- An unrelated Basic edit preserves orphan totals and both private namespaces. It does not canonicalize a pair merely because the file was loaded.
- Private `AUDIOMATOR_*_TEXT` and `TAGLIBAUDIOMETADATA_*_TEXT` atoms are not created or renamed by default write surfaces, including formatted-number convenience APIs. Normal typed/Basic component edits and `MetadataPatch.numberText` automatically retire recognized provenance of the edited group in the same transaction, after resolving the requested after-values. Untouched groups remain exact. Canonical values are authoritative; absent values may recover from unambiguous legacy candidates. A component whose untouched evidence is opaque or ambiguous rejects with `ambiguousNumberRecovery` until the caller supplies it; a genuinely absent component resolves to zero. Explicit normalization APIs remain available to headless maintenance callers but are not a required UI step.
- MP4 track/disc components are stored as unsigned 16-bit values through 65535. The pinned engine's signed `IntPair` projection is normalized at Basic, number-text, structured and retention read surfaces; external tools may still decode the high half as signed. MP4 movement has a separate `0...32767` range.
- A semantic movement patch changes only the requested component. Basic and low-level pair writes intentionally own both movement components. Values outside the MP4 range reject before staging instead of clamping or creating freeform duplicates.
- MP4 advisory uses `rtng`; recognized freeform aliases are removed when the advisory is explicitly changed. Basic replacement is diff-based, so an unchanged advisory preserves its native code and recognized freeform aliases; an explicit advisory change retires those aliases.
- Text-backed Booleans encode false as `"0"`; `.remove` makes the field absent. MP4 Boolean atoms distinguish present `0` from absence.

### Dates

- `.year` owns the YEAR slot.
- `.standaloneDate` owns the independent DATE slot.
- `.releaseDate` owns RELEASEDATE.
- `.originalReleaseDate` owns ORIGINALDATE.
- MP4 YEAR is `©day`; RELEASEDATE and DATE are freeforms. ID3v2.4 uses the verified frames and user-text codec; existing ID3v2.3 date targets are read-only. An INFO-only WAV reports no ID3v2 tag and reads Basic YEAR from RIFF INFO `ICRD`; an ID3v1-only MPEG reads Basic YEAR from ID3v1. ID3v2 YEAR wins when present in WAV and MPEG; an ID3v2 tag that supplies no year does not suppress WAV's RIFF INFO `ICRD` fallback.
- No field is synthesized from another, and no year-equality validation or cross-field clearing occurs.

## Raw map rules

`RawMetadataPatch` is a delta over the visible TagLib `PropertyMap`:

- Keys omitted from both `valuesToSet` and `removingKeys` are unchanged.
- Array boundaries, duplicate values, empty strings, and whitespace are significant.
- An empty array is invalid; use `removingKeys`.
- Keys are normalized to uppercase. Keys with surrounding whitespace, NULs, or conflicts after normalization are rejected.
- Native MP4 `----:` atom keys are rejected; use `StructuredMetadata.mp4Atoms`.
- On MP4, non-canonical native-atom alias keys (for example `ITUNESGAPLESS`, `SHOWMOVEMENT`, `ITUNESOWNER`, `TVSHOWSORT`, `YEAR`, `TRACK` or `DISC`) are rejected unless a freeform with that exact description already exists. This prevents duplicate freeform synthesis.
- MP4 freeform reconciliation uses TagLib's projected `PropertyMap` key, not case folding. Distinct visible keys remain separate, and an edit or removal that matches more than one physical freeform rejects before mutation.
- Hidden internal formatting keys are rejected by `RawMetadataPatch`. Do not use package-reserved keys.
- Verification compares the complete visible `PropertyMap` before commit. This catches omission and exact-value mismatches but is not an oracle for opaque native data that TagLib does not expose.

The whole-map compatibility writers have two modes:

- `.replace` replaces the visible `PropertyMap` with the supplied keys. It cannot reconstruct native fields that are not visible through `properties()`. WAV INFO is a separate surface: omitted INFO keys can survive the ID3v2 replacement and cause verification to fail. Use a structured `.id3v2Only` write or an explicit deletion of both surfaces when INFO removal is intended. Use `.replace` only when the caller deliberately owns the complete visible map. When a submitted array exactly equals the current visible array, the writer retains its literal elements instead of re-encoding them through the scalar normalizer; new or changed arrays receive normal trimming. YEAR and DATE remain separate verification keys, so a whole-map replacement cannot silently merge their arrays.
- `.merge` applies a delta, preserves omitted visible keys, hidden MP4 freeform atoms, and WAV INFO, and removes a key when the supplied value or array is empty. Values and elements are trimmed and empty elements are dropped; array boundaries otherwise remain.

Prefer `RawMetadataPatch` for preservation-oriented partial edits. It preserves exact value strings within the limits of the native container and requires explicit removals.

## Structured rules

`writeStructuredMetadataWithVerification` edits only the top-level collections present in the payload, except where a collection is explicitly named for replacement.

- With `includeProperties == true`, supplied properties are a **delta**. Omitted keys and native structures are preserved. An empty `values` array removes that key. On Xiph and APE, `YEAR` and `DATE` follow the same delta: setting or removing one date applies only to that owner, while an omitted date retains its exact native value, array and unrelated tags. On ASF, structured `properties` requests for `YEAR` or `DATE` reject before mutation because TagLib's ASF PropertyMap drops `YEAR` and maps `DATE` to `WM/Year`; use typed date fields or exact `asfAttributes` instead.
- With `includeProperties == false`, a non-empty `properties` array is rejected by the Swift facade.
- `artwork` uses replace-all semantics when non-empty. Empty arrays are omitted by default; include the collection in `replacingCollections` to remove its final entries.
- `lyrics` and `comments` use replace-all semantics on ID3-backed formats and TrueAudio. MP4 and ASF reject structured `comments`/`lyrics` before staging; APE-family and FLAC/Ogg also reject them. Use the typed `.comment`/`.lyrics` fields or native atoms for MP4 comments/lyrics, and an ID3-capable API for the others.
- Opaque ID3 frames returned with `type == "unknown"` are inspection-only. Omit them from writes; omitted frames remain on disk. Supplying one throws `MetadataValidationError.unsupportedID3v2FrameType`.
- ID3 writable frame types are `text`, `versionedText`, `userText`, `url`, `ufid`, `chapter`, `tableOfContents`, and `podcast`. `versionedText` requires the version-specific `v23ID`/`v24ID` or description fields; `APIC`, `COMM`, and `USLT` belong in the dedicated collections.
- An ID3 `text` or `userText` entry with both empty `values` and empty `value` removes that frame identity. Verification checks absence and preserves unrelated frames. URL/UFID frames have no individual structured removal operation; empty payloads reject instead of pretending to remove them.
- Structured ID3 frames are upserts by identity, not moves. For `text`, URL, `userText` and `UFID`, changing `frameID`, a `TXXX`/`WXXX` description, or a `UFID` owner creates the new identity and leaves the old frame on disk. Remove or replace the old identity using its original identity where supported, or use a raw/erase path; URL/UFID identity changes therefore retain both entries. `CHAP`/`CTOC` use the same upsert-by-element-ID path, while `versionedText` writes the submitted version-specific identities.
- `StructuredID3v2Frame.fields` carries only auxiliary keys that have no typed property. Reads exclude reserved/typed keys; writes merge non-reserved keys first and typed properties always win. ID3v2.3 `statusFlags`, `formatFlags` and `groupIdentifier` remain auxiliary. Leave `fields` empty unless adding an auxiliary key; a reserved key cannot override `id`, `type`, `value`, `values`, `description`, `url`, `owner`, or `data`.
- `StructuredArtwork.container` is informational. The writer selects the destination container from the file format; verification compares payload, MIME type, and applicable picture metadata. Picture type `0` (`Other`) is valid; an omitted type defaults to Front Cover (`3`).
- APE-family artwork writes support one front image. ID3v2, MP4, ASF, FLAC, and Xiph support the entries those containers can store.
- MP4 atom writing supports `stringList`, `bool`, `int`, `uint`, `byte`, `longLong`, and `intPair`. Other inspected item types are rejected by structured-payload validation; omit them. On MP4, untouched `ilst` atoms are byte-preserved, and a structured write or deletion that targets an unparsed atom rejects before mutation. With `includeProperties`, untouched visible `PropertyMap` keys are verified after the write.
- Structured text values are exact payload values, not display text. ID3 frame values and MP4 `stringList` entries retain order, duplicates, and surrounding whitespace; an empty array removes the item or frame identity where the type supports removal. The typed patch layer's trimming rules do not apply to structured values.
- ASF attributes are upserts by key, language, stream and native type. Repeated entries for one identity update distinct existing occurrences and append additional ones. Verification matches each supplied occurrence separately. GUID attributes are inspection-only. There is no individual structured deletion operation.
- DSF/DSDIFF accept native ID3 frame upserts, PropertyMap deltas and artwork through the structured writer. Whole native frame collection replacement and comment/lyric collection replacement remain unsupported. Unrelated Basic edits now use typed deltas and preserve existing DSD comment/lyric and opaque frames without replaying those collections; independent byte assertions cover this path.
- Mixed TrueAudio APEv2 metadata rejects before commit because the pinned handler cannot reconcile both surfaces.

### Content Group, encoder, and MP4 ownership

- `contentGroup` owns MP4 `©grp`; `grouping` owns `----:com.apple.iTunes:GROUPING`; `work` owns `©wrk` (with the registered `WORK` freeform as a read alias). They remain independent, and a missing `©grp` does not fall back to Grouping.
- A typed MP4 atom removal verifies absence of the exact write target and its registered removal aliases. Case-distinct items retain their original bytes and may still supply the Basic display. When present and nonblank, the exact canonical freeform takes precedence over its case-distinct siblings in Basic.
- ID3 uses `TIT1`, `GRP1`, and `TXXX:WORK`; Xiph/APE use `CONTENTGROUP`, `GROUPING`, and `WORK`. TagLib may project an edited owner through a different PropertyMap key; verification permits only that known projection and checks untouched native siblings. The Low-Level full-model writer applies the same `TIT1`/`GRP1` owners on MP3, WAV, AIFF, TTA, DSF and DSDIFF and removes the old `TXXX:CONTENTGROUP`/`TXXX:GROUPING` fallbacks.
- Encoded By and Encoder Settings are independent. `ENCODEDBY` maps to ID3 `TENC`, MP4 `©enc` and ASF `WM/EncodedBy`; `ENCODING` (with the `ENCODERSETTINGS` read alias) maps to `TSSE`, `©too` and `WM/EncodingSettings`. Neither is a fallback for the other.
- Basic verification covers standalone Date and Content Group, structured ID3 text removals, ASF Content Group projections and APE Album Artist/Remixer engine aliases.

### RIFF write policy

`RIFFMetadataWritePolicy` is meaningful for structured WAV writes. AIFF/AIFF-C have no RIFF INFO surface, so `.id3v2Only` has no additional effect there; `.syncBasicFieldsToInfo` still rejects because it is not implemented. For every other format the policy value is ignored; it does not synchronize Basic fields into RIFF INFO.

- `.preserveInfo` (default): write structured data and keep existing RIFF INFO.
- `.id3v2Only`: write structured ID3v2 data, then remove RIFF INFO.
- `.syncBasicFieldsToInfo`: reserved and not implemented; rejects for WAV/AIFF with `unsupportedWritePolicy`.

Basic and typed Patch WAV writes target ID3v2 and always leave RIFF INFO untouched. Raw PropertyMap edits follow key ownership: existing INFO keys update INFO, ID3v2 keys update ID3v2, and new keys go to ID3v2. An existing INFO key cannot store multiple values; a raw multi-value request for it rejects before mutation and preserves the original owner and bytes.

When ID3v2 supplies no year, WAV reads fall back to RIFF INFO `ICRD`. A Basic or typed Patch removal of a field that a non-empty INFO owner currently supplies rejects before staging, not only for year: the preflight covers title, artist, album, genre, comment, copyright, composer, track number/total, and year. Use the raw `DATE` or another raw key to remove that INFO value explicitly.

### ASF boundaries

- ASF structured attributes are upserts by identity, not replace-all collections. They preserve type, language, and stream identity.
- Structured ASF language and stream values must fit unsigned 16-bit storage. Supply nonempty binary artwork for `WM/Picture`, or use the artwork collection.
- ASF GUID attributes are inspection-only with the pinned encoder; omit them to preserve them.
- ASF `int` projections retain an unambiguous existing WORD/DWORD width. A new attribute uses DWORD. WORD overflow and ambiguous same-identity width updates reject.
- ASF has no verified total-only number representation; remove both components to clear a pair.

## Native owner preservation across PropertyMap replay

The visible `PropertyMap` is a projection, not an ownership record. An unedited field can appear in the engine map under a key that is also used by an independent native owner. The writer therefore compares edits at the native-owner level and restores untouched owners instead of replaying every projected value.

- On MP4, untouched `©day`, `DATE`, `RELEASEDATE`, and `ORIGINALDATE` items are retained by item identity, including native absence. The engine `DATE` projection does not authorize creating, changing, or removing any of them.
- On ID3-backed formats, untouched date frames are detached before engine replay and restored afterward, so frame encoding, value arrays, flags, and malformed text can survive. They are not reconstructed from display strings.
- On Xiph/APE, independent native YEAR, DATE, RELEASEDATE, and ORIGINALDATE keys are read and preserved without falling back to a similarly named engine key. On ASF, YEAR, DATE, and ORIGINALDATE use registered native attributes; ASF RELEASEDATE has no verified native target. Registered aliases such as `ORIGINAL YEAR`/`TORY` remain read compatibility paths.
- The low-level bridge model resolves YEAR and standalone DATE from their native owners on MP4, ID3, Xiph, and APE. It leaves an owner absent when it is absent rather than populating it from another projection. Its scalar fields still cannot represent every native array or opaque structure; use selective patches and structured APIs for explicit native edits.
- An unchanged unknown-field scalar projection does not collapse its underlying native value array during low-level read/modify/write. Schema-known fields absent from the low-level model (for example FLAC `PERFORMER` and MP4 `©dir`), unknown owners, and private `AUDIOMATOR_*_TEXT`/`TAGLIBAUDIOMETADATA_*_TEXT` provenance survive a whole-model write; modeled nil fields still mean replacement removal. Changed MP4 custom fields retain the existing freeform name spelling and reconcile case aliases.
- A whole-map raw replacement compares submitted arrays with the current visible arrays. Arrays that exactly match are retained literally; new or changed arrays are normalized. YEAR and DATE remain separate verification keys.
- ASF native-field verification treats missing attributes as absent even when the engine projects a similarly named value from another owner; Artist does not fall back to ARTISTS. Semantic ASF custom fields address native Unicode attributes and reconcile only the edited field's case aliases.
- MP4 `.comment`/`.lyrics` use native `©cmt`/`©lyr`; ID3 `.comment`/`.lyrics` use qualified `COMM`/`USLT`. The structured comment/lyric collections remain a separate surface.

These guarantees cover the unchanged projections exercised by the state matrices. They do not turn the scalar low-level model into a native archive, prove retention of arbitrary native arrays, or certify an unexposed structure. [Mapping test acceptance](../operations/MAPPING_TEST_STRATEGY.md#sparse-state-and-write-surface-acceptance) owns the exact case inventory.

### MP4 ilst byte preservation

The MP4 writer records each `ilst` atom's exact rendered bytes in original relative order before mutation. On save, an atom whose parsed engine item is unchanged is written from that record, preserving duplicate same-key occurrences, case-distinct freeform spellings, `data` atom locales (such as `0x43411A41`), non-UTF-8 type flags, UTF-16BE type-2 text and multi-locale payloads. A changed or deleted parsed item is rendered normally. The save rejects before commit if an atom cannot be captured, an explicit write or deletion targets an unparsed atom, a save would emit an empty `stringList` shell, an ambiguous PropertyMap edit cannot identify one physical freeform, or the final item map would drop unparsed atoms. This evidence covers the committed fixtures and constructed layouts; arbitrary external MP4 variants remain unverified.

## Verification model

Verified facade APIs read the staged file back before commit and throw `TagLibManagerError.verificationFailed` on a requested-value mismatch. What is compared depends on the API:

| API | Verification scope |
| --- | --- |
| `applyMetadataPatch` | Requested typed/custom values, unedited visible `PropertyMap` fields, artwork, number/advisory expectations, native date/content-group/encoder owners, and format-aware storage. |
| `applyRawMetadataPatch` | The complete visible `PropertyMap` after the delta. |
| `applyMP4MetadataEditorPatch` | All 15 native editor fields (exact readback types and values), artwork, untouched non-PropertyMap atoms, and the complete visible `PropertyMap` after both deltas. |
| `replaceBasicMetadata` / `updateBasicMetadata` | Basic fields (including MP4-exclusive typed fields where supported), custom-field values, number/advisory expectations, artwork, and preservation data. `.rate` remains read-only. |
| `writeStructuredMetadataWithVerification` | Requested structured collections and properties, with ordered frame values and artwork semantics. Empty text/user-text removals are verified as absence. |
| `writeTrackNumberText` | Track/disc numbers and text where the container preserves exact text. |
| `writeTagMetadata` | Only the checks in `MetadataWriteVerificationContext`; `.none` checks no metadata values. |
| Direct `CTagLibBridge` mutators | Transactional staging and readability only, not semantic readback. |

Additional rules:

- ASF native-field verification treats a missing attribute as absent even when the engine still projects a similarly named value from a different owner. Artist does not fall back to independent ARTISTS. ASF custom fields are verified against the native attribute collection, not only the visible PropertyMap.
- Verification mismatches always abort the transaction. The obsolete `VerificationFailurePolicy` API has been removed.
- `MetadataWriteResult.warnings` contains residual container advisories after a successful verification. Mismatch warnings are thrown, not returned. An empty warnings array describes only the checks requested by that API.
- `.present` artwork verification is presence-only; `expectedArtworkData` and `expectedArtworkMIMEType` add exact checks.
- Basic and typed number checks accept numeric-equivalent formatting. Exact raw map verification compares strings and can reject normalized padding.
- Structured lyric/comment entries with empty text are skipped by the writer and fail verification if expected as present entries.
- The raw whole-map writers, `writeTrackNumberText`, and `writeStructuredMetadataWithVerification` expose `verifyAfterWrite`. Setting it to `false` opts out of readback comparison for that call; the transaction still stages and commits atomically, but the requested values are not verified. Do not describe such a write as verified.
- If the final directory sync fails after rename, the write has already committed. `MetadataWriteResult.commitStatus` is `.durabilityUncertain`; do not retry as though nothing happened.

Verification is not a lossless oracle. Metadata that TagLib does not expose cannot be compared by these APIs.

## Erase

`eraseAllMetadataWithVerification` writes an empty metadata model, clears the raw `PropertyMap`, wipes the native metadata container where supported, and reads the file back. Detected residual fields cause a thrown verification failure before commit. For MP4 and ID3-backed formats, verified erase invokes native removal directly. It reopens the staged file and rejects residual native frames, artwork, lyrics, or comments before commit. Verified tracker erase checks the comment readback against empty native slots and reports the accepted structural residuals described in [Tracker comments](../guide/WRITING.md#tracker-comments). The Low-Level `wipeMetadata` path removes FLAC native PICTURE blocks together with its tag and comment blocks; pictures are container metadata, not comment attachments, so stripping tags alone is not sufficient.

Erase is limited to the metadata surfaces exposed by the supported parser. It is not a forensic scrub of every unknown container byte. For ASF, the native attribute and picture map is cleared and verified. Mixed TrueAudio APEv2 metadata with any item other than the encoder provenance marker rejects before commit; an encoder-only APE footer is retained. Use a dedicated sanitizer when the requirement goes beyond the package's metadata model.

## Transaction relationship

Preservation and verification happen on a sibling staging copy. The destination is replaced only after the operation, verification, file flush, and final identity check succeed. A failure before rename leaves the original pathname and bytes unchanged. See [Transactions](TRANSACTIONS.md) for the sequence, durability status, and concurrency limits.

## What is not promised

- Byte-for-byte preservation of unknown native structures outside captured MP4 `ilst` items, or of metadata that the pinned TagLib parser does not expose. An MP4 atom that cannot be captured or replayed fails closed rather than being silently dropped.
- Universal field or codec support for a format whose label is `fixtureCovered`.
- Cross-process exclusion or hardware/power-loss durability.
- Behavior that the current tests do not exercise merely because the code compiles.
- That a successful write with warnings is a partial failure; warnings are residual advisories after the requested checks passed.
- That structured `comments`/`lyrics` collections are writable on MP4, or that the scalar low-level model exposes every native array or owner.
- That an untouched native array is preserved merely because the scalar projection was unchanged on an untested container path; the state matrices define the covered surfaces.
- That `replaceBasicMetadata` writes every property present on `BasicMetadata`; it writes every editable Basic field through the typed planner, while `.rate` remains read-only.

## Related evidence

- [Mapping contract](../reference/MAPPING_SPEC.md) — native target policy and the `0.7.2` through `0.8.7` corrections.
- [Mapping test acceptance](../operations/MAPPING_TEST_STRATEGY.md) — independent matrices and coverage limits.
- [Testing](../operations/TESTING.md) — commands, gate policy, and evidence interpretation.
- [Migration](../operations/MIGRATION.md) — release-specific ownership and bounds changes.

## Advisory absence and unknown-code preservation

Known advisory values 0/1/2, absence, and unknown raw codes remain distinct. An exact `.unspecified` verification expectation requires `explicitAdvisoryRawValue == nil`; supplying `expectedExplicitAdvisoryRawValue` instead requests exact unknown-code preservation. Basic automatically carries the existing unknown code into verification. Unchanged unknown ASF attributes, ID3 user-text frames and Xiph/APE values are restored through their native owners; their `.unspecified` enum projection does not authorize deletion. MP4 retains its existing native-atom preservation.

Erase checks the final staged state after Basic clearing, raw clearing and native wipe. Transient aliases that will be removed later must not cause a false failure. Native ASF residual attributes and raw residual fields remain checked before commit; stale versions and all existing atomic/durability guards remain active.

## Legacy date commit invariant

Every facade metadata transaction compares the concrete v2.3 date owners before and after mutation on its staged copy. Owner identity includes the TXXX description and exact value arrays, including duplicate cardinality. Distinct DATE and ORIGINALDATE TXXX owners are independent. Optional semantic verification does not disable this integrity check. Explicit erase-all is the sole exception because removal is its requested operation.

Standalone TDAT is replayed for supported unrelated Basic and structured edits. Paths that cannot preserve it fail without committing. Duplicate owners, conflicting TORY/TDOR and v2.4-only date owners embedded in v2.3 tags reject conservatively; this is not a tag conversion API. Structured preservation plans are bound to the version observed during their read. Empty structured payloads remain nonmutating even for an otherwise uneditable legacy layout.

Low-level Basic read/modify/write carries Content Group, ARTISTS and both ReplayGain peaks. ASF canonical updates and advisory alias retirement use native attributes; unknown advisory raw codes remain present on unrelated low-level writes. APE Release Type/Status verification resolves the engine spelling without changing the declared native target. Non-empty Basic number text must agree with the numeric pair; empty number text permits a total-only edit. Track and disc requests are validated independently. Numeric-only containers may still normalize padding.
