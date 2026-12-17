# Reading metadata

This guide is task-oriented. Signatures are in the [manager API](../reference/API.md), value types in the [model reference](../reference/MODELS.md), and field mappings in the [field reference](../reference/FIELDS.md). The source code remains authoritative.

## Choose a read layer

| Need | Start with | What it returns |
| --- | --- | --- |
| Common tags for a library or editor | `readBasicSnapshot` or `readMetadataResult` | Normalized `BasicMetadata`, optionally a version token. |
| All views from one observed revision | `readSnapshot` | Basic, raw `PropertyMap`, structured collections, and a version. |
| Exact visible `PropertyMap` keys and arrays | `rawMetadataResult` | `RawMetadataDump`. Does not build structured inspector models. |
| ID3 frames, MP4 atoms, ASF attributes, artwork, lyrics, comments | `readStructuredMetadataResult` | `StructuredMetadata`. |
| An optimistic revision token | `fileVersion` or a snapshot | `MetadataFileVersion`. |
| A guarded audio/continuity token | `readSnapshot(from:includingAudioContent:)` | Snapshot plus optional `MetadataAudioContentIdentity`. |

`BasicMetadata` is a projection, not a lossless document. If the UI does not expose a field, do not assume a Basic round trip preserves it. Use a snapshot and a patch when preservation matters.

## Read Basic metadata

```swift
import TagLibAudioMetadata

let url = URL(fileURLWithPath: "/path/to/song.flac")

do {
    let metadata = try TagLibMetadataManager.readMetadataResult(from: url)
    print(metadata.title)
    print(metadata.artist)
    print(metadata.duration)
} catch TagLibManagerError.unsupportedFormat {
    // Missing extension or a format the bridge does not register.
} catch TagLibManagerError.failedToReadWithUnderlying(let detail) {
    // The selected parser could not open or validate the file.
    print(detail)
}
```

`readMetadataResult` makes one extraction call and rejects a file whose observed identity changes during the read. It requests all bridge projections internally because Basic date and MP4 fields are resolved from exact native data; it does not return `RawMetadataDump` or `StructuredMetadata` and does not construct the public structured inspector model.

Optional readers collapse every failure to `nil`:

```swift
if let metadata = TagLibMetadataManager.bestEffortMetadata(from: url) {
    print(metadata.album)
}
```

Use a best-effort reader only when losing the error is intentional. Typed `TagLibManagerError` cases usually tell the UI what to do next.

### Read Basic metadata with a version token

```swift
let snapshot = try TagLibMetadataManager.readBasicSnapshot(from: url)
show(snapshot.metadata)

let version = snapshot.fileVersion
// Pass version to a later write to reject a stale edit.
```

`readBasicSnapshot` does not return structured inspector models, but like `readMetadataResult` it still derives them internally. It is the right loader for a Basic editor that needs a version token.

## Read a comprehensive snapshot

```swift
let snapshot = try TagLibMetadataManager.readSnapshot(from: url)

print(snapshot.basic.title)
print(snapshot.raw.properties)
print(snapshot.structured.artwork)
print(snapshot.structured.id3v2Frames)
print(snapshot.structured.id3v2MajorVersion as Any)
```

`readSnapshot` obtains Basic, raw, and structured projections in one extraction call and rejects a file that changes during extraction. The public `MetadataSnapshot.fileVersion` is optional; `readSnapshot` populates it, but callers must unwrap it. `readBasicSnapshot` returns the non-optional token. A snapshot is semantic, not a byte-exact native archive. Unknown or opaque native records may be summarized, and leaving them out of a patch does not necessarily reconstruct their bytes.

`snapshot.numberingInventory` derives track/disc components and legacy provenance from the snapshot's raw and structured metadata without reopening the file, and carries the snapshot's captured file version when available. See [Recover legacy totals explicitly](WRITING.md#recover-legacy-totals-explicitly).

For an MP4 metadata editor, use `snapshot.editableMP4Fields` alongside `snapshot.raw.properties`. It exposes all 15 writable non-PropertyMap native MP4 atoms: Album/Artist/Catalog/Genre/Composer/Storefront IDs (`plID`, `atID`, `cnID`, `geID`, `cmID`, `sfID`), Media Type (`stik`), Purchase Date (`purd`), iTunes Account (`apID`), HD Video (`hdvd`), Store Description (`sdes`), Explicit advisory (`rtng`), Director (`©dir`), Publisher (`©pub`), and Conductor (`©con`). A row with no atom represents an absent field that the editor can add. Present zero, false, and legacy advisory codes remain visible as stored; read-only `rate` stays inspection-only in `structured.mp4Atoms`. An existing same-name freeform stays in the raw properties and has its own edit target. See [Edit native MP4 fields and raw properties together](WRITING.md#edit-native-mp4-fields-and-raw-properties-together).

When an MP4 file stores both a native owner and a registered iTunes freeform alias, the native owner supplies the semantic value: `©pub` over `LABEL`/`PUBLISHER`, `plID` over `ITUNESALBUMID`, `rtng` over `ITUNESADVISORY`/`ADVISORY`/`EXPLICITCONTENT`/`EXPLICIT`, `©grp` over `CONTENTGROUP`, `©wrk` over `WORK`, `©enc` over `ENCODEDBY`, and `©too` over `ENCODERSETTINGS`/`ENCODING`. Aliases are read only when the native owner is absent. Alias name matching is case-insensitive; a usable exact registered spelling (a `stringList` with at least one non-blank value) wins over a case variant, registered alias order breaks ties between usable exact spellings, and the first matching usable atom in native item order wins otherwise. Blank aliases and non-text/opaque aliases are skipped and do not hide a later candidate. A present native `rtng` wins even when its code is unknown, in which case `explicitAdvisoryRawValue` preserves the code instead of substituting a known alias. Reads never rewrite, normalize, or remove an atom, and structured reads retain each atom's exact key.

## Read raw metadata

```swift
let dump = try TagLibMetadataManager.rawMetadataResult(from: url)

for property in dump.properties {
    print(property.key, property.values)
}

for frame in dump.id3v2Frames {
    print(frame.description ?? "", frame.value)
}
```

`RawPropertyEntry.value` is a joined display projection; `values` is authoritative for cardinality. `schema` links a property key to the field registry when known. `shouldDisplayAsMultiValue` is a UI hint based on schema mappings and qualified prefixes. Raw properties are sorted case-insensitively by key. Treat YEAR and DATE as independent keys: the engine may project DATE from a native YEAR-like owner, so a raw map alone does not prove which native slot stores a value.

`bestEffortRawMetadataText` returns copyable diagnostic text:

```swift
if let text = TagLibMetadataManager.bestEffortRawMetadataText(from: url) {
    print(text)
}
```

The bridge's MP4 ItemMap section formats items by their native types. For example, `trkn = 3/12` shows both track components, `cpil = true` shows a Boolean, and large integers retain their full decimal value.

The `covr` line shows the cover count followed by each image's size in bytes, in item order. For example, `covr = <CoverArt: 2 images, 1200 bytes, 840 bytes>`. When the file has no `covr` item, the section omits that line. Use `readStructuredMetadataResult` to access the artwork data.

Raw ID3v2 frame summaries are populated for the extraction paths that request them. Containers such as MP4, ASF, FLAC, Ogg, APE, DSD, and tracker formats may expose structured collections instead. Do not assume `id3v2Frames` is populated for every file.

## Read structured metadata

```swift
let structured = try TagLibMetadataManager.readStructuredMetadataResult(from: url)

for frame in structured.id3v2Frames {
    print(frame.frameID, frame.type, frame.values)
}

for atom in structured.mp4Atoms {
    print(atom.key, atom.type, atom.values)
}

for warning in structured.warnings {
    print("Structured read warning:", warning)
}
```

Structured collections are container-specific. A format may populate `properties` only, or may expose frames/atoms/attributes, artwork, lyrics, comments, or warnings. Do not assume every collection is populated for every file.

`id3v2MajorVersion` reports the observed primary ID3 tag version. It is `nil` when ID3v2 is absent from the primary surface, including FLAC with a legacy ID3 tag. For WAV, the ID3v2 year takes precedence when present; otherwise Basic reads the RIFF INFO `ICRD` year. For MPEG (`ID3v2 > APEv2 > ID3v1`) and TrueAudio (`ID3v2 > ID3v1`), reads use the single highest-priority non-empty tag, so a non-empty ID3v2 tag never leaks absent fields or years from secondary APEv2 or ID3v1 tags, while ID3v1-only MPEG/TrueAudio and APEv2-only MPEG fall back consistently. Use the observed version before offering independent date edits because an existing ID3v2.3 tag is read-only for those fields even when extension-level capability reports ID3v2 support. MP4 Basic reads resolve Content Group and Movement Number/Count from their native owners.

For legacy-only MPEG (MP3, MP2 or raw AAC), ID3v1 supplies only the year. The Raw PropertyMap retains TagLib's `DATE` spelling for the ID3v1 year. APEv2 supplies its literal YEAR and DATE independently, including a DATE without a YEAR. When FLAC falls back to an ID3v2.4 tag, TDRC supplies the year; for an embedded ID3v2.3 tag, literal TYER and TDAT supply year and date. The Structured ID3 version describes the primary ID3 write surface. FLAC keeps Xiph as its write surface.

Direct `CTagLibBridge` reads follow the same ownership rule for dates: on MP4, ID3, Xiph, and APE they resolve YEAR and standalone DATE from their native owners and leave an owner absent when it is absent. The low-level model is scalar, so it is not a full-fidelity view of multi-value native arrays. Use `readSnapshot`, raw value arrays, or structured collections when cardinality matters. See [Bridge reference](../reference/BRIDGE.md).

For ID3v2 text frames, `values` is the ordered native string list; `value` is a display projection. Canonical native frames (such as `TPUB`, `TPE3`, `TSRC`, `UFID`, and `TRCK`/`TPOS`/`MVIN` with slash totals) take precedence over synonymous `TXXX` aliases regardless of physical frame order; aliases fall back only when the canonical frame or slash total is absent. `TXXX.description` identifies the user-text frame and is not duplicated into `values`. Basic and Low-Level scalar TXXX fields join all payload values with `", "`; an empty payload yields no custom scalar. Raw and structured value arrays remain authoritative. `APIC`, `COMM`, and `USLT` are returned in the dedicated `artwork`, `comments`, and `lyrics` collections rather than `id3v2Frames`.

Opaque ID3 frames are returned with `type == "unknown"` and are inspection-only. Omit them from a write payload; supplying one throws `MetadataValidationError.unsupportedID3v2FrameType`.

ASF Basic and Low-Level scalar custom fields aggregate repeated Unicode attributes in native order with `"; "`. Registered native dates, MusicBrainz, AcoustID and MusicIP fields are available through their modeled properties. `StructuredMetadata.asfAttributes` retains the exact attribute names, individual values, language, and stream context. ReplayGain track and album peaks project from their native ASF attributes on read, while ReplayGain gain attributes have no registered ASF native target in the mapping matrix and remain accessible through custom fields and `asfAttributes`.

## Capture a file version

```swift
let version = try TagLibMetadataManager.fileVersion(at: url)
```

A version captures device, inode, size, link count, modification time, and status-change time for an observed regular file. It is an optimistic token, not a lock or content hash. See [Transactions](../explanation/TRANSACTIONS.md) for how versions are checked during a write.

## Extraction options

The bridge exposes `basic`, `raw`, `structured`, `propertyMap`, and `rawFrames` option bits. The facade selects them for you:

| Call | Options | Notes |
| --- | --- | --- |
| `readSnapshot` | all | Basic, raw, structured. |
| `readMetadataResult` / `readBasicSnapshot` | all | Basic returned; raw/structured derived internally. |
| `rawMetadataResult` | raw | Visible PropertyMap and raw frame summaries. |
| `readStructuredMetadataResult` | structured | Structured collections. |

Direct bridge clients can pass a custom mask to `TagLibMetadataExtractor.metadataProjections(for:options:)`. The bridge `All` option is `NSUIntegerMax`. There is no separate public facade options type. A zero mask validates the same parser/audio credibility and returns no views for a valid file; invalid inputs still fail. Requesting `.propertyMap` alone returns `raw` with properties; `.rawFrames` alone returns `raw` with frames; `.raw` includes both. See [Bridge reference](../reference/BRIDGE.md).

## Audio-content continuity

Opt-in audio identities help distinguish a metadata-only conflict from replaced audio:

```swift
let baseline = try TagLibMetadataManager.readSnapshot(
    from: url,
    includingAudioContent: true
)

guard let originalAudio = baseline.audioContentIdentity else {
    // Unsupported layout or absent identity: require explicit reload.
    return
}
```

A nil identity never establishes continuity. Supported layouts include FLAC (including ID3v2-prefixed files), MPEG audio, MP4 AAC/ALAC, Ogg Vorbis/Opus, and single-data-chunk WAVE/AIFF/AIFF-C; see [Audio-content continuity](../explanation/AUDIO_CONTENT_CONTINUITY.md) for layout requirements and exclusions.

## Errors

| Error | Typical response |
| --- | --- |
| `TagLibManagerError.unsupportedFormat` | Disable reading for the extension. |
| `TagLibManagerError.invalidFile` | The URL is not a regular file or is a final symlink. |
| `TagLibManagerError.failedToReadWithUnderlying` | The parser could not open or validate the file; surface the detail. |
| `TagLibManagerError.fileChanged` | The file changed during a snapshot read; reload. |
| `MetadataAudioContentError.unavailable` | The layout cannot be guarded; do not infer continuity. |

Diagnostic and Low-Level readers require an existing regular file. FIFOs, sockets, and other nonregular paths are rejected before parser selection and before acquiring the process-wide TagLib guard, so an Ogg-named FIFO cannot block an unrelated read.

## Related references

- [Writing metadata](WRITING.md) — patches, raw deltas, Basic replacement, structured writes, erase.
- [Capabilities](CAPABILITIES.md) — declared format and field support.
- [Manager API](../reference/API.md) and [model reference](../reference/MODELS.md) — exact declarations.
- [Transactions](../explanation/TRANSACTIONS.md) — version, staging, and concurrency semantics.
- [Mapping test acceptance](../operations/MAPPING_TEST_STRATEGY.md) — independent readback matrices and coverage limits.

Native FLAC and Ogg FLAC can declare an unknown sample count in STREAMINFO. Recovery scans the encoded audio once per extraction. It validates complete frame structure and residual coding, checks the header CRC-8 and frame CRC-16, and calculates `duration` from the frame sample counts. Like normal TagLib FLAC metadata reads, recovery leaves full PCM sample decoding and STREAMINFO MD5 verification to audio decoders. Invalid framing rejects snapshots and metadata writes that require a valid snapshot. [RFC 9639 §9](https://www.rfc-editor.org/rfc/rfc9639.html#section-9)

For Ogg FLAC, the identification packet must occupy the beginning-of-stream page on its own. Audio-frame validation streams one page at a time and checks page checksums, packet continuation, and granule progression. Duration accounts for any nonzero starting granule as an offset. Ogg metadata packets use TagLib's normal packet reader.
