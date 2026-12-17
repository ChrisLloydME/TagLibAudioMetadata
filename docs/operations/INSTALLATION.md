# Installation and binary distribution

The package consumes an immutable, checksum-pinned TagLib 2.3.1 dynamic XCFramework. It has no source, static, Homebrew, or system-library fallback.

This page applies to version `0.8.7` and to the tagged releases it supersedes. Version `0.8.7` includes mapping contract 2.2 behavior, the `0.7.1` through `0.7.3` corrections, the `0.8.0` breaking API cleanup, public write-contract repairs and contract test system, the `0.8.1` numbering repairs, the `0.8.2` MP4 diagnostic formatting fix, the `0.8.3` Store ID validation fix, the `0.8.4` MP4 editor and byte-preserving write work, the `0.8.5` ownership, write-boundary and reader corrections, the `0.8.6` snapshot numbering inventory, FLAC unknown sample-count support, exact MP4 removals, pinned-directory commits and expanded audio-content identity coverage, and the `0.8.7` unknown-sample-count FLAC duration recovery and stream-wide frame/Ogg validation. It uses TagLib 2.3.1-r3; the r3 archive adds deployment and supported-platform metadata to its iOS framework slices. The mapping contract ID is unchanged. Use the [migration guide](MIGRATION.md) when comparing behavior across releases, including the [0.8.6-to-0.8.7 changes](MIGRATION.md#migrating-from-0-8-6-to-0-8-7).

## Add the package

Depend on the Swift facade for normal application code. This version range selects the newest compatible tagged release:

```swift
.package(
    url: "https://github.com/ChrisLloydME/TagLibAudioMetadata.git",
    from: "0.8.7"
)

.product(name: "TagLibAudioMetadata", package: "TagLibAudioMetadata")
```

The `0.8.7` release notes describe the delta from `0.8.6`; see the [changelog](../../CHANGELOG.md). Because `0.8.7` recovers duration and tightens frame and Ogg page validation for unknown-sample-count FLAC streams, review the [migration actions](MIGRATION.md#migrating-from-0-8-6-to-0-8-7) before upgrading. Consumers coming from `0.8.5` should also read the [0.8.6 migration](MIGRATION.md#migrating-from-0-8-5-to-0-8-6); consumers coming from `0.8.4` the [0.8.5 ownership and r3 migration](MIGRATION.md#migrating-from-0-8-4-to-0-8-5); consumers coming from `0.8.3` the [0.8.4 MP4 editor migration](MIGRATION.md#migrating-from-0-8-3-to-0-8-4), consumers coming from `0.8.2` the [0.8.3 Store ID migration](MIGRATION.md#migrating-from-0-8-2-to-0-8-3), consumers coming from `0.8.1` the [0.8.2 diagnostic migration](MIGRATION.md#migrating-from-0-8-1-to-0-8-2), consumers coming from `0.8.0` the [0.8.1 numbering migration](MIGRATION.md#migrating-from-0-8-0-to-0-8-1), and consumers coming from `0.7.x` the [0.8.0 removals](MIGRATION.md#migrating-from-0-7-3-to-0-8-0). To evaluate work newer than the latest tag, opt in explicitly:

```swift
.package(
    url: "https://github.com/ChrisLloydME/TagLibAudioMetadata.git",
    branch: "main"
)
```

For reproducible evaluation, select the exact revision instead of a branch name. Branch dependencies move over time. Use them only for evaluation or coordinated integration; production dependencies should use a tagged version range or an exact release. The repository assigns a release version only in the release commit; untagged work after `0.8.7` has none. The `0.8.7` release keeps the r3 binary and carries the behavior changes described in [Migration](MIGRATION.md#migrating-from-0-8-6-to-0-8-7); later branch work may differ.

Targets that directly use `TagLibMetadataExtractor` or `TagLibAudioMetadata` must declare the low-level product explicitly:

```swift
.product(name: "TagLibAudioMetadataLowLevel", package: "TagLibAudioMetadata")
```

```swift
import CTagLibBridge
```

The facade does not re-export bridge declarations. See [Bridge reference](../reference/BRIDGE.md) for the low-level API and [Compatibility and migration](MIGRATION.md) for the 0.4 to 0.5 product split.

## Products and modules

| Product | Module | Use |
| --- | --- | --- |
| `TagLibAudioMetadata` | `TagLibAudioMetadata` | Normal application code: models, typed patches, reads, writes, capability queries. |
| `TagLibAudioMetadataLowLevel` | `CTagLibBridge` | Direct Objective-C bridge use. Requires an explicit product dependency and import. |

`CTagLibBridgeInternalAPI` is a package-internal target used by the facade and tests. It is not a library product; do not depend on it.

## Requirements

| Requirement | Value |
| --- | --- |
| Swift tools | 6.4 |
| macOS | 13.0 or later |
| iOS | 16.0 or later |
| C++ standard | GNU C++20, configured by `Package.swift` |
| Network | Required on first resolution to fetch the pinned binary release |

## Binary identity

The artifact depends on the release boundary. `from: "0.8.7"`, `from: "0.8.6"` and `from: "0.8.5"` resolve the r3 artifact; `0.8.4` resolves r2.

| Boundary | Binary release | SwiftPM checksum |
| --- | --- | --- |
| `0.8.7` tag | `taglib-binary-2.3.1-r3` | `91412f2b444baee4069a37eb38250d195e45e8a0ee629b50d437aa9fc2864aa5` |
| `0.8.6` tag | `taglib-binary-2.3.1-r3` | `91412f2b444baee4069a37eb38250d195e45e8a0ee629b50d437aa9fc2864aa5` |
| `0.8.5` tag | `taglib-binary-2.3.1-r3` | `91412f2b444baee4069a37eb38250d195e45e8a0ee629b50d437aa9fc2864aa5` |
| `0.8.4` tag | `taglib-binary-2.3.1-r2` | `d7a36b2492266a17fcd97bd776cd841d9fc85275270bc0c3cb9621395b3178c7` |

| Field | Value |
| --- | --- |
| Upstream | TagLib `v2.3.1` |
| Commit | `54ae7d8ac45755e286a5c574280f48d5bef93aef` |
| utf8cpp commit | `819011bb01628fe1aa2f1da9f2c842a48fd5680b` |
| Asset | `TagLibAudioMetadataTagLib-2.3.1-apple-dynamic.xcframework.zip` |
| Framework | `TagLibAudioMetadataTagLib.framework` |
| Install name | `@rpath/TagLibAudioMetadataTagLib.framework/TagLibAudioMetadataTagLib` |
| Bundle identifier | `com.chrislloyd.taglibaudiometadata.taglib` |

The asset contains the TagLib and utf8cpp license texts and generated headers. SwiftPM validates the entire ZIP against the manifest checksum before use. The single source of binary identity for rebuilds is `scripts/taglib-binary-version.env`.

## Supported slices

| Destination | Architectures | Minimum OS |
| --- | --- | --- |
| macOS | `arm64`, `x86_64` | 13.0 |
| iOS device | `arm64` | 16.0 |
| iOS Simulator | `arm64`, `x86_64` | 16.0 |

The r3 archive contains `MinimumOSVersion` and `CFBundleSupportedPlatforms` (`iPhoneOS` or `iPhoneSimulator`) in each iOS framework `Info.plist`. The macOS slice records `LSMinimumSystemVersion` and `CFBundleSupportedPlatforms` (`MacOSX`). The `0.8.4` r2 artifact did not carry these keys. The build script validates the keys, deployment targets, SDK and platform names, bundle versions, and slice architectures after packaging.

## Embedding and signing

The selected slice is a dynamic framework. SwiftPM supplies it to the linker, but the final app or archive must embed and sign `TagLibAudioMetadataTagLib.framework`. In Xcode, inspect the application target's Frameworks, Libraries, and Embedded Content and select **Embed & Sign** when Xcode has not inferred it.

Validate an archive or app, not only a package test bundle:

```sh
otool -L /path/to/executable
codesign --verify --deep --strict /path/to/App.app
```

The executable should reference the namespaced install name above. A generic `@rpath/TagLib.framework/TagLib` indicates that an old or conflicting artifact was linked.

## Network and offline builds

The release asset is public. For command-line environments where SwiftPM tries stored GitHub credentials, use:

```sh
swift build --disable-keychain --disable-netrc
```

After SwiftPM has cached the verified artifact, ordinary offline builds can use that cache. For controlled offline distribution, mirror the exact ZIP and update the URL only if the mirrored bytes retain the manifest checksum; any byte change needs a new checksum and immutable release revision.

## Rebuild and publish

Rebuild all slices from an unmodified exact checkout with:

```sh
scripts/build-taglib-xcframework.sh --replace
```

Or reuse an already verified checkout:

```sh
scripts/build-taglib-xcframework.sh \
  --source-dir /path/to/taglib-v2.3.1 \
  --replace
```

The script fixes source revisions, build options, deployment targets, and architectures and rejects source-tree modifications. Toolchain metadata and ZIP timestamps mean rebuilds are reproducible by source/configuration, not promised byte-for-byte. Publish a new release revision, calculate its SwiftPM checksum, then update `Package.swift`; never replace an existing asset in place.

The `Binary Release` workflow validates the tag/commit relationship, artifact layout, licenses, slices, deployment targets, module map, install names, and bundle identity before publication.

## Diagnostics

| Symptom | Check |
| --- | --- |
| Resolution failure | Confirm the public release URL is reachable and retry with `--disable-keychain --disable-netrc`. |
| Checksum mismatch | Clear the affected SwiftPM artifact cache and confirm the manifest points at the immutable release asset. Do not bypass verification. |
| Link collision or duplicate symbols | Inspect `otool -L` and the process image list for another TagLib. The namespaced framework prevents filename and install-name collisions, but not C++ symbol interposition between different TagLib implementations. |
| Launch-time library error | Ensure the namespaced framework is embedded, signed, and reachable through the app's `LC_RPATH` entries. |
| Missing low-level module | Add the `TagLibAudioMetadataLowLevel` product and `import CTagLibBridge`; do not depend on an implementation target by name. |

## Related documents

- [Bridge reference](../reference/BRIDGE.md)
- [Testing and consumers](TESTING.md)
- [Third-party notices](THIRD_PARTY_NOTICES.md)
- [Compatibility and migration](MIGRATION.md)
- [Architecture](../explanation/ARCHITECTURE.md)
