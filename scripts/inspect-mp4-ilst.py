#!/usr/bin/env python3
"""Inspect MP4 `udta/meta/ilst` item and data atom encodings.

This is a read-only diagnostic. It does not use TagLib or the package reader,
so it can distinguish an on-disk integer width/type from the package's own
round-trip projection. It is intentionally limited to the iTunes `ilst` shape
used by the MP4 integer interoperability evidence.
"""

from __future__ import annotations

import argparse
import json
import os
import struct
import sys
from typing import Iterator, Optional, Sequence


class BoxError(ValueError):
    pass


def boxes(data: bytes, start: int, end: int) -> Iterator[tuple[str, int, int, int]]:
    pos = start
    while pos + 8 <= end:
        size = struct.unpack(">I", data[pos : pos + 4])[0]
        kind = data[pos + 4 : pos + 8].decode("latin1")
        header = 8
        if size == 1:
            if pos + 16 > end:
                raise BoxError(f"truncated extended box at {pos}")
            size = struct.unpack(">Q", data[pos + 8 : pos + 16])[0]
            header = 16
        elif size == 0:
            size = end - pos
        if size < header or pos + size > end:
            raise BoxError(f"box {kind!r} size {size} exceeds parent at {pos}")
        yield kind, pos, pos + header, pos + size
        pos += size
    if pos != end:
        raise BoxError(f"unconsumed bytes in {start}..{end}")


def find_path(data: bytes, path: Sequence[str]) -> Optional[tuple[int, int]]:
    start, end = 0, len(data)
    for index, name in enumerate(path):
        match = None
        for kind, _box_start, payload_start, payload_end in boxes(data, start, end):
            if kind == name:
                match = (payload_start, payload_end)
                break
        if match is None:
            return None
        start, end = match
        if name == "meta":
            start += 4  # version/flags
    return start, end


def utf8_payload(data: bytes, start: int, end: int) -> str:
    if end - start < 4:
        raise BoxError("freeform header shorter than its flags")
    try:
        return data[start + 4 : end].decode("utf-8")
    except UnicodeDecodeError as error:
        raise BoxError(f"freeform header is not UTF-8: {error}") from error


INTEGER_TYPES = frozenset({21, 22, 65, 66, 67, 74, 75, 76, 77, 78})


def integer_view(data_type: int, payload: bytes) -> tuple[Optional[int], Optional[int]]:
    if data_type not in INTEGER_TYPES or not payload or len(payload) > 8:
        return None, None
    return int.from_bytes(payload, "big", signed=True), int.from_bytes(payload, "big")


def parse_ilst(path: str, max_payload: int) -> dict:
    with open(path, "rb") as handle:
        data = handle.read()
    ilst = find_path(data, ("moov", "udta", "meta", "ilst"))
    if ilst is None:
        return {"file": path, "items": []}

    items = []
    for kind, _box_start, payload_start, payload_end in boxes(data, *ilst):
        key = kind
        if kind == "----":
            mean = name = None
            for child, _child_start, child_payload, child_end in boxes(
                data, payload_start, payload_end
            ):
                if child == "mean":
                    mean = utf8_payload(data, child_payload, child_end)
                elif child == "name":
                    name = utf8_payload(data, child_payload, child_end)
            key = f"----:{mean}:{name}"

        values = []
        for child, _child_start, child_payload, child_end in boxes(
            data, payload_start, payload_end
        ):
            if child != "data":
                continue
            if child_end - child_payload < 8:
                raise BoxError(f"{key} data atom is shorter than type/locale")
            data_type, locale = struct.unpack(">II", data[child_payload : child_payload + 8])
            payload = data[child_payload + 8 : child_end]
            signed, unsigned = integer_view(data_type, payload)
            shown = payload[:max_payload]
            values.append(
                {
                    "type": data_type,
                    "locale": locale,
                    "bytes": len(payload),
                    "hex": shown.hex(),
                    "truncated": len(payload) > len(shown),
                    "signed": signed,
                    "unsigned": unsigned,
                }
            )
        items.append({"key": key, "data": values})
    return {"file": path, "items": items}


def print_human(result: dict) -> None:
    print(os.path.basename(result["file"]))
    for item in result["items"]:
        for value in item["data"]:
            hex_value = value["hex"] + ("..." if value["truncated"] else "")
            print(
                f"  {item['key']}: type={value['type']} len={value['bytes']} "
                f"hex={hex_value} signed={value['signed']} unsigned={value['unsigned']}"
            )


def main(argv: Optional[Sequence[str]] = None) -> int:
    parser = argparse.ArgumentParser(
        description="Inspect MP4 ilst item/data atom types and integer payloads."
    )
    parser.add_argument("files", nargs="+", help="MP4/M4A files to inspect")
    parser.add_argument("--json", action="store_true", help="emit a JSON array")
    parser.add_argument(
        "--max-payload",
        type=int,
        default=32,
        help="maximum payload bytes shown per data atom (default: 32)",
    )
    args = parser.parse_args(argv)
    if args.max_payload < 0:
        parser.error("--max-payload must be non-negative")

    results = []
    try:
        for path in args.files:
            results.append(parse_ilst(path, args.max_payload))
    except (OSError, BoxError) as error:
        print(f"inspect-mp4-ilst: {error}", file=sys.stderr)
        return 1

    if args.json:
        print(json.dumps(results, indent=2))
    else:
        for result in results:
            print_human(result)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
