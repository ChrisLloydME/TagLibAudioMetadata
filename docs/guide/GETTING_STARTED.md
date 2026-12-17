# Getting started

`TagLibAudioMetadata` reads, edits, verifies, and erases audio metadata on macOS and iOS. A Swift facade wraps an Objective-C++ bridge to a checksum-pinned TagLib 2.3.1 XCFramework. This guide takes you from package resolution to a first read and a first verified patch.

Version `0.8.7` (2026-12-17) is the latest published release. It recovers `BasicMetadata.duration` from validated audio frames and Ogg page/granule continuity for unknown-sample-count native FLAC and Ogg FLAC streams; read [Migration](../operations/MIGRATION.md#migrating-from-0-8-6-to-0-8-7) before upgrading from `0.8.6`. Version `0.8.6` added `MetadataSnapshot.numberingInventory` and expanded opt-in encoded audio-content identity while accepting FLAC unknown sample counts, verifying exact MP4 semantic removals, preferring canonical freeforms in Basic reads and pinning transaction commits to the validated parent directory; read [that section](../operations/MIGRATION.md#migrating-from-0-8-5-to-0-8-6) when coming from `0.8.5`. Version `0.8.5` moved the pinned binary to TagLib 2.3.1-r3 and changed tag ownership, legacy promotion, write validation, preservation, erase and reader behavior; read [that section](../operations/MIGRATION.md#migrating-from-0-8-4-to-0-8-5) when coming from `0.8.4`. Version `0.8.4` added `MetadataSnapshot.editableMP4Fields` and `applyMP4MetadataEditorPatch`, and MP4 saves preserve untouched `ilst` atoms byte-for-byte or reject before commit; read [that section](../operations/MIGRATION.md#migrating-from-0-8-3-to-0-8-4) when coming from `0.8.3`. Version `0.8.3` corrected Store ID validation and preservation; read [that section](../operations/MIGRATION.md#migrating-from-0-8-2-to-0-8-3) when coming from `0.8.2`. Version `0.8.2` fixed MP4 diagnostic formatting; read [that section](../operations/MIGRATION.md#migrating-from-0-8-1-to-0-8-2) when coming from `0.8.1`. Version `0.8.1` changed numbering behavior; read [that section](../operations/MIGRATION.md#migrating-from-0-8-0-to-0-8-1) when coming from `0.8.0`. Version `0.8.0` (tag `9e986eb`) was explicitly breaking: compatibility-only API was removed, so if you are upgrading from `0.7.x`, also read [that section](../operations/MIGRATION.md#migrating-from-0-7-3-to-0-8-0). Mapping contract 2.2 was introduced in `0.7.0`; `0.7.1` to `0.7.3` added date/ownership, native-mapping and state-preservation repairs; `0.8.0` added write-contract validation, selective I/O and the contract test system; `0.8.1` added automatic number resolution, explicit-zero intent and opaque-recovery rejection; `0.8.2` fixed MP4 diagnostic formatting; `0.8.3` corrected Store ID validation and preservation; `0.8.4` added the native MP4 editor and byte-preserving `ilst` replay; `0.8.5` moved to the r3 binary and added authoritative tag ownership and the post-`0.8.4` write, erase and reader corrections; `0.8.6` added the snapshot numbering inventory, FLAC unknown sample counts, exact MP4 semantic removals, pinned-directory commits and expanded audio-content identity coverage; `0.8.7` adds stream-wide validation and duration recovery for unknown-sample-count native FLAC and Ogg FLAC.

## Requirements

| Requirement | Value |
| --- | --- |
| Swift tools | 6.4 |
| macOS | 13.0 or later |
| iOS | 16.0 or later |
| C++ standard | GNU C++20, configured by `Package.swift` |
| Network | Required on first resolution to fetch the pinned binary release |

The TagLib binary is a dynamic framework. The final app or archive must embed and sign `TagLibAudioMetadataTagLib.framework` and resolve `@rpath/TagLibAudioMetadataTagLib.framework/TagLibAudioMetadataTagLib`. See [Installation](../operations/INSTALLATION.md).

## Add the package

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

If your code names `TagLibAudioMetadata`, `TagLibMetadataExtractor`, `TagLibExplicitAdvisory`, or `TagLibMetadataExtractionOptions`, also declare the low-level product and import its module:

```swift
.product(name: "TagLibAudioMetadataLowLevel", package: "TagLibAudioMetadata")
```

```swift
import CTagLibBridge
```

The facade does not re-export bridge declarations. `CTagLibBridgeInternalAPI` is a package-internal target and is not a supported dependency.

## Read one coherent snapshot

Use a snapshot when the editor needs the normalized fields, raw `PropertyMap`, and structured container view from one observed revision:

```swift
import TagLibAudioMetadata

let url = URL(fileURLWithPath: "/path/to/song.flac")
let snapshot = try TagLibMetadataManager.readSnapshot(from: url)

print(snapshot.basic.title)
print(snapshot.raw.properties)
print(snapshot.structured.artwork)
```

`readSnapshot` rejects a file that changes during extraction. It is a semantic snapshot, not a byte-exact native archive: opaque native records may be summarized, and leaving them out of a write does not promise byte-for-byte reconstruction.

If you only need common fields and a version token, use `readBasicSnapshot`. It returns Basic metadata and a `MetadataFileVersion`; it does not return the structured model, although it still derives it internally for exact native dates and MP4 atom identities.

```swift
let focused = try TagLibMetadataManager.readBasicSnapshot(from: url)
let version = focused.fileVersion
```

## Apply a verified patch

`MetadataPatch` is omission-safe: only fields present in the patch change.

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

Rules worth knowing before the first write:

- Fields absent from the patch are unchanged; `.remove` is the explicit deletion request.
- `.text("")`, `.values([])`, and empty array elements are validation errors, not deletion aliases.
- Do not mix typed track/disc fields with `numberText` for the same pair in one patch; different pairs may be combined.
- Verification mismatches throw before commit; a successful result carries only residual container advisories.
- `.year` is the YEAR field. The ambiguous typed `.date` YEAR alias has been removed.
- `.standaloneDate`, `.releaseDate`, and `.originalReleaseDate` are independent fields. `BasicMetadata.date` carries the standalone DATE projection.
- Existing ID3v2.3 tags reject independent date edits. Inspect `StructuredMetadata.id3v2MajorVersion` before enabling those controls.
- Unrelated edits preserve existing native date owners and their arrays. In particular, do not round-trip a scalar `BasicMetadata` date through an unrelated save and assume that proves the native collection was preserved; the writer retains it, but the scalar model cannot display the full state.
- Track/disc edits resolve omitted components automatically: explicit value first, then the canonical native sibling, then unambiguous legacy evidence. `5/0` means an explicit zero and is never replaced by the old total. See [Writing metadata](WRITING.md#track-disc-and-formatted-number-text).
- On MP4, typed `.comment` and `.lyrics` patches write the native `©cmt`/`©lyr` atoms. The structured `comments`/`lyrics` collections are a different surface and are rejected on MP4 (and ASF) before staging.

See [Writing metadata](WRITING.md) for the complete patch, raw, Basic, structured, and erase surface.

## Check capabilities before enabling controls

```swift
let capability = try TagLibMetadataManager.probeFile(at: url)
print(capability.supportLevel)
print(capability.writeSupport(for: .artwork))
```

`probeFile` validates readability with the selected parser; it does not test POSIX write permission, ACLs, disk space, or sandbox access. Use `capability(forExtension:)` for declared-format discovery when no file exists yet. `writeSupport` is a declared capability, not a typed-write promise; inspect the field schema and the format limits when a control depends on a particular field. See [Capabilities](CAPABILITIES.md).

## Choose the next document

| Task | Start here |
| --- | --- |
| Read Basic, raw, or structured metadata | [Reading metadata](READING.md) |
| Apply typed, raw, Basic, or structured writes | [Writing metadata](WRITING.md) |
| Decide whether a format or field is supported | [Capabilities](CAPABILITIES.md), [Formats](../reference/FORMATS.md) |
| Understand preservation and verification | [Write semantics](../explanation/PRESERVATION.md) |
| Understand staging, durability, and locking | [Transactions](../explanation/TRANSACTIONS.md) |
| Distinguish metadata-only conflicts from replaced audio | [Audio-content continuity](../explanation/AUDIO_CONTENT_CONTINUITY.md) |
| Look up signatures or value types | [Manager API](../reference/API.md), [Model reference](../reference/MODELS.md) |
| Look up a field key or native target | [Field reference](../reference/FIELDS.md) |
| Install, embed, and sign the framework | [Installation](../operations/INSTALLATION.md) |
