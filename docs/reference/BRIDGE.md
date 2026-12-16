# Public Objective-C bridge

The `TagLibAudioMetadataLowLevel` product exposes `CTagLibBridge`, a Foundation-only Objective-C surface implemented in Objective-C++. Use it when an application needs a bridge capability that the Swift facade does not wrap, or when building a non-Swift consumer. For normal Swift editing, prefer the facade: it adds validation, semantic readback verification, and the omitting patch APIs.

The public header is `Sources/CTagLibBridge/include/TagLibMetadataExtractor.h`. C++ types, TagLib headers, in-place mutation primitives, and the same-entry coordinator are not part of this product. `CTagLibBridgeInternalAPI` is an internal target used by the facade and tests; it is not a library product.

## Product and import

```swift
// Package.swift target dependency
.product(name: "TagLibAudioMetadataLowLevel", package: "TagLibAudioMetadata")
```

```swift
import CTagLibBridge
```

The facade product does **not** re-export bridge declarations. A target that names `TagLibAudioMetadata`, `TagLibMetadataExtractor`, `TagLibExplicitAdvisory`, or `TagLibMetadataExtractionOptions` must also depend on the low-level product.

## Transaction behavior

Every public bridge mutator follows the same staging transaction as the facade:

1. standardize the destination file URL, split parent and basename, pin the parent directory with `O_RDONLY | O_DIRECTORY | O_CLOEXEC`, and resolve the destination with `fstatat(AT_SYMLINK_NOFOLLOW)` without following a final symbolic link;
2. reject a non-regular file, a setuid/setgid file, and a hard-linked file;
3. validate that the original is a readable audio file;
4. copy it to a sibling temporary file from the validated source descriptor with `fclonefileat(CLONE_ACL)` or an exclusive `openat` plus `fcopyfile(COPYFILE_ALL)`;
5. run the mutation on the temporary file;
6. validate that the temporary file is still readable;
7. request `F_FULLFSYNC` (or `fsync` where the filesystem rejects it) relative to the pinned directory;
8. recheck the parent path, staged entry and destination version with descriptor-relative checks, then atomically `renameat` within the pinned directory;
9. sync the already-open pinned parent directory.

A failure before rename leaves the destination untouched and removes the temporary file under the pinned directory. A parent-directory sync failure after rename is reported as `TagLibMetadataTransactionErrorCodeCommittedButDurabilityUncertain` (`9110`) in the `TagLibMetadataExtractor` domain. Other transaction failures use implementation codes in `TLBridgeTransactions.mm`: `9100` missing or non-file URL, `9101` non-regular or symlink destination, `9102` unreadable or invalid audio, `9108` destination, staged file or parent resolution changed before commit, `9109` parent directory open failure other than a missing path, `9111` hard link, `9112` privilege bit or invalid coordination input, and `9113` Objective-C exception. Only `9110` is a public enum constant. Writes that would empty primary MPEG or TrueAudio ID3v2, FLAC XiphComment, or APE-family APEv2 while preserving a non-empty secondary tag are rejected by the in-place save guard with code `9291`; the facade rejects earlier with its typed error. Surface-specific error codes apply to ID3v2.3 destinations: full-model `writeMetadata` returns `9261`, direct raw/structured/number bridge writes return `9290`, and the in-place path returns `9291`. A primary ID3v2.2 tag returns `9291` from the bridge surfaces; an existing ID3v2.3 TrueAudio tag uses the same surface-specific 9261/9290/9291 split. FLAC writes target Xiph and preserve both secondary ID3 tags byte for byte. APE-family writes leave the legacy ID3v1 footer intact. The mutation is already visible for `9110`; do not blindly retry it.

The bridge does not perform the facade's semantic readback comparison. It validates staged readability only. A public bridge write with no facade verification cannot prove that a requested value persisted, that an omitted field was preserved, or that a native tag round-tripped byte for byte. See [Transactions](../explanation/TRANSACTIONS.md).

## `TagLibAudioMetadata` model

`TagLibAudioMetadata` is the writer/reader model used by `extractMetadata(from:)`, `writeMetadata(_:to:)`, and `writeTagMetadata(_:to:verification:expectedVersion:)`. It is a full writer payload for the fields the bridge maps, not an omission-safe patch. A sparse instance clears mapped fields where the container permits it; read the current values first if a partial edit is intended.

Properties are nullable `NSString *` unless marked numeric or Boolean.

| Group | Properties |
| --- | --- |
| Core | `title`, `artist`, `album`, `albumArtist`, `composer`, `genre`, `year`, `standaloneDate`, `contentGroup`, `artists`, `comment` |
| Numbering | `trackNumber`, `totalTracks`, `discNumber`, `totalDiscs`, `trackNumberText`, `discNumberText` |
| Audio properties | `duration`, `bitrate`, `sampleRate`, `channels`, `bitDepth`, `codec` |
| Artwork | `artworkData`, `artworkMimeType`, `removeArtwork` |
| Advisory | `explicitAdvisory`, `explicitAdvisoryRawValue`, `explicitContent` |
| Additional | `bpm`, `compilation`, `copyright`, `lyrics`, `label`, `isrc`, `encodedBy`, `encoderSettings` |
| Sorting | `sortTitle`, `sortArtist`, `sortAlbum`, `sortAlbumArtist`, `sortComposer` |
| Dates | `releaseDate`, `originalReleaseDate` |
| Personnel | `conductor`, `remixer`, `producer`, `engineer`, `lyricist` |
| Descriptive | `subtitle`, `grouping`, `movement`, `mood`, `language`, `musicalKey` |
| MusicBrainz and identifiers | `musicBrainzArtistId`, `musicBrainzAlbumId`, `musicBrainzAlbumArtistId`, `musicBrainzTrackId`, `musicBrainzReleaseGroupId`, `musicBrainzReleaseTrackId`, `musicBrainzWorkId`, `acoustId`, `acoustIdFingerprint`, `musicIpPuid` |
| ReplayGain | `replayGainTrack`, `replayGainAlbum`, `replayGainTrackPeak`, `replayGainAlbumPeak` |
| Media type | `mediaType` |
| iTunes | `itunesAlbumId`, `itunesArtistId`, `itunesCatalogId`, `itunesGenreId`, `itunesMediaType`, `itunesPurchaseDate`, `itunesNorm`, `itunesSmpb` |
| Release | `releaseType`, `releaseStatus`, `catalogNumber`, `barcode`, `releaseCountry`, `artistType`, `asin`, `originalAlbum`, `originalArtist`, `discSubtitle`, `work`, `movementNumber`, `movementCount` |
| Custom | `customFields` (`NSDictionary<NSString *, NSString *> *`) |

`artworkMimeType` is the declared media type for `artworkData`; readers normalize common values and may infer a type from magic bytes when the container omits it. `removeArtwork` is a write instruction, not a readable property: set it to clear the picture collection.

The full-model bridge writer updates the primary picture and preserves secondary pictures. An explicit Swift Basic replacement uses the [single-image Basic contract](../guide/WRITING.md#artwork).

`explicitContent` is a read-only Boolean projection. Reading `YES` means `.explicit`; it cannot represent absence or not-explicit. Set `explicitAdvisory` explicitly for the four-state model. The lossy Boolean setter has been removed.

The bridge model exposes Album, Artist, Catalog and Genre Store IDs as strings. `writeMetadata(_:to:)` parses decimal IDs using the [native MP4 atom ranges](MAPPING_SPEC.md#6-mp4-exclusive-and-gated-matroska-identities). For additional MP4 fields such as director, composer and country IDs, TV fields and related Booleans, use the facade or structured APIs.

`year` is complete stored text and may contain a date. `standaloneDate` is the independent DATE slot; `releaseDate` and `originalReleaseDate` are separate. On read, the bridge resolves YEAR and standalone DATE from their native owners on MP4, ID3, Xiph, and APE and does not populate one from another's engine projection. On write, it selects the version-appropriate ID3 date frame and writes MP4 `©day`; it never truncates Year to four characters. Existing ID3v2.3 tags are read-only for independent date edits through the typed and Basic facade paths; public direct raw, structured and number bridge writes to concrete v2.3 tags reject with error code `9290`, including non-date mutations, because those entry points cannot enforce facade preservation. Full-model Basic bridge replacement rejects with `9261`; explicit wipe remains an intentional removal operation. The check runs again on the staged copy before mutation. Use verified facade deltas for supported unrelated edits. `explicitAdvisoryRawValue` carries an unknown native advisory code while `explicitAdvisory` remains `.unspecified`.

`writeTagMetadata(_:to:verification:expectedVersion:)` accepts `expectedTextFields` only for the exact camel-case fields represented by this Low-Level model and `textFieldValue`, including `title`, `artist`, `artists`, `encodedBy`, `encoderSettings`, `replayGainTrack`, and `replayGainTrackPeak`. Unknown keys, raw PropertyMap keys such as `TITLE`, and Basic-only MP4 fields are rejected with `MetadataValidationError.unsupportedVerificationTextField` before staging. The model is scalar. It does not expose native value arrays or native ownership provenance for every key, and an unchanged scalar `customFields` value does not authorize collapsing an existing MP4 freeform array. Use the facade's patch/structured APIs when exact native cardinality matters. The bridge's full-model ASF writer also routes `customFields` to native Unicode attributes, but it writes the exact supplied key: unlike the facade patch, it does not reconcile existing case aliases or provide semantic readback verification.

The package-internal `CTagLibBridgeInternalAPI` exposes the in-place mutation and preflight helpers used by the facade and tests, including full-model, track-number, raw and structured writes, number-pair application, wipe, same-entry coordination, MP4 atom mapping/validation, ASF validation, tracker-comment projection, WAV INFO preflight, and native text-key deltas. `applyNativeTextKeyValuesInPlace(_:removingKeys:to:)` addresses exact Xiph/APE text keys and ASF attributes; it is not the ID3 structured-frame writer. None of these declarations is part of the public Low-Level product.

## Constants and options

| Declaration | Values |
| --- | --- |
| `TagLibMetadataErrorDomain` | `"TagLibMetadataExtractor"` |
| `TagLibMetadataTransactionErrorCodeCommittedButDurabilityUncertain` | `9110` |
| `TagLibExplicitAdvisory` | `TagLibExplicitAdvisoryUnspecified = 0`, `TagLibExplicitAdvisoryClean = 1`, `TagLibExplicitAdvisoryExplicit = 2`, `TagLibExplicitAdvisoryNotExplicit = 3` |
| `TagLibMetadataExtractionOptions` | `TagLibMetadataExtractionOptionBasic = 1 << 0`, `TagLibMetadataExtractionOptionRaw = 1 << 1`, `TagLibMetadataExtractionOptionStructured = 1 << 2`, `TagLibMetadataExtractionOptionPropertyMap = 1 << 3`, `TagLibMetadataExtractionOptionRawFrames = 1 << 4`, `TagLibMetadataExtractionOptionAll = NSUIntegerMax` |

`TagLibMetadataExtractionOptions` is an `NS_OPTIONS` mask. A mask with no recognized bits retains the same selected-parser/audio-credibility validation and yields an empty result dictionary for a valid file. Invalid input still fails. Unrequested Basic tag/custom/artwork extraction and structured collections are skipped. The bridge's `All` is `NSUIntegerMax`; there is no separate public facade options type.

## Selectors

The table uses the Swift-imported names; the Objective-C selector column is the ABI spelling declared in the header.

| Swift name | Objective-C selector | Result |
| --- | --- | --- |
| `extractMetadata(from:)` | `extractMetadataFromURL:error:` | Basic `TagLibAudioMetadata` model. |
| `metadataProjections(for:)` | `metadataProjectionsForURL:error:` | Basic, raw, and structured projections from one extraction call (equivalent to `All`). |
| `metadataProjections(for:options:)` | `metadataProjectionsForURL:options:error:` | Requested subset of `basic`, `raw`, and `structured`. |
| `writeMetadata(_:to:)` | `writeMetadata:toURL:error:` | Transactional full-model write. |
| `writeTrackNumberText(_:discNumberText:to:)` | `writeTrackNumberText:discNumberText:toURL:error:` | Formatted track/disc text write; `nil` leaves a pair unchanged and an empty string removes it. |
| `writeTrackNumber(_:totalTracks:padWidth:to:)` | `writeTrackNumber:totalTracks:padWidth:toURL:error:` | Numeric track write with optional zero padding; zero clears the number or total, and both zero clear the pair. |
| `writeRawPropertyMap(_:to:)` | `writeRawPropertyMap:toURL:error:` | Whole-map visible `PropertyMap` replacement with single values. |
| `writeRawPropertyMapValues(_:to:)` | `writeRawPropertyMapValues:toURL:error:` | Whole-map replacement with value arrays. |
| `structuredMetadata(for:)` | `structuredMetadataForURL:error:` | Container-aware structured projection. |
| `writeStructuredMetadata(_:to:)` | `writeStructuredMetadata:toURL:error:` | Structured mutation; omitted collections are preserved. |
| `wipeMetadata(from:)` | `wipeMetadataFromURL:error:` | Native metadata-container wipe where TagLib supports stripping; FLAC also removes native PICTURE blocks. |
| `rawMetadata(for:)` | `rawMetadataForURL:error:` | Property-map/frame dictionary. |
| `dumpMetadataText(from:)` | `dumpMetadataTextFromURL:error:` | Human-readable diagnostic text. See [raw metadata output](../guide/READING.md#read-raw-metadata). |
| `isSupportedFormat(_:)` | `isSupportedFormat:` | Declared readable-extension lookup. |
| `isWritableFormat(_:)` | `isWritableFormat:` | Declared writable-extension lookup. |
| `supportedExtensions()` | `supportedExtensions` | All registered extensions in registry order. |
| `writableExtensions()` | `writableExtensions` | Extensions of writable families in registry order. |
| `formatCapability(for:)` | `formatCapabilityForExtension:` | Capability dictionary for an extension. |
| `formatCapabilities()` | `formatCapabilities` | Capability dictionaries for every family. |
| `knownMetadataPropertyKeys()` | `knownMetadataPropertyKeys` | Prefixless property keys known to the bridge schema. |
| `metadataFieldMappings()` | `metadataFieldMappings` | Ordered canonical/alias/container mapping dictionaries. |

Read methods require an existing regular file. Nonregular paths are rejected before parser selection and before the process-wide TagLib guard. Tracker modules reject explicit track and disc number writes.

### Projection keys

`metadataProjections(for:options:)` returns a dictionary whose keys depend on the requested mask:

| Requested bits | Top-level keys |
| --- | --- |
| `.basic` | `basic` |
| `.raw`, `.propertyMap`, or `.rawFrames` | `raw` |
| `.structured` | `structured` |
| Any combination | The union of the applicable keys |

Requesting `.propertyMap` alone returns `raw` with `properties` and an empty `id3v2Frames` array. Requesting `.rawFrames` alone returns `raw` with `id3v2Frames` and an empty `properties` array. Requesting `.raw` includes both. `.structured` also requests the visible property map internally, but its result is reported under `structured.properties`.

The bridge also exposes `TagLibMetadataExtractionOptionAll = NSUIntegerMax`. A request with no recognized bits still performs parser and audio-credibility validation and returns an empty dictionary for a valid file; it does not build metadata views.

```text
properties:   NSArray<NSDictionary<NSString *, NSObject *> *>
              keys: key, value (joined display), values (authoritative array), count
id3v2Frames:  NSArray<NSDictionary<NSString *, NSObject *> *>
              keys: id, value, optional description, optional language
```

`structured` contains `properties`, `id3v2Frames`, `mp4Atoms`, `asfAttributes`, `artwork`, `lyrics`, `comments`, `warnings`, and `id3v2MajorVersion`. The version is a read evidence value (zero is normalized to nil by the facade), not a conversion request. The exact dictionaries are the ones consumed by `StructuredMetadata` in the facade; see the [model reference](MODELS.md).

## Thread safety and process boundaries

All selectors that enter TagLib are serialized internally by a process-wide recursive mutex. Calls are safe from multiple threads, including for different files, but parser/mutation intervals execute one at a time. Foundation objects populated while traversing live TagLib objects are constructed inside that interval.

Transaction filesystem work (copy, flush, rename) runs outside the TagLib mutex. Same-entry transactions are serialized by a per-directory-entry lock shared with the facade. Coordination is process-local: an external process can still change the destination between the final identity check and rename. The package does not create lock files or advisory file locks. See [Transactions](../explanation/TRANSACTIONS.md).

The framework is namespaced, but TagLib C++ symbols are still exported. Do not load another incompatible TagLib implementation into the same process.

## Diagnostics

Set `TAGLIBAUDIOMETADATA_DEBUG` to `1`, `true`, `yes`, or `on` before the process starts to enable bridge logging. The output is troubleshooting output, not a stable format.

## Related references

- [manager API](API.md) — Swift surface and model types.
- [field reference](FIELDS.md) — property and container mappings.
- [Transactions](../explanation/TRANSACTIONS.md) — staging, durability, and concurrency.
- [Installation](../operations/INSTALLATION.md) — low-level product and framework embedding.
