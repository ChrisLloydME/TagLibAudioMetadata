# Installation and binary distribution

The package consumes an immutable, checksum-pinned TagLib 2.3.1 dynamic XCFramework. It has no source, static, Homebrew, or system-library fallback.

This page applies to version `0.8.4` and to the tagged releases it supersedes. Version `0.8.4` includes mapping contract 2.2 behavior, the `0.7.1` through `0.7.3` corrections, the `0.8.0` breaking API cleanup, public write-contract repairs and contract test system, the `0.8.1` numbering repairs, the `0.8.2` MP4 diagnostic formatting fix, the `0.8.3` Store ID validation fix, and the `0.8.4` MP4 editor and byte-preserving write work. The TagLib binary identity is unchanged from `0.7.3`. Use the [migration guide](MIGRATION.md) when comparing behavior across releases.

## Add the package

Depend on the Swift facade for normal application code. This version range selects the newest compatible tagged release:

```swift
.package(
    url: "https://github.com/ChrisLloydME/TagLibAudioMetadata.git",
    from: "0.8.4"
)

.product(name: "TagLibAudioMetadata", package: "TagLibAudioMetadata")
```

The `0.8.4` release notes describe the delta from `0.8.3`; see the [changelog](../../CHANGELOG.md). Because `0.8.4` adds the native MP4 editor and changes MP4 preservation, review the [migration actions](MIGRATION.md#migrating-from-0-8-3-to-0-8-4) before upgrading. Consumers coming from `0.8.2` should also read the [0.8.3 Store ID migration](MIGRATION.md#migrating-from-0-8-2-to-0-8-3); consumers coming from `0.8.1` should read the [0.8.2 diagnostic migration](MIGRATION.md#migrating-from-0-8-1-to-0-8-2), consumers coming from `0.8.0` the [0.8.1 numbering migration](MIGRATION.md#migrating-from-0-8-0-to-0-8-1), and consumers coming from `0.7.x` the [0.8.0 removals](MIGRATION.md#migrating-from-0-7-3-to-0-8-0). To evaluate work newer than the latest tag, opt in explicitly:

```swift
.package(
    url: "https://github.com/ChrisLloydME/TagLibAudioMetadata.git",
    branch: "main"
)
```

For reproducible evaluation, select the exact revision instead of a branch name. Branch dependencies move over time. Use them only for evaluation or coordinated integration; production dependencies should use a tagged version range or an exact release. The repository assigns a release version only in the release commit; untagged `main` work has none.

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

| Field | Value |
| --- | --- |
| Upstream | TagLib `v2.3.1` |
| Commit | `54ae7d8ac45755e286a5c574280f48d5bef93aef` |
| utf8cpp commit | `819011bb01628fe1aa2f1da9f2c842a48fd5680b` |
| Release | `taglib-binary-2.3.1-r2` |
| Asset | `TagLibAudioMetadataTagLib-2.3.1-apple-dynamic.xcframework.zip` |
| SwiftPM checksum | `d7a36b2492266a17fcd97bd776cd841d9fc85275270bc0c3cb9621395b3178c7` |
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

The binary build recipe writes `MinimumOSVersion` and `CFBundleSupportedPlatforms` (`iPhoneOS` or `iPhoneSimulator`) into each iOS framework `Info.plist`, and `LSMinimumSystemVersion` plus `CFBundleSupportedPlatforms` (`MacOSX`) into the macOS plist. The script validates those keys, the deployment targets, `DTPlatformName`, `DTSDKName`, bundle versions, and slice architectures after packaging. A published artifact must be rebuilt by the maintainer before these keys appear in the package's pinned download.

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
