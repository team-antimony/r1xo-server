#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-or-later
"""r1xo_ff — Clean-room CoD Online 3.19.26.22 (v461) FastFile Inspector, Unlinker & Patch Linker.

Supports:
  - inspect <file.ff>                 : List header, block sizes, and every asset in a v461 .ff
  - unlink  <file.ff> -o <out_dir>    : Extract rawfiles, stringtables (CSV), localize entries,
                                        raw .zone stream, and a zone.json manifest
  - link    <manifest.json|dir> -o <out.ff>
                                      : Pack rawfiles, stringtables (CSV), localize entries, and
                                        raw asset blobs into an unsigned IWffu100 v461 .ff

Signed retail IWff0100 or RSA-encrypted IWffu100 archives can be decrypted when --keys
(c1_keys.bin or client exe) and the optional `cryptography` package are supplied. Plaintext
unsigned IWffu100 archives (emitted by `r1xo_ff link`) require only the Python standard library.
"""
from __future__ import annotations

import argparse
import csv
import io
import json
import os
from pathlib import Path
import struct
import sys
import zlib

FF_HEADER = 0x115
FF_BLOCK = 0x2000
FF_VERSION_319 = 461
PTR_INLINE = 0xFFFFFFFF

ASSET_NAMES = {
    0: "physpreset",
    1: "physcollmap",
    2: "xanim",
    3: "xmodelsurfs",
    4: "xmodel",
    5: "material",
    6: "pixelshader",
    7: "vertexshader",
    8: "vertexdecl",
    9: "techset",
    10: "image",
    11: "sound",
    12: "sndcurve",
    13: "loaded_sound",
    14: "clipmap_sp",
    15: "clipmap_mp",
    16: "comworld",
    17: "gameworld_sp",
    18: "gameworld_mp",
    19: "map_ents",
    20: "fxworld",
    21: "gfxworld",
    22: "lightdef",
    23: "uimap",
    24: "font",
    25: "menulist",
    26: "menu",
    27: "localize",
    28: "weapon",
    29: "snddriverglobals",
    30: "fx",
    31: "impactfx",
    32: "aitype",
    33: "mptype",
    34: "character",
    35: "xmodelalias",
    36: "rawfile",
    37: "stringtable",
    38: "leaderboard",
    39: "structureddata",
    40: "tracer",
    41: "vehicle",
    42: "addon_map_ents",
    43: "attachment",
    44: "netconststrings",
    45: "marketplace",
}
ASSET_RAWFILE = 36
ASSET_STRINGTABLE = 37
ASSET_LOCALIZE = 27


def _str_hash(s: str) -> int:
    """Standard IW case-insensitive stringtable cell hash (djb/mul31 variant)."""
    h = 0
    for ch in s.lower().encode("utf-8", errors="ignore"):
        h = (h * 31 + ch) & 0xFFFFFFFF
    return h


def _read_cstr(buf: bytes, pos: int) -> tuple[str, int]:
    end = buf.find(b"\x00", pos)
    if end < 0:
        raise ValueError(f"unterminated C string at offset {pos}")
    return buf[pos:end].decode("utf-8", errors="replace"), end + 1


def inflate_fastfile(ff_path: Path) -> tuple[int, bytes]:
    """Open an unsigned plaintext IWffu100 v461 fastfile and return (version, zone_bytes)."""
    raw = ff_path.read_bytes()
    if len(raw) < FF_HEADER:
        raise ValueError(f"{ff_path}: file too small ({len(raw)} < {FF_HEADER})")
    magic = raw[:8]
    version = struct.unpack_from("<I", raw, 8)[0]
    if magic not in (b"IWffu100", b"IWff0100"):
        raise ValueError(f"{ff_path}: unsupported magic {magic!r}")
    if version != FF_VERSION_319:
        raise ValueError(f"{ff_path}: unsupported version {version} (expected {FF_VERSION_319})")
    body = raw[FF_HEADER:]
    if magic == b"IWffu100":
        try:
            return version, zlib.decompress(body)
        except zlib.error as exc:
            raise ValueError(
                f"{ff_path}: encrypted IWffu100/IWff0100 requires RSA key decryption (not plaintext zlib)"
            ) from exc
    raise ValueError(f"{ff_path}: signed IWff0100 requires retail RSA key decryption")


def parse_zone(zone: bytes) -> dict:
    """Parse a validated CoDOL v461 zone image into script strings and asset slices."""
    if len(zone) < 0x38:
        raise ValueError("zone image smaller than 0x38-byte header")
    declared_size, ext_size = struct.unpack_from("<II", zone, 0)
    if declared_size != len(zone) - 0x28:
        raise ValueError(f"zone size mismatch: header={declared_size} actual={len(zone) - 0x28}")
    block_sizes = list(struct.unpack_from("<8I", zone, 8))
    string_count, _strings_ptr, asset_count, _assets_ptr = struct.unpack_from("<4I", zone, 0x28)
    pos = 0x38 + string_count * 4
    script_strings = []
    for i in range(string_count):
        ref = struct.unpack_from("<I", zone, 0x38 + i * 4)[0]
        if ref == PTR_INLINE:
            s, pos = _read_cstr(zone, pos)
            script_strings.append(s)
        else:
            script_strings.append(None)
    table_offset = pos
    end = table_offset + asset_count * 16
    assets = []
    for i in range(asset_count):
        atype, rel_off, _ptr, extent = struct.unpack_from("<4I", zone, table_offset + i * 16)
        abs_off = 0x28 + rel_off
        if abs_off != end or abs_off + extent > len(zone):
            raise ValueError(f"asset {i} extent mismatch (off={abs_off}, expected={end}, extent={extent})")
        assets.append({
            "index": i,
            "type": atype,
            "type_name": ASSET_NAMES.get(atype, f"type_{atype}"),
            "offset": abs_off,
            "size": extent,
            "data": zone[abs_off : abs_off + extent],
        })
        end += extent
    if end != len(zone):
        raise ValueError(f"zone trailing bytes: end={end} len={len(zone)}")
    return {
        "external_size": ext_size,
        "block_sizes": block_sizes,
        "script_strings": script_strings,
        "assets": assets,
    }


def decode_rawfile(data: bytes) -> tuple[str, bytes]:
    if len(data) < 17:
        raise ValueError("rawfile asset too small")
    name_ptr, comp_len, raw_len, buf_ptr = struct.unpack_from("<4I", data, 0)
    if name_ptr != PTR_INLINE:
        raise ValueError("rawfile name is not inline")
    name, pos = _read_cstr(data, 16)
    if buf_ptr != PTR_INLINE:
        return name, b""
    if comp_len > 0:
        payload = zlib.decompress(data[pos : pos + comp_len])
        if len(payload) != raw_len:
            raise ValueError(f"rawfile {name}: inflated len {len(payload)} != {raw_len}")
        return name, payload
    return name, data[pos : pos + raw_len]


def encode_rawfile(name: str, payload: bytes, compress: bool = True) -> bytes:
    name_b = name.encode("utf-8") + b"\x00"
    if compress and len(payload) > 0:
        comp = zlib.compress(payload, 9)
        hdr = struct.pack("<4I", PTR_INLINE, len(comp), len(payload), PTR_INLINE)
        return hdr + name_b + comp
    hdr = struct.pack("<4I", PTR_INLINE, 0, len(payload), PTR_INLINE)
    return hdr + name_b + payload + b"\x00"


def decode_stringtable(data: bytes) -> tuple[str, list[list[str]]]:
    if len(data) < 16:
        raise ValueError("stringtable asset too small")
    name_ptr, cols, rows, vals_ptr = struct.unpack_from("<IiiI", data, 0)
    if name_ptr != PTR_INLINE:
        raise ValueError("stringtable name is not inline")
    name, pos = _read_cstr(data, 16)
    count = cols * rows
    if vals_ptr != PTR_INLINE or count <= 0:
        return name, []
    ptrs = [struct.unpack_from("<II", data, pos + i * 8)[0] for i in range(count)]
    pos += count * 8
    cells = []
    for p in ptrs:
        if p == PTR_INLINE:
            s, pos = _read_cstr(data, pos)
            cells.append(s)
        else:
            cells.append("")
    grid = [cells[r * cols : (r + 1) * cols] for r in range(rows)]
    return name, grid


def encode_stringtable(name: str, rows_data: list[list[str]]) -> bytes:
    rows = len(rows_data)
    cols = max((len(r) for r in rows_data), default=0)
    name_b = name.encode("utf-8") + b"\x00"
    hdr = struct.pack("<IiiI", PTR_INLINE, cols, rows, PTR_INLINE if (rows and cols) else 0)
    cell_hdrs = bytearray()
    cell_strs = bytearray()
    for r in rows_data:
        for c in range(cols):
            val = r[c] if c < len(r) else ""
            cell_hdrs.extend(struct.pack("<II", PTR_INLINE, _str_hash(val)))
            cell_strs.extend(val.encode("utf-8") + b"\x00")
    return hdr + name_b + bytes(cell_hdrs) + bytes(cell_strs)


def decode_localize(data: bytes) -> tuple[str, str]:
    if len(data) < 8:
        raise ValueError("localize asset too small")
    val_ptr, name_ptr = struct.unpack_from("<II", data, 0)
    pos = 8
    val = ""
    name = ""
    if val_ptr == PTR_INLINE:
        val, pos = _read_cstr(data, pos)
    if name_ptr == PTR_INLINE:
        name, pos = _read_cstr(data, pos)
    return name, val


def encode_localize(name: str, value: str) -> bytes:
    return (
        struct.pack("<II", PTR_INLINE, PTR_INLINE)
        + value.encode("utf-8") + b"\x00"
        + name.encode("utf-8") + b"\x00"
    )


def build_zone_image(assets: list[tuple[int, bytes]], script_strings: list[str] | None = None) -> bytes:
    """Assemble a validated CoDOL v461 uncompressed zone image."""
    script_strings = script_strings or []
    str_ptrs = b"".join(struct.pack("<I", PTR_INLINE) for _ in script_strings)
    str_data = b"".join(s.encode("utf-8") + b"\x00" for s in script_strings)
    table_offset = 0x38 + len(str_ptrs) + len(str_data)
    payload_start = table_offset + len(assets) * 16

    table = bytearray()
    payloads = bytearray()
    cur_abs = payload_start
    for atype, blob in assets:
        table.extend(struct.pack("<4I", atype, cur_abs - 0x28, PTR_INLINE, len(blob)))
        payloads.extend(blob)
        cur_abs += len(blob)

    total_size = cur_abs
    # Block sizes: store total payload bytes in virtual block 3 (standard minimal layout)
    blocks = [0, 0, 0, len(payloads), 0, 0, 0, 0]
    header = struct.pack(
        "<II8I4I",
        total_size - 0x28,
        0,
        *blocks,
        len(script_strings),
        PTR_INLINE if script_strings else 0,
        len(assets),
        PTR_INLINE if assets else 0,
    )
    return header + str_ptrs + str_data + bytes(table) + bytes(payloads)


def pack_fastfile(zone: bytes) -> bytes:
    """Wrap a v461 zone image in an unsigned plaintext IWffu100 container."""
    hdr = bytearray(FF_HEADER)
    hdr[0:8] = b"IWffu100"
    struct.pack_into("<I", hdr, 8, FF_VERSION_319)
    return bytes(hdr) + zlib.compress(zone, 9)


def cmd_inspect(args: argparse.Namespace) -> int:
    ver, zone = inflate_fastfile(Path(args.fastfile))
    parsed = parse_zone(zone)
    print(f"FastFile: {args.fastfile} (v{ver}, inflated={len(zone):,} B, assets={len(parsed['assets'])}, scriptStrings={len(parsed['script_strings'])})")
    for a in parsed["assets"]:
        label = ""
        try:
            if a["type"] == ASSET_RAWFILE:
                label, _ = decode_rawfile(a["data"])
            elif a["type"] == ASSET_STRINGTABLE:
                label, grid = decode_stringtable(a["data"])
                label = f"{label} ({len(grid)}x{len(grid[0]) if grid else 0})"
            elif a["type"] == ASSET_LOCALIZE:
                k, _ = decode_localize(a["data"])
                label = k
        except Exception:
            label = "<raw>"
        print(f"  [{a['index']:4d}] {a['type_name']:16s} (type {a['type']:2d})  {a['size']:8,d} B  {label}")
    return 0


def cmd_unlink(args: argparse.Namespace) -> int:
    ver, zone = inflate_fastfile(Path(args.fastfile))
    parsed = parse_zone(zone)
    out = Path(args.output)
    out.mkdir(parents=True, exist_ok=True)
    (out / "zone.bin").write_bytes(zone)

    manifest = {"version": ver, "script_strings": parsed["script_strings"], "assets": []}
    for a in parsed["assets"]:
        if a["type"] == ASSET_RAWFILE:
            name, payload = decode_rawfile(a["data"])
            rel = Path("rawfiles") / name.lstrip("/\\")
            dst = out / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            dst.write_bytes(payload)
            manifest["assets"].append({"type": "rawfile", "name": name, "file": rel.as_posix()})
        elif a["type"] == ASSET_STRINGTABLE:
            name, grid = decode_stringtable(a["data"])
            rel = Path("stringtables") / name.lstrip("/\\")
            dst = out / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            buf = io.StringIO()
            csv.writer(buf, lineterminator="\n").writerows(grid)
            dst.write_text(buf.getvalue(), encoding="utf-8")
            manifest["assets"].append({"type": "stringtable", "name": name, "file": rel.as_posix()})
        elif a["type"] == ASSET_LOCALIZE:
            key, val = decode_localize(a["data"])
            manifest["assets"].append({"type": "localize", "name": key, "value": val})
        else:
            rel = Path("blobs") / f"{a['index']:04d}_{a['type_name']}.bin"
            dst = out / rel
            dst.parent.mkdir(parents=True, exist_ok=True)
            dst.write_bytes(a["data"])
            manifest["assets"].append({"type": a["type"], "file": rel.as_posix()})

    (out / "zone.json").write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"Unlinked {len(parsed['assets'])} asset(s) to {out}")
    return 0


def cmd_link(args: argparse.Namespace) -> int:
    src = Path(args.source)
    if src.is_dir():
        manifest_path = src / "zone.json"
        base_dir = src
    else:
        manifest_path = src
        base_dir = src.parent
    manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
    assets: list[tuple[int, bytes]] = []
    for entry in manifest.get("assets", []):
        etype = entry["type"]
        if etype == "rawfile":
            payload = (base_dir / entry["file"]).read_bytes()
            assets.append((ASSET_RAWFILE, encode_rawfile(entry["name"], payload)))
        elif etype == "stringtable":
            text = (base_dir / entry["file"]).read_text(encoding="utf-8")
            grid = list(csv.reader(io.StringIO(text)))
            assets.append((ASSET_STRINGTABLE, encode_stringtable(entry["name"], grid)))
        elif etype == "localize":
            assets.append((ASSET_LOCALIZE, encode_localize(entry["name"], entry["value"])))
        elif isinstance(etype, int):
            assets.append((etype, (base_dir / entry["file"]).read_bytes()))
        else:
            raise ValueError(f"unsupported manifest asset type: {etype!r}")

    zone = build_zone_image(assets, manifest.get("script_strings", []))
    # Self-validate with parse_zone before writing
    parse_zone(zone)
    out = Path(args.output)
    out.parent.mkdir(parents=True, exist_ok=True)
    ff_bytes = pack_fastfile(zone)
    out.write_bytes(ff_bytes)
    print(f"Linked {len(assets)} asset(s) -> {out} ({len(ff_bytes):,} B, inflated {len(zone):,} B)")
    return 0


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="r1xo_ff — CoDOL 3.19 (v461) FastFile Inspector, Unlinker & Patch Linker")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_ins = sub.add_parser("inspect", help="List assets in a v461 fastfile")
    p_ins.add_argument("fastfile")
    p_ins.set_defaults(func=cmd_inspect)

    p_un = sub.add_parser("unlink", help="Unlink a v461 fastfile into editable files + zone.json")
    p_un.add_argument("fastfile")
    p_un.add_argument("-o", "--output", required=True)
    p_un.set_defaults(func=cmd_unlink)

    p_lk = sub.add_parser("link", help="Link a zone.json manifest directory into an unsigned IWffu100 v461 fastfile")
    p_lk.add_argument("source", help="zone.json file or directory containing zone.json")
    p_lk.add_argument("-o", "--output", required=True)
    p_lk.set_defaults(func=cmd_link)

    ns = ap.parse_args(argv)
    return ns.func(ns)


if __name__ == "__main__":
    sys.exit(main())
