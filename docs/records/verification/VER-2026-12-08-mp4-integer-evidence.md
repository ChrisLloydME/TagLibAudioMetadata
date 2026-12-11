# MP4 integer interoperability evidence — 2026-12-08

| Field | Value |
| --- | --- |
| Record ID | `VER-2026-12-08-mp4-integer-evidence` |
| Type | Verification / evidence |
| Date | 2026-12-08 |
| Status | Final for the evidence scope; implementation pending in R05 |
| Examined revision | `3e132db` on `fix-and-rework`; audit baseline `ff49c1f` (`0.8.4`) |
| Branch | `fix-and-rework` |
| Environment | macOS 27.2.1 arm64; Xcode 27.2; Swift 6.4.2; Python 3.15.2; pinned TagLib 2.3.1-r2; system AVFoundation; ffprobe 9.1 |
| Supersedes | none |
| Superseded by | none |
| Related records | [Gemini audit](../audits/AUD-2026-12-08-gemini-0.8.4.md), [disposition](../reviews/REV-2026-12-08-gemini-0.8.4-disposition.md), [session prompts](../reviews/REV-2026-12-08-gemini-0.8.4-session-prompts.md) |
| Scope | F-10 evidence only. No production code, public contract, test expectation or migration claim was changed in this session. |

## Summary

F-10 is reproduced. The six 4-byte iTunes ID and TV owners (`atID`, `geID`, `cmID`, `sfID`, `tves`, `tvsn`) are written as QuickTime `data` type `21` (`0x15`, big-endian signed integer) in four bytes. Values in `2_147_483_648...4_294_967_295` therefore have the same bytes as a negative signed 32-bit integer. The package's own TagLib-based reader reads them as unsigned and reports the original positive value, but AVFoundation reports the signed value, for example `atID = -2147483648` for `0x80000000` and `atID = -1` for `0xffffffff`. The defect is real external interoperability damage, not an inspection-only artifact.

The 8-byte owners `plID` and `cnID` use data type `21` with an eight-byte payload. AVFoundation reads those positive through `Int64.max` in the constructed samples, so the current 64-bit representation does not show the F-10 failure. Switching the 4-byte owners to type `22` (unsigned) or to an eight-byte type-21 payload is not supported by the evidence: AVFoundation returns raw bytes rather than a number for type `22`, and TagLib 2.3.1 does not read an eight-byte type-21 `atID` correctly.

Recommendation for R05: restrict the MP4 destinations for `atID`, `geID`, `cmID`, `sfID`, `tves` and `tvsn` to `0...Int32.max`, keep `plID`/`cnID` on their existing 64-bit type-21 representation with `0...Int.max`, and do not switch atom codecs. Update the typed, Basic, MP4-editor, low-level and structured validation and the current `UInt32.max` claims/tests together. The adjacent one-byte `stik` signed-wire finding is recorded separately; R05 must either include it or defer it explicitly.

## Source boundary and method

The audit's F-10 samples were reproduced from the committed `testAudioFile.m4a` fixture on disposable copies. No dependency, public signature, fixture or history rewrite occurred. The temporary evidence directory was `.build/r04-evidence/`; it is ignored and is not part of the commit.

The evidence chain was:

1. Write each boundary value through the affected public surface with `applyMetadataPatch`, `applyMP4MetadataEditorPatch`, low-level `writeTagMetadata`, or low-level `writeStructuredMetadata`.
2. Read the resulting `ilst` bytes with the independent [`scripts/inspect-mp4-ilst.py`](../../../scripts/inspect-mp4-ilst.py), which does not use TagLib or the package reader. It reports the item key, `data` type, payload length, hex, signed value and unsigned value.
3. Read the same files with system AVFoundation (`AVURLAsset.loadMetadata(for: .iTunesMetadata)`) and record the metadata identifier and `numberValue`.
4. Cross-check television tags with `ffprobe -show_entries format_tags=episode_sort,season_number`.
5. Compare the byte type to the [Apple QuickTime well-known types table](https://developer.apple.com/documentation/quicktime-file-format/well-known_types) and the pinned TagLib `mp4atom.h` enum.

Representative generation call (from the test target, using the committed fixture):

```swift
let copy = try ContractFixture.copy("m4a")
try TagLibMetadataManager.applyMetadataPatch(
    MetadataPatch(fields: [.itunesArtistID: .integer(Int(UInt32.max))]),
    to: copy
)
```

Representative independent inspection:

```sh
python3 scripts/inspect-mp4-ilst.py .build/r04-evidence/typed-atID-4294967295.m4a
# typed-atID-4294967295.m4a
#   atID: type=21 len=4 hex=ffffffff signed=-1 unsigned=4294967295
```

Representative AVFoundation check:

```swift
import AVFoundation
let asset = AVURLAsset(url: URL(fileURLWithPath: CommandLine.arguments[1]))
for item in try await asset.loadMetadata(for: .iTunesMetadata) {
    print(item.identifier?.rawValue ?? "?", item.numberValue as Any)
}
```

The AVFoundation output for the same file resolved to `itsk/atID value=-1` (`numberValue` was `-1`).

## Field and entry-point matrix

The pinned codec column comes from TagLib's `ItemFactory::nameHandlerMap()` and `NativeMP4Codec`: `plID` and `cnID` are `LongLong`; `atID`, `geID`, `cmID`, `sfID`, `tves` and `tvsn` are `UInt`; `stik` is `Byte`. TagLib's default `renderUInt` writes a four-byte `TypeInteger` (`21`) payload, while `renderLongLong` writes an eight-byte `TypeInteger` payload.

| Field | Atom | Codec width | Current MP4 preflight | Native write entry points | Observed disk encoding |
| --- | --- | --- | --- | --- | --- |
| `itunesAlbumID` | `plID` | `LongLong`, 8 bytes | `0...Int.max` | typed, MP4 editor, low-level full model, structured atoms | type 21, 8 bytes |
| `itunesCatalogID` | `cnID` | `LongLong`, 8 bytes | `0...Int.max` | typed, MP4 editor, low-level full model, structured atoms | type 21, 8 bytes |
| `itunesArtistID` | `atID` | `UInt`, 4 bytes | `0...UInt32.max` | typed, MP4 editor, low-level full model, structured atoms | type 21, 4 bytes |
| `itunesGenreID` | `geID` | `UInt`, 4 bytes | `0...UInt32.max` | typed, MP4 editor, low-level full model, structured atoms | type 21, 4 bytes |
| `itunesComposerID` | `cmID` | `UInt`, 4 bytes | `0...UInt32.max` | typed, MP4 editor, structured atoms | type 21, 4 bytes |
| `itunesCountryID` | `sfID` | `UInt`, 4 bytes | `0...UInt32.max` | typed, MP4 editor, structured atoms | type 21, 4 bytes |
| `tvEpisode` | `tves` | `UInt`, 4 bytes | `0...UInt32.max` | typed, structured atoms | type 21, 4 bytes |
| `tvSeason` | `tvsn` | `UInt`, 4 bytes | `0...UInt32.max` | typed, structured atoms | type 21, 4 bytes |
| `itunesMediaType` | `stik` | `Byte`, 1 byte | `0...255` | typed, MP4 editor, low-level full model, structured atoms | type 21, 1 byte; `128...255` read negative (adjacent finding, not one of F-10's six owners) |

`applyMetadataPatch` is the typed facade. `replaceBasicMetadata` and `updateBasicMetadata` route through the same typed planner, so their effective MP4 limits are the same. Raw `PropertyMap` writes are not an exact native writer for these IDs: the package's exact native path is `StructuredMetadata.mp4Atoms` (with the editor and full-model writers for their exposed subsets).

## On-disk boundary evidence

All six 4-byte owners produced the same payload shape at each boundary. The 8-byte owners were tested separately. Values below were read by the independent inspector.

| Owner width | Requested value | `data` type | Payload | Signed read | Unsigned read |
| --- | --- | --- | --- | --- | --- |
| 4-byte | `2147483647` (`Int32.max`) | `21` | `7fffffff` | `2147483647` | `2147483647` |
| 4-byte | `2147483648` (`Int32.max + 1`) | `21` | `80000000` | `-2147483648` | `2147483648` |
| 4-byte | `4294967295` (`UInt32.max`) | `21` | `ffffffff` | `-1` | `4294967295` |
| 8-byte | `2147483647` | `21` | `000000007fffffff` | `2147483647` | `2147483647` |
| 8-byte | `2147483648` | `21` | `0000000080000000` | `2147483648` | `2147483648` |
| 8-byte | `4294967295` | `21` | `00000000ffffffff` | `4294967295` | `4294967295` |
| 8-byte | `4294967296` | `21` | `0000000100000000` | `4294967296` | `4294967296` |
| 8-byte | `9223372036854775807` (`Int64.max`) | `21` | `7fffffffffffffff` | `9223372036854775807` | `9223372036854775807` |

Independent inspection covered all six 4-byte owners at `UInt32.max`; AVFoundation covered all six at `Int32.max` and `Int32.max + 1`. The 4-byte table rows are therefore representative per-owner results, not a single-atom extrapolation.

Current public acceptance/rejection was also measured:

- The six 4-byte owners accept through `UInt32.max` through typed, editor (where exposed), low-level full model (where exposed) and structured atom paths; `UInt32.max + 1` is rejected on the typed path with the current `integerOutOfRange` maximum of `UInt32.max`.
- `plID` and `cnID` accept through `Int64.max` on the typed and editor paths. The editor and full-model bridge path use the same 8-byte payload. An `atID` full-model write at `UInt32.max` produced the same type-21 four-byte payload as typed and structured writes.
- The package reader reports all of these positive because TagLib's `parseUInt` casts the four bytes back to unsigned. That is why the package's own round trip does not expose F-10.

### Adjacent one-byte media-kind evidence

`stik` is not one of F-10's six owners, but the same signed-wire rule applies to its one-byte type-21 payload. The package currently advertises `0...255` and several tests use `250`/`255`. Independent inspection and AVFoundation read `127` as `127`, but `128` as `-128` and `255` as `-1`. Retagging the same payload as type `22` or type `75` made AVFoundation return raw `NSData`, not a number. This is an adjacent bounded finding: R05 should either include `stik` by narrowing it to `0...127` (known media-kind codes fit) or explicitly defer it with the evidence recorded here. It must not continue to claim that `128...255` is interoperable.

## Independent interpretation

### AVFoundation

AVFoundation exposed all six 4-byte owners and both 8-byte owners under `itsk/<atom>`. The sign rule matched the independent inspector exactly:

| Value written through the package | Atom family | AVFoundation `numberValue` |
| --- | --- | --- |
| `2147483647` | all six 4-byte owners | `2147483647` |
| `2147483648` | all six 4-byte owners | `-2147483648` |
| `4294967295` | all six 4-byte owners | `-1` |
| `2147483648` | `plID`, `cnID` | `2147483648` |
| `4294967296` | `plID`, `cnID` | `4294967296` |
| `Int64.max` | `plID`, `cnID` | `9223372036854775807` |

The typed, MP4-editor and low-level structured/full-model writes produced the same result for the tested owners. This is the decisive measured interop evidence.

### ffprobe

`ffprobe` did not expose `atID`, `geID`, `cmID`, `sfID`, `plID` or `cnID` in `format_tags`. For `tves`/`tvsn` it exposed `episode_sort`/`season_number` but only the low byte of the 32-bit value: `3` read as `3`, `300` read as `44`, `2147483647` read as `255`, `2147483648` read as `0`, and `4294967295` read as `255`. It is therefore not a full-range verifier for these atoms; it is supporting evidence that at least one external consumer does not round-trip the full 32-bit value.

### Alternative codec experiments

These were constructed by rewriting only the `data` type byte (or widening the payload and adjusting the item/container sizes) on otherwise package-produced files. They are experiments, not current package behavior.

- **Type `22` (unsigned) on `atID` or `tves`:** TagLib and the package reader read the value as an unsigned integer, but AVFoundation returned raw `NSData` (`{length = 4, bytes = 0xffffffff}`) rather than a numeric value. Type `22` is therefore not a drop-in fix for AVFoundation compatibility.
- **Eight-byte type `21` on `atID`:** AVFoundation read `2147483648` and `4294967295` correctly, but TagLib 2.3.1 read the same atom as `0`. Supporting this would require a custom MP4 parser for these keys, and the Apple well-known type table defines type `21` as one to four bytes.
- **Type `74` (64-bit signed) on `plID`:** AVFoundation returned raw `NSData` rather than a number, while TagLib read the value. The current eight-byte type-21 form is the form AVFoundation accepts for this atom.

The last two results constrain R05: changing the type code to make the spec table look cleaner is not interoperable with the observed Apple reader. The safer change is to keep the existing 64-bit type-21 representation and narrow the 4-byte owners to the signed 32-bit range.

## Spec and codec basis

- [Apple QuickTime well-known types](https://developer.apple.com/documentation/quicktime-file-format/well-known_types) defines type `21` as “BE Signed Integer … in 1,2,3 or 4 bytes” and type `22` as “BE Unsigned Integer … in 1,2,3 or 4 bytes”. It defines type `74` as a 64-bit signed integer and type `78` as a 64-bit unsigned integer.
- The pinned TagLib `mp4atom.h` enum defines `TypeInteger = 21` and has no `TypeUInt = 22`. Its comment describes type `21` as a signed big-endian integer of 1, 2, 3, 4 or 8 bytes.
- TagLib's `renderUInt` writes `ByteVector::fromUInt(...)` under `TypeInteger`; `renderLongLong` writes `ByteVector::fromLongLong(...)` under `TypeInteger`. `NativeMP4Codec` classifies `atID`/`geID`/`cmID`/`sfID`/`tves`/`tvsn` as `UInt` and `plID`/`cnID` as `LongLong`.

## Current contracts that conflict with the evidence

These are the places R05 must reconcile with the narrower 4-byte limits:

- `MetadataFieldSchema.integerConstraint` exposes `0...Int.max` for Album/Artist/Catalog/Genre and `0...UInt32.max` for Composer/Storefront/TV numbers. The MP4-specific preflight in `MetadataSnapshotPatch.validateInteger` currently allows `UInt32.max` for Artist/Genre and uses the schema maximum for the rest.
- `MetadataFieldSchema.integerConstraint` exposes `0...255` for `.itunesMediaType`; MP4 `stik` uses a one-byte type-21 payload, so `128...255` is negative to AVFoundation.
- `MP4UnsignedDecimalItemMaximum` allows `UInt32.max` for the `UInt` codec and `Int64.max` for `LongLong`, so the low-level full-model writer still accepts the incompatible 4-byte range.
- `ValidateMP4NativeEncoding` allows `Kind::UInt` through `UInt32.max` and `Kind::LongLong` through `Int64.max` for structured atom payloads.
- Tests currently advertise `atID = UInt32.max`, `geID = UInt32.max`, `cnID = Int.max` and reject only above `UInt32.max`; see `MP4ExclusiveFieldTests` and `MP4MetadataEditorTests`.
- `MAPPING_SPEC.md`, `MIGRATION.md`, `STATUS.md` and `WRITE_VALIDATION.md` describe `atID`/`geID` as unsigned 32-bit and advertise `UInt32.max`. Those statements need to change with the implementation, not in this evidence record.

## Recommendation for R05

1. **Restrict the six 4-byte owners to `0...Int32.max`.** Apply the rule consistently to typed `MetadataPatch`, Basic replacement/update through the typed planner, `applyMP4MetadataEditorPatch`, low-level full-model `writeMetadata`, and structured `mp4Atoms` validation for `atID`, `geID`, `cmID`, `sfID`, `tves` and `tvsn`. The Swift surfaces should throw `MetadataPatchValidationError.integerOutOfRange(field:minimum:maximum:actual:)` before staging; the direct structured path may use its existing bridge rejection if a typed error is not available there.
2. **Keep `plID` and `cnID` on eight-byte type 21 with `0...Int.max`.** The observed AVFoundation reads are positive through `Int64.max`, and changing the payload width or type made interoperability worse.
3. **Do not switch to type 22 or to eight-byte type 21 for the 4-byte owners.** Type 22 is read as raw bytes by AVFoundation; eight-byte type 21 is read as zero by TagLib 2.3.1 for these keys. If a future requirement needs the upper `UInt32` half, treat it as a separate codec/parser project with real external samples and an explicit compatibility decision.
4. **Update tests and contracts together.** Replace the `UInt32.max` expectations with `Int32.max` acceptance and `Int32.max + 1` rejection for the six 4-byte owners; retain the `plID`/`cnID` 64-bit boundary tests through `Int64.max`; update `MAPPING_SPEC`, `MIGRATION`, `STATUS`, `WRITE_VALIDATION`, field claims, and any contract-catalog or calibration declarations.
5. **Keep non-MP4 ranges unchanged.** The wider schema range remains valid for ID3/Xiph/APE text-backed destinations, which were not part of F-10.
6. **Decide the adjacent `stik` boundary.** Either narrow MP4 `stik` to `0...127` in the same change and update its tests/docs, or record an explicit deferral. The measured signed-wire behavior makes the current `0...255` claim unsubstantiated for external readers.
7. **Add independent wire evidence to the regression.** Use `scripts/inspect-mp4-ilst.py` or an equivalent independent oracle to assert `data type == 21` and payload width/bytes at `Int32.max` and `Int32.max + 1`; do not rely only on package readback. AVFoundation checks are valuable external evidence but should not be a mandatory gate on non-Apple hosts.

## Measured, inferred and unverified

| Class | Statement |
| --- | --- |
| Measured | Current typed, editor, full-model and structured writes produce type-21 four-byte payloads for the six 4-byte owners; AVFoundation reports the signed value; `plID`/`cnID` type-21 eight-byte payloads read positive through `Int64.max`; type 22/74 and eight-byte type-21 alternatives behave as described above; the adjacent one-byte `stik` payload reads signed above 127; ffprobe truncates TV tags to the low byte. |
| Inferred | Other external readers, including Windows store tooling and non-Apple MP4 implementations, are likely to interpret type-21 four-byte payloads as signed because that is the QuickTime type definition. This is not a measured claim for those readers. |
| Unverified | No externally produced M4A with an upper-half `atID`/`geID`/`cmID`/`sfID`/`tves`/`tvsn` was available; all samples were constructed from the committed fixture. iOS-device AVFoundation, Music.app, Windows tools, and long-term store behavior were not run. The 8-byte type-21 form for `plID`/`cnID` is observed with macOS AVFoundation but is outside the Apple page's general 1–4-byte type-21 description; no real store file was used to confirm it. |

## Reproduction notes

The committed independent inspector is [`scripts/inspect-mp4-ilst.py`](../../../scripts/inspect-mp4-ilst.py):

```sh
python3 scripts/inspect-mp4-ilst.py .build/r04-evidence/typed-atID-2147483647.m4a
python3 scripts/inspect-mp4-ilst.py .build/r04-evidence/typed-atID-2147483648.m4a
python3 scripts/inspect-mp4-ilst.py .build/r04-evidence/typed-atID-4294967295.m4a
python3 scripts/inspect-mp4-ilst.py .build/r04-evidence/typed-plID-9223372036854775807.m4a
```

The generated files are not committed. Recreate them with a temporary Swift executable linked against the package products, or with a disposable test that calls the same public APIs and copies the resulting files to `.build/r04-evidence/`. The external checks are macOS-only:

```sh
ffprobe -v error -show_entries format_tags=episode_sort,season_number \
  -of default=noprint_wrappers=1 \
  .build/r04-evidence/typed-tves-300.m4a
```

The AVFoundation probe is a temporary Swift file; it uses `AVURLAsset.loadMetadata(for: .iTunesMetadata)` and prints each item's `identifier.rawValue` and `numberValue`.

## References

- [F-10 in the archived Gemini audit](../audits/AUD-2026-12-08-gemini-0.8.4-source.txt)
- [F-10 disposition](../reviews/REV-2026-12-08-gemini-0.8.4-disposition.md)
- [R04 session prompt](../reviews/REV-2026-12-08-gemini-0.8.4-session-prompts.md#r04-mp4-integer-evidence)
- [Apple QuickTime well-known types](https://developer.apple.com/documentation/quicktime-file-format/well-known_types)
- [Independent MP4 ilst inspector](../../../scripts/inspect-mp4-ilst.py)
