# Writing metadata

This guide is task-oriented. Signatures are in the [manager API](../reference/API.md), value types in the [model reference](../reference/MODELS.md), field policy in the [field reference](../reference/FIELDS.md), and preservation/verification rules in [Write semantics](../explanation/PRESERVATION.md). The source code remains authoritative.

## Choose a write surface

| Need | API | Semantics |
| --- | --- | --- |
| Change only explicitly named fields | `applyMetadataPatch` | Omission-safe typed delta. Recommended for ordinary edits. |
| Read, modify a few Basic fields, write back | `updateBasicMetadata` | Captures a version, applies a closure, replaces the Basic projection. |
| Replace the complete Basic projection | `replaceBasicMetadata` | Empty/default fields clear modeled values; unchanged scalar date projections preserve exact native arrays. Not a patch. |
| Edit exact `PropertyMap` keys and arrays | `RawMetadataPatch` / `applyRawMetadataPatch` | Delta over the visible PropertyMap; explicit removals. |
| Edit native MP4 Store IDs, advisory and raw properties together | `applyMP4MetadataEditorPatch` | Versioned transaction over the selected atom identities and exact raw keys. |
| Replace or merge the complete visible map | `writeRawMetadataPropertyMap*WithVerification` | Whole-map ownership or explicit merge. |
| Edit ID3 frames, MP4 atoms, ASF attributes, artwork, comments, lyrics | `writeStructuredMetadataWithVerification` | Container-aware collections. |
| Write formatted track/disc text directly | `writeTrackNumberText` | The supplied text is the authoritative input. |
| Erase metadata | `eraseAllMetadataWithVerification` | Writes an empty model, clears the visible map, wipes native metadata where supported, verifies. |
| Use a bridge capability the facade does not wrap | `writeTagMetadata` / direct bridge | Bridge model write; no facade semantic verification unless requested. |

Every mutating facade API stages a sibling copy and commits it atomically. See [Transactions](../explanation/TRANSACTIONS.md).

## Apply a typed patch

`MetadataPatch` is an omission-safe delta. Absent fields are unchanged.

```swift
let snapshot = try TagLibMetadataManager.readSnapshot(from: url)

let patch = MetadataPatch(
    fields: [
        .title: .text("Edited Title"),
        .track: .integer(2),
        .trackTotal: .integer(10)
    ],
    customFields: ["APP_EDITOR_STATE": .values(["reviewed", "approved"])],
    explicitAdvisory: .clean,
    artwork: .unchanged
)

let result = try TagLibMetadataManager.applyMetadataPatch(
    patch,
    to: url,
    expectedVersion: snapshot.fileVersion
)

for warning in result.warnings {
    print("Warning:", warning)
}
```

Rules enforced before native mutation:

- Field/value kinds come from `MetadataFieldRegistry`. Track, disc, totals, BPM, movement numbering, Store IDs, and TV numbers are integers (see the [native Store ID ranges](../reference/MAPPING_SPEC.md#6-mp4-exclusive-and-gated-matroska-identities)); compilation and the MP4 Booleans are Booleans; ordinary fields accept text and, when the schema is multi-value, an array.
- Track/disc components accept `0...Int32.max` for text-backed pairs and `0...65535` on native MP4 pairs. A submitted zero clears that component; an omitted component keeps its current value. Movement numbering and BPM accept `0...Int32.max` at the schema layer, with MP4 restricted to `0...32767` by the native `©mvi`/`©mvc` and `tmpo` codecs. `rate` accepts an integer at the schema layer but is read-only for typed writes.
- An existing ID3v2.3 tag is read-only for date fields: a typed date patch rejects on the staged copy before native mutation, even when the requested value equals the current value. An existing v2.3 TrueAudio tag rejects ordinary writes entirely, and a primary ID3v2.2 tag rejects ordinary writes. Inspect `StructuredMetadata.id3v2MajorVersion` before offering date edits for a concrete file.
- Role-qualified fields `.performer`, `.involvedPeople`, and `.musicianCredits` are rejected because their keys carry roles. Use a raw or structured API.
- `customFields` accepts only unknown keys. Known keys, aliases, case variants, and a typed/custom collision are rejected.
- `.text` and `.values` are trimmed once; empty text, empty arrays, and empty elements are errors. `.remove` is the explicit deletion request.
- A patch cannot mix `numberText` with typed track/disc fields for the same pair. `numberText` and typed fields may be combined when they address different pairs.
- The old serialized `date` field key is rejected; use `.year` or `.standaloneDate`.
- A format's explicit writable-field allowlist is checked before staging.

`MetadataPatchValue` has four value forms and one deletion form: `.text`, `.integer`, `.boolean`, `.values`, and `.remove`. `.boolean(false)` writes `"0"`; it is not deletion. The complete per-field kind and range table is generated in the [field reference](../reference/FIELDS.md#typed-patch-value-contract).

Comment and lyric routing depends on the container. Typed `.comment` and `.lyrics` patches own qualified `COMM`/`USLT` collections on ID3-backed formats, but use the ordinary `©cmt`/`©lyr` atoms on MP4. The structured `comments`/`lyrics` collections are a separate surface and remain unsupported on MP4.

### Omission, removal, and boolean states

```swift
// Leave the title unchanged; remove the comment; set the mood.
let patch = MetadataPatch(fields: [
    .comment: .remove,
    .mood: .text("Focused")
])
```

`MetadataPatch.isEmpty` is true when no field, custom field, advisory, artwork, or number-text intent is present. An empty patch returns an empty result without staging or validating a version/audio guard.

`explicitAdvisory` has four meaningful values: `nil` means unchanged, `.unspecified` removes the representation, and `.notExplicit`, `.clean`, or `.explicit` stores the corresponding state. `BasicMetadata.isExplicit` is a lossy Boolean projection; assigning `false` records `.clean`, not `.notExplicit` or absence.

`.replace([])` for artwork removes every artwork entry, just like `.removeAll`; `.removeAll` is the explicit intent form.

### Track, disc, and formatted number text

Track and disc fields are semantic pairs. Patching only `.track` preserves the existing total; patching only `.trackTotal` preserves the number. Native ID3 formats use combined `TRCK`/`TPOS`, MP4 uses `trkn`/`disk`, and generic/Xiph formats use separate number/total keys. ID3 movement uses `MVIN`; MP4 movement uses independent `©mvi`/`©mvc` atoms. A semantic movement patch preserves the untouched component, while Basic and low-level pair writes intentionally own both movement components.

Removing a first component while retaining a total is supported on MP4 (`0/total` sentinel), ID3-backed formats (`/total` text), and separate Xiph/APE keys. ASF rejects a number-zero-plus-total pair because it has no verified total-only representation. Remove both components to clear an ASF pair.

Use `numberText` only when formatted text is the authoritative input:

```swift
let patch = MetadataPatch(
    numberText: .init(trackNumberText: "02/10", discNumberText: "01/02")
)
```

`nil` leaves a pair unchanged, a non-empty string sets it, and an empty string removes it. `numberText` and typed track/disc fields may be combined only across different pairs (for example `numberText.trackNumberText` with a typed disc edit); supplying both representations for the same pair is rejected, and every selected pair is preflighted under the captured version before staging.

Ordinary numeric Basic and patch writes use native numeric storage and do not add private formatting atoms to a standard-only file. On MP4 they never create or rename legacy `AUDIOMATOR_*_TEXT` or `TAGLIBAUDIOMETADATA_*_TEXT` atoms. Editing a track/disc group retires that group's recognized provenance in the same staged transaction; untouched groups and foreign namespaces keep theirs. The explicit, version-guarded normalization plan remains available for headless cleanup.

MP4 track/disc numbers and totals round-trip through 65535 as unsigned 16-bit components. Some external readers interpret the high half as signed; the package preserves the native value. MP4 movement number/count uses the separate `©mvi`/`©mvc` atoms and a `0...32767` range; larger values reject before staging rather than being clamped.

Presence is intent: a number-only `numberText` value resolves an omitted total, while `5/0` or `5/` stores an explicit zero and does not recover the previous total. Exact MP4 text padding has no portable atom, so the display normalizes to the native pair.

### Recover legacy totals explicitly

Ordinary edits resolve totals automatically. Use the inventory and normalization plan when a headless workflow needs to inspect or force the storage source:

```swift
let inventory = try TagLibMetadataManager.numberingInventory(at: url)
print(inventory.track.total.state)      // absent, native, recoveredLegacy, ambiguous, invalid
print(inventory.track.privateTexts)     // exact legacy MP4 identities and values

let plan = try TagLibMetadataManager.planNumberNormalization(
    at: url,
    policy: .useLegacy,
    groups: [.track, .disc]
)
print(plan.trackNumber, plan.trackTotal)
print(plan.removals, plan.privateRemovals)

try TagLibMetadataManager.applyNumberNormalization(plan, to: url)
```

When you already have a full `MetadataSnapshot`, use `snapshot.numberingInventory` to derive the same inventory in memory, with the snapshot's captured file version.

`planNumberNormalization` requires a headless policy; there is no implicit application preference. `.useNative` keeps actual native components, `.useLegacy` selects an unambiguous legacy candidate, and `.replace(number:total:)` supplies an explicit pair for each selected group. Neither policy resolves or modifies unselected groups.

`.useLegacy` falls back to a native component only when there are no legacy candidates. If legacy candidates exist but are ambiguous, the call throws `MetadataPatchValidationError.ambiguousNumberRecovery`; resolve it with `.replace` instead of guessing. A stale plan must be rebuilt; passing a newer `expectedVersion` cannot override the captured token. The apply step writes the native pair first, retires only the selected aliases in the same transaction, and verifies persistence and removal.

### Automatic numbering compatibility

Normal typed, Basic and `applyMetadataPatch` number-text edits no longer require a normalization preview. An explicit component value/removal wins, an untouched valid native component wins over aliases, and a component with opaque or conflicting evidence is rejected; a genuinely absent component resolves to zero. Exact recognized private provenance is retired for edited groups on the same staged file as other requested fields. Unrelated fields and the other pair preserve provenance; reads do not migrate files. Supplying both components resolves ambiguity without choosing a storage source. Invalid input and stale guards leave the original unchanged.

### Year, date, and release date

`year`, `standaloneDate`, `releaseDate`, and `originalReleaseDate` are independent. `YEAR=2004` and `RELEASEDATE=2017-06-09` are valid together.

```swift
try TagLibMetadataManager.applyMetadataPatch(
    MetadataPatch(fields: [
        .year: .text("2004"),
        .standaloneDate: .text("2003-02-01"),
        .releaseDate: .text("2017-06-09"),
        .originalReleaseDate: .text("1999")
    ]),
    to: url
)
```

MP4 YEAR is `©day`. RELEASEDATE and DATE are explicit freeform extensions; nothing is synthesized. Changing or clearing one field never rewrites another. `year` stores complete text and is not truncated to four characters. `updateBasicMetadata` performs no reconciliation, and `MetadataValidationError.conflictingMP4Date` is retained only for source compatibility.

An existing ID3v2.3 tag cannot accept independent date edits. Typed date patches reject before mutation; a Basic replacement rejects only when one of the four date values changes, so an unrelated edit still preserves the native dates. Date frames carrying status, format, or grouping flags are read-only and reject facade writes before staging because their frame headers cannot be retained; nonstandard v2.3 UTF-8 date text is readable. Read `StructuredMetadata.id3v2MajorVersion` for a concrete file. An extension-level `writeSupport` result may describe the verified ID3v2.4 codec and does not override concrete v2.3 read-only behavior.

The typed `.date` YEAR alias has been removed. Use `.year` for YEAR and `.standaloneDate` for independent DATE. The old serialized field-key token `date` is rejected rather than redirected.

`BasicMetadata.date` carries the independent standalone DATE projection, equivalent to typed `.standaloneDate`; `BasicMetadata.year` carries YEAR.

`replaceBasicMetadata` and `updateBasicMetadata` use the existing Basic-specific `isRepresentableYearText` prefix filter. It accepts an unsigned 32-bit year or text whose first four scalars are digits followed by `-`, `/` or `.`; it is deliberately not a calendar grammar. Values that do not match that frozen prefix policy (for example `"Spring 2021"` or `"2021x"`) throw `MetadataValidationError.invalidYearText`. It does not normalize a date or derive one field from another, and existing malformed values are preserved on unrelated writes. The typed patch path does not run this Basic-specific validator.

On a first MPEG edit, the authoritative legacy year is promoted to TDRC and the independent APEv2 DATE to TXXX(DATE). Explicit YEAR and DATE PropertyMap values are written independently during promotion. Removing the visible Raw DATE key from an ID3v1-only file clears the inherited year in the new ID3v2 tag. APEv2 WORK and CONTENTGROUP are promoted to TXXX(WORK) and TIT1 respectively, retaining both values when present. The original APEv2 and ID3v1 bytes are retained. On FLAC, first text edits promote dates from the authoritative legacy tag into Xiph while retaining the original ID3 bytes. Ambiguous FLAC date ownership, such as concurrent TDAT and TXXX(DATE) sources, is rejected before staging.

### MP4-exclusive fields

The registry adds `director` (`©dir`), `itunesAccount` (`apID`), `itunesComposerID` (`cmID`), `itunesCountryID` (`sfID`), `itunesGapless` (`pgap`), `itunesHDVideo` (`hdvd`), `itunesOwner` (`ownr`), `rate` (`rate`), `showMovement` (`shwm`), `storeDescription` (`sdes`), and the TV episode/network/season/show/sort atoms plus `itunesMediaType` (`stik`). Store IDs and TV numbers are lossless integers; Booleans distinguish present false from absence. `rate` is registered read-only because no verified native rating type or scale is available for typed writes, and the media-kind label vocabulary is not bound to numeric codes. Unknown existing media-kind codes are preserved.

These fields are readable through `BasicMetadata` and are written by `replaceBasicMetadata`/`updateBasicMetadata` through the same typed planner and capability rules as `MetadataPatch`; `.rate` remains read-only. See [Preservation](../explanation/PRESERVATION.md#basic-preservation-rules).

## Native ownership and integer bounds

Content Group, Grouping and Work remain distinct. MP4 uses `©grp`, `----:com.apple.iTunes:GROUPING` and `©wrk`; ID3 uses `TIT1`, `GRP1` and `TXXX:WORK`; Xiph/APE use `CONTENTGROUP`, `GROUPING` and `WORK`. A missing MP4 Content Group is empty and does not fall back to independent Grouping. Semantic verification permits the engine's overlapping PropertyMap projection for the edited owner while checking untouched native siblings.

MP4 Encoded By owns `©enc`; Encoder Settings owns `©too`. Compatible freeform `ENCODEDBY` and `ENCODING`/`ENCODERSETTINGS` values are read under those respective owners. Editing Encoded By must not remove an independent legacy Encoder Settings value, and neither field is a fallback for the other.

MP4 track/disc components accept `0...65535` as unsigned stored components. For track/disc, typed `.integer(0)` is an explicit removal request: a zero number keeps a supplied positive total only where the format supports that partial pair, a zero total keeps a supplied positive number, and both zero clears the pair. An omitted component keeps its current value. ASF rejects a zero number with a positive total before staging; all other destinations retain a total-only pair where their native representation permits it. Basic and Low-Level track/disc zero follow the same component intent, while an unchanged zero in a Basic read snapshot is not a new removal request. Movement Number and Count use separate integer atoms `©mvi` and `©mvc` and accept `0...32767`; typed `.integer(0)` stays present for movement, whereas `.remove` deletes the atom. Semantic, Basic and structured facade preflight reject out-of-range values before staging; bridge writers also guard their native range.

## Tracker comments

On S3M and IT, Typed and Basic comments address the fixed instrument and sample names. XM also supports Raw and Structured PropertyMap `COMMENT` edits using the same slot rules as Typed and Basic. Supply a single text value with one line per name. S3M names hold 27 Latin-1 bytes, IT names hold 25, and XM widths depend on each header, up to 22 bytes. A name cannot round-trip a NUL or byte FF. IT uses the lines after its name slots as the song message, bounded by the existing allocation for an embedded message or 7,999 bytes for an appendable message.

Unused names are cleared. Text exceeding the available slots or message space is rejected before staging, including with verification disabled. Raw readback includes blank lines for unused slots. Basic removes trailing slot padding. Verified erase checks the cleared comment and reports structural placeholders and the format-derived S3M or IT tracker name as advisories.

## Artwork

```swift
let cover = try Data(contentsOf: coverURL)

let patch = MetadataPatch(artwork: .replace([
    StructuredArtwork(
        pictureType: "Front Cover",
        pictureTypeCode: 3,
        mimeType: "image/jpeg",
        description: "Front cover",
        data: cover
    )
]))

try TagLibMetadataManager.applyMetadataPatch(patch, to: url)
```

`.unchanged` leaves the artwork collection alone, `.replace` replaces the top-level collection, and `.removeAll` removes it. Artwork support is container-specific; check `FormatCapability.canWriteArtwork`. APE-family containers accept one front image; ID3v2, MP4, ASF, FLAC, and Xiph support the entries their containers store. `container` is informational: the writer selects the destination container from the file format.

## Replace or update Basic metadata

`replaceBasicMetadata` replaces the complete Basic projection for fields it writes:

```swift
var metadata = try TagLibMetadataManager.readMetadataResult(from: url)
metadata.title = "New Title"
metadata.artist = "New Artist"
metadata.track = 2
metadata.trackTotal = 10

let result = try TagLibMetadataManager.replaceBasicMetadata(
    metadata,
    to: url
)
```

Empty strings and zero numbers clear modeled fields where the container allows it. A custom field key removed from `customFields` is not a deletion request; use `MetadataPatch(customFields: [key: .remove])` or a raw API. An explicitly supplied empty custom value clears that entry. Basic artwork is single-image: changing `artworkData` replaces every existing embedded image with the supplied image, nil clears the whole collection, and an unrelated Basic edit preserves the existing collection including additional images.

For read/modify/write, prefer the version-checked convenience:

```swift
let result = try TagLibMetadataManager.updateBasicMetadata(at: url) { metadata in
    metadata.title = "New Title"
    metadata.genre = "Ambient"
}
```

`updateBasicMetadata` reads a focused Basic snapshot, applies the closure, and passes the captured version to `replaceBasicMetadata`. It is safer than reading and replacing in separate UI events without a version.

`BasicMetadata.empty` is a complete replacement value, not a partial patch. Do not use it to clear only one field.

## Apply a raw delta

Use `RawMetadataPatch` for exact partial `PropertyMap` edits:

```swift
let patch = RawMetadataPatch(
    valuesToSet: ["ARTIST": ["Primary Artist", "Featured Artist"]],
    removingKeys: ["OLD_WORKFLOW_KEY"]
)

let result = try TagLibMetadataManager.applyRawMetadataPatch(
    patch,
    to: url,
    expectedVersion: snapshot.fileVersion
)
```

Keys are normalized to uppercase. Omitted keys are unchanged. Array boundaries, duplicate values, empty strings, and whitespace are significant; an empty array is invalid and must be expressed with `removingKeys`. Conflicting keys after normalization are rejected. Native MP4 `----:` atom keys and hidden package formatting keys are rejected; use `StructuredMetadata.mp4Atoms` for native atoms. The complete visible `PropertyMap` is verified after the delta.

## Edit native MP4 fields and raw properties together

Use the field identities from `snapshot.editableMP4Fields` to set or remove any of the 15 writable non-PropertyMap native MP4 atoms (`plID`, `atID`, `cnID`, `geID`, `stik`, `purd`, `apID`, `cmID`, `sfID`, `hdvd`, `sdes`, `rtng`, `©dir`, `©pub`, `©con`). Pass the reviewed file version from the same snapshot; even an empty editor patch enforces `expectedVersion`, optional `expectedAudioContent`, and file readability. MP4 AAC/ALAC identity support requires an unfragmented single-track layout as described in [Audio-content continuity](../explanation/AUDIO_CONTENT_CONTINUITY.md); reload and review the file again when its version changes or the identity is unavailable.

```swift
let snapshot = try TagLibMetadataManager.readSnapshot(from: url)
guard let version = snapshot.fileVersion else { throw TagLibManagerError.fileChanged }
try TagLibMetadataManager.applyMP4MetadataEditorPatch(
    [.itunesAlbumID: .integer(6_829_122_413), .explicitContent: .remove],
    raw: RawMetadataPatch(valuesToSet: ["TITLE": ["New title"]]),
    to: url,
    expectedVersion: version
)
```

Each field accepts its schema value kind or `.remove`: nonnegative integers for Store IDs and Media Type (Album and Catalog IDs up to `Int.max`; MP4 Artist, Genre, Composer and Storefront IDs and TV episode/season numbers up to `Int32.max`; Media Type `0...255`), `.integer(0)`, `.integer(1)` or `.integer(2)` for advisory, `.boolean` for HD Video, `.text` for single-value text atoms (`purd`, `apID`, `sdes`, `©pub`), and `.text` or `.values` for multi-value text atoms (`©dir`, `©con`). MP4 `atID`, `geID`, `cmID`, `sfID`, `tves` and `tvsn` are four-byte signed type-21 atoms, so values above `Int32.max` reject before staging; the eight-byte `plID` and `cnID` owners retain the wider range. The one-byte `stik` value remains `0...255` for API compatibility, but external readers may interpret `128...255` as negative; that adjacent limitation is recorded in the F-10 repair record. A legacy advisory code can be left untouched, removed or explicitly replaced with one of the supported codes. Removing an atom leaves any same-name freeform in place. To edit or remove that text separately, address its raw key in the same call. Raw MP4 deltas, structured `properties` (`includeProperties: true`), and whole-map `.replace` writes preserve single-owner storage across all TagLib-mapped native 4-character atoms (including `©nam`/`TITLE`, `ownr`/`OWNER`, `©grp`/`GROUPING`, `©day`/`DATE`, `pgap`/`GAPLESSPLAYBACK`, and `shwm`/`SHOWWORKMOVEMENT`) and reconcile non-shadowed iTunes freeforms strictly by their TagLib-projected `PropertyMap` key: separate visible keys (such as `MusicBrainz Album Type`/`RELEASETYPE` alongside `MUSICBRAINZ ALBUM TYPE`, `MusicBrainz Artist Id`/`MUSICBRAINZ_ARTISTID` alongside `MUSICBRAINZ ARTIST ID`, or `BARCODE` alongside `UPC`) are edited or removed independently while untouched siblings retain their exact bytes and relative order, standalone alias freeforms (such as `RELEASETYPE` alone) update in place without synthesizing canonical duplicates, and ambiguous PropertyMap edits or removals targeting multiple physical freeforms that project to one visible key (whether case-distinct spellings or mapped/raw pairs such as `MusicBrainz Album Type` plus `RELEASETYPE`) fail closed without modifying the file. Structured MP4 writes also verify that untouched visible `PropertyMap` keys did not change or disappear before committing, and MP4 `.replace` verification compares exact visible keys without semantic alias folding. Non-canonical MP4 native-atom alias keys (`ITUNESGAPLESS`, `SHOWMOVEMENT`, `ITUNESOWNER`, `TVSHOWSORT`, `MOVEMENT`, `ENCODERSETTINGS`, `ALBUM ARTIST`, `CONTENTGROUP`, `YEAR`, `TRACK`/`TRACKTOTAL`/`TOTALTRACKS`, `DISC`/`DISCTOTAL`/`TOTALDISCS`) are rejected on raw and structured `properties` writes unless a freeform with that exact description already exists, preventing duplicate freeform synthesis. Untouched MP4 `ilst` atoms retain their exact on-disk bytes and original relative order (including per-`data` locale indicators, type flags, duplicate same-key occurrences, case-colliding iTunes freeforms, binary non-text freeforms such as type-0 `data` atoms, mixed parsed/unparsed duplicate sequences, and non-UTF-8/UTF-16BE `data` type 2 text atoms) across saves; if preservation or an explicit edit/deletion is impossible (such as an unparseable freeform, an empty post-edit `itemMap` with unparsed atoms, an ambiguous PropertyMap edit or removal over colliding freeforms, or any typed, structured, raw, Basic, or editor write/deletion targeting an unparsed atom), the entire transaction rejects without modifying the original file. This operation verifies all 15 native editor fields (including readback wire types), artwork, untouched non-PropertyMap atoms, single-owner native/freeform invariants, and the complete visible PropertyMap before committing.

## Replace or merge a whole visible map

Use the whole-map writers only when the caller deliberately owns the complete visible map or an explicit merge:

```swift
try TagLibMetadataManager.writeRawMetadataPropertyMapWithVerification(
    [
        "TITLE": "Raw Title",
        "MOOD": "Focused"
    ],
    to: url,
    mode: .replace
)
```

`.replace` removes omitted visible keys from the map it writes. It does not reconstruct native data TagLib does not expose. Arrays that exactly match the current visible values are retained literally rather than normalized; new or changed arrays are trimmed. YEAR and DATE remain distinct keys during verification, so replacement cannot silently merge their arrays. On WAV, RIFF INFO is a separate surface and is not removed by this call; omitted INFO keys can remain and make verification fail. Use a structured `.id3v2Only` write to remove INFO, or delete both surfaces explicitly. `.merge` preserves omitted visible keys and native structures and treats an empty value as removal:

```swift
try TagLibMetadataManager.writeRawMetadataPropertyMapValuesWithVerification(
    [
        "ARTIST": ["One", "Two"],
        "OLD_KEY": []
    ],
    to: url,
    mode: .merge
)
```

The values variant preserves array boundaries. Both writers accept `expectedVersion` and `verifyAfterWrite`; setting `verifyAfterWrite: false` skips readback comparison but still stages and commits atomically. Do not describe such a write as verified.

## Write structured metadata

```swift
let payload = StructuredMetadata(
    properties: [
        .init(key: "TITLE", values: ["Structured Title"])
    ],
    id3v2Frames: [
        .init(frameID: "TIT3", type: "text", values: ["Subtitle"])
    ],
    comments: [
        .init(language: "eng", description: "", text: "Editor comment")
    ]
)

let result = try TagLibMetadataManager.writeStructuredMetadataWithVerification(
    payload,
    to: url,
    includeProperties: true
)
```

`includeProperties` controls whether `properties` participates. With `false`, a non-empty properties array is rejected; with `true`, non-empty properties are a delta and an empty `values` array removes that key. Duplicate normalized keys (trimmed, case-insensitive) in `properties` are rejected before staging across both Swift and Bridge entry points; pass multiple values for one property in a single entry's `values` array. On Xiph and APE, an explicit `YEAR` or `DATE` set/removal affects only that date; an omitted date and unrelated arrays/tags remain unchanged. On ASF, structured `YEAR`/`DATE` properties reject before mutation because they cannot safely target `WM/Year` and `DATE`; use typed date fields or exact `asfAttributes`.

On WAV, the default `.preserveInfo` policy sends property edits to the existing RIFF INFO or ID3v2 owners. It updates both when a key has both owners. New keys use ID3v2, and an existing INFO key rejects multiple values even with verification disabled. Use `DATE` to edit or remove an existing INFO `ICRD` value. A `YEAR` request for that value rejects unless the file already has an independent ID3v2 `YEAR` property. Explicit ID3 frames still address ID3v2 directly. Use `.id3v2Only` when you intend to remove the INFO chunk and send supplied properties to ID3v2.

Non-empty `artwork` uses replace-all semantics. Empty arrays are omitted by default so a partial edit does not erase existing data. To remove the final entries, name the collections explicitly:

```swift
try TagLibMetadataManager.writeStructuredMetadataWithVerification(
    StructuredMetadata(),
    to: url,
    replacingCollections: [.artwork, .lyrics, .comments]
)
```

Lyrics/comments replace-all is supported on ID3-backed formats and TrueAudio. MP4 and ASF reject structured comments/lyrics before staging; APE-family and FLAC/Ogg also reject them. Do not use those collections for MP4, ASF or Xiph/APE files. For MP4, use the typed `.comment`/`.lyrics` fields, which address `©cmt`/`©lyr`, or a native atom write.

Structured text values are exact payloads rather than display text. ID3 frame arrays and MP4 `stringList` entries retain order, duplicates, and surrounding whitespace. An empty array removes the frame identity or MP4 item where that type supports removal. The trimming performed by typed patch values does not apply to structured values.

### ID3v2 frames

```swift
let frame = StructuredID3v2Frame(
    frameID: "TIT3",
    type: "text",
    values: ["Subtitle"]
)
```

Supported write types are `text`, `versionedText`, `userText`, `url`, `ufid`, `chapter`, `tableOfContents`, and `podcast`. `versionedText` uses `v23ID`/`v24ID` and optional descriptions for frames whose identity differs between ID3v2.3 and v2.4. `APIC`, `COMM`, and `USLT` must be edited through `artwork`, `comments`, and `lyrics`; `unknown` frames are read-only. `CHAP`/`CTOC` require a non-empty `elementID`; `UFID` requires an owner and non-empty data; URL frames require a `W`-prefixed ID and a non-empty URL.

Assign `values = []` to a read-back ID3 `text` or `userText` entry to remove that frame identity. This also clears its display value. A newly constructed entry removes the frame when both fields are empty. For `userText`, the description identifies the owner. Verification checks absence and preserves unrelated frames. URL/UFID removal has no equivalent empty-payload operation.

Changing a text frame's `value` to a different non-empty string replaces its payload list with `[newValue]`. Assigning `value = ""` always clears `values` (including frames constructed with `values` only). Assigning a non-empty string identical to the current display summary leaves `values` unchanged so ordinary read-modify-write bindings do not collapse multi-value arrays or copy a `TXXX` display summary into its real payload; assign `values` directly for exact or single-element array payloads. A frame ID must match its codec. For example, `TXXX` requires `userText`, and a request pairing `TXXX` with `text` fails even with verification disabled.

Structured ID3 frames are upserts by identity, not moves. For `text`, URL, `userText` and `UFID`, changing `frameID`, a `TXXX`/`WXXX` description, or a `UFID` owner writes the new identity and leaves the old frame on disk. URL and UFID have no individual structured removal, so the old identity remains; remove or replace it with its original identity where the type supports removal, or use a raw/erase path. `CHAP`/`CTOC` use the same upsert-by-element-ID path, while `versionedText` writes the submitted version-specific identities.

`StructuredID3v2Frame.fields` carries only auxiliary keys that have no typed property, such as ID3v2.3 `statusFlags`, `formatFlags` and `groupIdentifier`. Reads strip reserved/typed keys. Writes merge non-reserved keys first, then typed properties, which always win; a reserved key in `fields` cannot override `id`, `type`, `value`, `values`, `description`, `url`, `owner`, or `data`. Leave `fields` empty unless adding an auxiliary key.

### MP4 atoms

```swift
let atom = StructuredMP4Atom(
    key: "----:com.apple.iTunes:CATALOGNUMBER",
    type: "stringList",
    values: ["ABC-123"]
)

try TagLibMetadataManager.writeStructuredMetadataWithVerification(
    StructuredMetadata(mp4Atoms: [atom]),
    to: url
)
```

Supported write types are `stringList`, `bool`, `int`, `uint`, `byte`, `longLong`, and `intPair`. Inspection-only types such as `coverArtList`, `byteVectorList`, `void`, and `stem` are rejected by structured-payload validation; omit them. Use the `artwork` collection for `covr`. Set `remove: true` on an atom to remove that exact native key.

A freeform key is `----:<mean>:<name>`. The mean and name are addressed exactly and case-sensitively; a name may itself contain `:`, such as `----:com.apple.iTunes:foo:bar:baz`. Updating or removing that key affects only the exact atom, retaining the original name spelling and leaving adjacent atoms unchanged.

### ASF attributes

ASF Content Description stores one value per field. For `TITLE`, `ARTIST` (Author), `COMMENT` (Description), and `COPYRIGHT`, the UTF-16 value including its terminator must fit the 16-bit byte length. Raw and Structured PropertyMap edits enforce these bounds before staging, including when readback verification is disabled.

ASF saves preserve the order of repeated attributes, including artwork. The pinned writer places eligible small attributes and larger values in different header objects. A Structured artwork or attribute request that cannot retain its order and identities under that layout fails before staging.

ASF attributes preserve key, type, language, and stream; they are upserts, not replace-all collections. `string`, `bool`, `int`, `int64`, and `binary` are writable. `guid` is inspection-only and rejected. An `int` update retains an unambiguous existing WORD/DWORD width; a new attribute uses DWORD. Ambiguous or overflowing WORD/DWORD updates reject. There is no individual structured deletion operation; use verified full erase only when deleting everything is intended.

### Structured artwork, lyrics, and comments

```swift
let artwork = StructuredArtwork(
    pictureTypeCode: 3,
    mimeType: "image/jpeg",
    description: "Front cover",
    data: cover
)

try TagLibMetadataManager.writeStructuredMetadataWithVerification(
    StructuredMetadata(artwork: [artwork]),
    to: url
)
```

`StructuredArtwork.container` is informational. `pictureTypeCode == 0` is valid (`Other`); an omitted type defaults to Front Cover (`3`). Verification compares bytes and MIME type everywhere, plus picture type and description for containers that serialize them (MP4 `covr` does not).

Lyrics and comments are replace-all collections where supported. Empty text entries are skipped and cannot be verified as present.

DSF/DSDIFF accept ID3 frame upserts, PropertyMap deltas and artwork through the structured writer. Comment/lyric collection replacement remains unsupported; a Basic edit that needs to replay those native collections fails without committing.

## Write formatted number text directly

```swift
let result = try TagLibMetadataManager.writeTrackNumberText(
    "03/12",
    discNumberText: "01/02",
    to: url
)
```

`nil` leaves the disc pair unchanged; an empty string removes it. This API is for renumbering or formatting features where the text is authoritative. An omitted total resolves, while a slash makes the total explicit, including `0`. Recognized private provenance of the selected groups retires in the same staged transaction. Ordinary numeric writes may normalize padding.

## Erase metadata

```swift
let result = try TagLibMetadataManager.eraseAllMetadataWithVerification(from: url)

for warning in result.warnings {
    print("Erase warning:", warning)
}
```

Verified erase writes an empty model, clears the visible property map, wipes the native metadata container where supported, and re-reads the staged file. Detected residual fields throw `TagLibManagerError.verificationFailed` before commit. Erase is bounded by the metadata surfaces the parser exposes; it is not a forensic scrub of every container byte. For mixed TrueAudio APEv2 surfaces, reconcile with an APE-aware tool first.

## Write through the low-level bridge model

Only use this path when you need a bridge capability the facade does not wrap. It requires the low-level product and both imports:

```swift
import TagLibAudioMetadata
import CTagLibBridge

guard let metadata = try TagLibMetadataExtractor.extractMetadata(from: url) else {
    throw TagLibManagerError.failedToReadWithUnderlying("The bridge did not return a metadata model.")
}
metadata.title = "Bridge Title"
metadata.trackNumber = 1
metadata.totalTracks = 10

try TagLibMetadataManager.writeTagMetadata(
    metadata,
    to: url,
    verification: .none
)
```

`TagLibAudioMetadata` is a writer model for the fields it models. A sparse instance replaces those modeled fields and clears them where the format allows; it is not an omission-safe patch. Native owners outside that model set — including schema-known but unmodeled fields such as FLAC `PERFORMER` and MP4 `©dir`, unknown keys, and private `AUDIOMATOR_*_TEXT`/`TAGLIBAUDIOMETADATA_*_TEXT` provenance — are preserved. On read, the low-level model resolves YEAR and standalone DATE from their native owners on MP4, ID3, Xiph, and APE instead of deriving one from another's engine projection. On write, unchanged scalar projections do not collapse a native MP4 custom-field array or rebuild untouched native date owners. The model is still scalar: it cannot represent every native array or opaque structure, so use selective patches and structured APIs for those edits.

`writeTagMetadata` with `.none` performs no semantic readback; the transaction validates the original audio before staging and the bridge mutation is called directly. Prefer the facade's verified APIs for normal editing. See [Bridge reference](../reference/BRIDGE.md).

## Verification, warnings, and commit status

Verified facade writes compare requested values on the staged copy before rename. A mismatch throws `TagLibManagerError.verificationFailed([String])` and nothing is committed. A successful `MetadataWriteResult.warnings` contains residual container advisories; it does not contain mismatch warnings, because those abort the transaction.

```swift
let result = try TagLibMetadataManager.replaceBasicMetadata(metadata, to: url)
showWarnings(result.warnings)
```

The comparison scope differs by API:

| API | Verified scope |
| --- | --- |
| `applyMetadataPatch` | Requested typed/custom values, unedited visible `PropertyMap` fields, native date/owner absence, ASF native attributes, artwork, number/advisory expectations, and format-aware storage. |
| `applyRawMetadataPatch` | The complete visible `PropertyMap` after the delta. |
| `applyMP4MetadataEditorPatch` | All 15 native editor fields (exact readback types and values), artwork, untouched non-PropertyMap atoms, and the complete visible `PropertyMap` after both deltas. |
| `replaceBasicMetadata` / `updateBasicMetadata` | Basic fields (including MP4-exclusive typed fields where supported), custom values, number/advisory expectations, artwork, and preserved raw values. `.rate` remains read-only. |
| `writeStructuredMetadataWithVerification` | Requested structured collections and properties, including ordered frame values and artwork semantics. |
| `writeTrackNumberText` | Track/disc numbers and text where the container preserves exact text. |
| `writeTagMetadata` | Only the checks in `MetadataWriteVerificationContext`; `.none` checks no metadata values. `expectedTextFields` accepts exact camel-case Low-Level fields such as `title`, `artists`, and `replayGainTrackPeak`; unknown, raw, and Basic-only MP4 keys reject before staging. |
| Direct bridge mutators | Staged-file readability only, not semantic readback. |

A successful write may return `.durable` or `.durabilityUncertain(detail)`. The latter means the rename committed but the final directory sync failed; surface it as a committed state and do not retry blindly. `.durable` means the requested OS-level flush completed, not a hardware or power-loss guarantee.

## Errors

Use the typed errors to distinguish recoverable UI states:

| Error | Typical response |
| --- | --- |
| `TagLibManagerError.unsupportedFormat` | Disable editing for the extension. |
| `TagLibManagerError.fileChanged` | Reload the file and reapply the edit. |
| `TagLibManagerError.hardLinkedFile` | Explain that atomic replacement would split the link; edit a copy. |
| `TagLibManagerError.verificationFailed` | The file was not committed; inspect details and reload. |
| `MetadataPatchValidationError` | Fix the patch before staging. See the complete cases in the [model reference](../reference/MODELS.md#metadatapatchvalidationerror). |
| `MetadataValidationError` | Fix the structured/Basic payload before staging. |
| `RawMetadataPatchError` | Fix keys or values before staging. |
| `MetadataAudioContentError.changed` | Audio changed; reload instead of rebasing. |
| `MetadataAudioContentError.unavailable` | The layout cannot be guarded; require explicit reload. |

`MetadataWriteResult.commitStatus == .durabilityUncertain` is not a failure to commit. Surface it as a committed result with a durability warning.

## Recipes

### Build a read-only inspector

```swift
let metadata = try TagLibMetadataManager.readMetadataResult(from: url)
let rawText = TagLibMetadataManager.bestEffortRawMetadataText(from: url)

titleLabel.text = metadata.title
artistLabel.text = metadata.artist
debugTextView.text = rawText ?? ""
```

### Save user edits and surface warnings

```swift
do {
    let result = try TagLibMetadataManager.replaceBasicMetadata(metadata, to: url)
    showWarnings(result.warnings)
} catch TagLibManagerError.unsupportedFormat {
    showError("This file type cannot be edited.")
} catch TagLibManagerError.verificationFailed(let details) {
    showError("The file was not saved: \(details.joined(separator: "; "))")
} catch {
    showError("The file could not be saved: \(error.localizedDescription)")
}
```

### Preserve multi-value artists

```swift
try TagLibMetadataManager.applyRawMetadataPatch(
    RawMetadataPatch(valuesToSet: ["ARTIST": ["Primary Artist", "Featured Artist"]]),
    to: url
)
```

### Add a typed or custom field

```swift
let patch = MetadataPatch(
    fields: [.catalogNumber: .text("ABC-123")],
    customFields: ["APP_REVIEW_STATE": .text("Approved")]
)

try TagLibMetadataManager.applyMetadataPatch(
    patch,
    to: url,
    expectedVersion: snapshot.fileVersion
)
```

Schema-known keys such as `CATALOGNUMBER` belong in `fields`; `customFields` rejects known keys and aliases so one semantic field cannot be written through two representations.

### Batch edit with per-file error handling

```swift
for url in urls {
    do {
        var metadata = try TagLibMetadataManager.readMetadataResult(from: url)
        metadata.album = "Batch Album"
        _ = try TagLibMetadataManager.replaceBasicMetadata(metadata, to: url)
    } catch TagLibManagerError.verificationFailed(let details) {
        report(url, details)
    } catch {
        report(url, [String(describing: error)])
    }
}
```

## Related references

- [Reading metadata](READING.md) — snapshots, raw and structured reads.
- [Capabilities](CAPABILITIES.md) — declared format and field support.
- [Write semantics](../explanation/PRESERVATION.md) — preservation, verification, erase.
- [Transactions](../explanation/TRANSACTIONS.md) — staging, durability, concurrency.
- [Audio-content continuity](../explanation/AUDIO_CONTENT_CONTINUITY.md) — guarded rebases.
- [Field reference](../reference/FIELDS.md) — keys, native targets, patch constraints.
- [Mapping test acceptance](../operations/MAPPING_TEST_STRATEGY.md) — independent matrices and coverage limits.
