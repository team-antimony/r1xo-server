"""Compare a live ``codol_scriptmodels`` dump with a map's authored entity text.

The server spawns from the MapEnts entity string, so every authored
``script_model`` block must become one in-use entity with the same model,
origin, angles and spawnflags, and a model the match could not mount shows up
with ``engine_model 0``.

Two sources are supported:

* ``--mapents PATH`` (preferred): a raw ``.mapents`` file written by
  ``tools/dump-tool/dump_zone_mapents.c`` (``entities/<zone>.mapents``). This is
  the exact text the server reads, duplicates included. Without the flag the
  newest ``work/dump/*/entities/<zone>.mapents`` is used when present.
* ``--tsv PATH``: ``work/dump/script_model.tsv``. It is de-duplicated, so a map
  that authors the same block twice reports the live copies as doubles.

Usage:
    python tools/compare-scriptmodels.py --dump bin/codol_scriptmodels.txt \
        --zone zm_asylum_sh
    python tools/compare-scriptmodels.py --dump ... --zone ... --mapents ...
    python tools/compare-scriptmodels.py --dump ... --zone ... --tsv ... --json out.json

Exit 0 only when nothing is missing, no entity lost its model and no authored
block spawned twice (addon/script entities are reported, not failed). Field
differences (angles, spawnflags, modelscale) are warnings: the engine wraps
angles, and a map ``modelscale`` is not one of the twelve native entity fields
the spawner stores.
"""

import argparse
import json
import math
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEV = ROOT.parent.parent
DEFAULT_TSV = DEV / "work" / "dump" / "script_model.tsv"
SPAWN_PAIR = re.compile(r'"([^"]+)"\s+"([^"]*)"')

# ent_fields in src/asmsource/_g_spawn_mp.asm: the only spawn keys an entity
# keeps; every other map key is dropped by G_ParseEntityField.
NATIVE_FIELDS = {"classname", "origin", "model", "angles", "spawnflags",
                 "target", "targetname", "count", "health", "dmg"}


def parse_vec(text):
    parts = (text or "").split()
    if len(parts) != 3:
        return None
    try:
        return tuple(float(p) for p in parts)
    except ValueError:
        return None


def as_float(value):
    try:
        return float(value) if value is not None else None
    except ValueError:
        return None


def find_mapents(zone):
    hits = sorted(DEV.glob(f"work/dump/*/entities/{zone}.mapents"))
    if hits:
        return hits[-1]
    hits = sorted(DEV.glob(f"work/dump/every-zone/zones/{zone}/*.mapents"))
    return hits[0] if len(hits) == 1 else None


def authored_from_mapents(path, keep_zone):
    rows = []
    text = path.read_text(encoding="latin-1", errors="replace")
    for block in re.findall(r"\{([^{}]*)\}", text):
        pairs = {key.lower(): value for key, value in SPAWN_PAIR.findall(block)}
        if pairs.get("classname") != "script_model":
            continue
        rows.append({
            "zone": keep_zone,
            "classname": "script_model",
            "model": pairs.get("model", ""),
            "origin": pairs.get("origin", ""),
            "angles": pairs.get("angles", ""),
            "spawnflags": pairs.get("spawnflags", ""),
            "targetname": pairs.get("targetname", ""),
            "origin_v": parse_vec(pairs.get("origin")),
            "angles_v": parse_vec(pairs.get("angles")),
            "scale": as_float(pairs.get("modelscale")),
            "extra": "",
        })
    return rows


def parse_tsv(path, zone):
    rows = []
    with path.open("r", encoding="utf-8", errors="replace") as f:
        header = f.readline().rstrip("\n").split("\t")
        for line in f:
            cells = line.rstrip("\n").split("\t")
            if len(cells) != len(header):
                continue
            row = dict(zip(header, cells))
            if row.get("zone") != zone or row.get("classname") != "script_model":
                continue
            row["origin_v"] = parse_vec(row.get("origin", ""))
            row["angles_v"] = parse_vec(row.get("angles", ""))
            row["scale"] = modelscale(row.get("extra", ""))
            rows.append(row)
    return rows


def modelscale(extra):
    # dump_zone_mapents.c quotes the cell and doubles its inner quotes.
    text = (extra or "").strip()
    if len(text) >= 2 and text[0] == '"' and text[-1] == '"':
        text = text[1:-1].replace('""', '"')
    try:
        value = json.loads(text).get("modelscale") if text else None
    except ValueError:
        return None
    try:
        return float(value) if value is not None else None
    except (TypeError, ValueError):
        return None


def parse_dump(path):
    rows = []
    with path.open("r", encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.rstrip("\n")
            if not line or line.startswith("#"):
                continue
            cells = line.split("\t")
            if len(cells) != 11:
                continue
            rows.append({
                "entnum": int(cells[0]),
                "targetname": cells[3],
                "target": cells[4],
                "model": cells[5],
                "engine_model": int(cells[6]),
                "origin": parse_vec(cells[7]),
                "angles": parse_vec(cells[8]),
                "spawnflags": int(cells[9]),
                "scale": float(cells[10]),
            })
    return rows


def distance(a, b):
    return math.sqrt(sum((x - y) ** 2 for x, y in zip(a, b)))


def angle_distance(a, b):
    return max(abs((x - y + 180.0) % 360.0 - 180.0) for x, y in zip(a, b))


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--dump", required=True, type=Path,
                        help="codol_scriptmodels.txt written by the server")
    parser.add_argument("--zone", required=True,
                        help="zone/map name in the dump, e.g. zm_asylum_sh")
    parser.add_argument("--mapents", type=Path,
                        help="raw .mapents text (default: newest work/dump/*/entities/<zone>.mapents)")
    parser.add_argument("--tsv", type=Path, default=DEFAULT_TSV,
                        help=f"de-duplicated script_model dump (default {DEFAULT_TSV})")
    parser.add_argument("--tolerance", type=float, default=1.5,
                        help="max origin distance for a match, map units (default 1.5)")
    parser.add_argument("--json", type=Path,
                        help="write the comparison as JSON here")
    args = parser.parse_args()

    source = args.mapents
    if source is None:
        source = find_mapents(args.zone)
    if source is not None:
        authored = authored_from_mapents(source, args.zone)
        provenance = str(source)
    else:
        authored = parse_tsv(args.tsv, args.zone)
        provenance = f"{args.tsv} (de-duplicated)"
    spawned = parse_dump(args.dump)
    if not authored:
        print(f"no authored script_model blocks for {args.zone} in {provenance}")
        return 2

    used = [False] * len(spawned)
    pairs = []
    for row in authored:
        if row["origin_v"] is None:
            continue
        best = None
        best_d = args.tolerance
        for i, live in enumerate(spawned):
            if used[i] or live["origin"] is None or live["model"] != row["model"]:
                continue
            d = distance(row["origin_v"], live["origin"])
            if d <= best_d:
                best, best_d = i, d
        if best is not None:
            used[best] = True
            pairs.append((row, spawned[best], best_d))

    missing = [r for r in authored if not any(r is p[0] for p in pairs)]
    extra = [live for i, live in enumerate(spawned) if not used[i]]
    # A live row no authored block matched but which sits on a block that did
    # match is the same entity spawned twice.
    doubles = []
    for live in extra:
        for row, matched, _ in pairs:
            if row["model"] == live["model"] and row["origin_v"] and live["origin"] \
                    and distance(row["origin_v"], live["origin"]) <= args.tolerance:
                doubles.append(live)
                break
    angle_bad = [(r, live) for r, live, _ in pairs
                 if r["angles_v"] and live["angles"]
                 and angle_distance(r["angles_v"], live["angles"]) > 1.0]
    flags_bad = [(r, live) for r, live, _ in pairs
                 if r["spawnflags"] not in ("", "0")
                 and live["spawnflags"] != int(r["spawnflags"])]
    name_bad = [(r, live) for r, live, _ in pairs
                if r["targetname"] and live["targetname"] != r["targetname"]]
    scale_bad = [(r, live) for r, live, _ in pairs
                 if r["scale"] is not None and abs(r["scale"] - live["scale"]) > 1e-3]

    authored_keys = set()
    extra_keys = set()
    for row in authored:
        for key, value in row.items():
            if key in ("group", "zone", "extra", "origin_v", "angles_v", "scale"):
                continue
            if value:
                authored_keys.add(key)
        try:
            extra_keys.update(json.loads(row.get("extra") or "{}").keys())
        except ValueError:
            pass
    dropped = sorted(authored_keys - NATIVE_FIELDS) + \
        sorted(extra_keys - NATIVE_FIELDS - authored_keys)

    max_dist = max((p[2] for p in pairs), default=0.0)
    addons = [live for live in extra if live not in doubles]
    print(f"zone {args.zone}: sources {provenance}")
    print(f"  {len(authored)} authored, {len(spawned)} spawned, "
          f"{len(pairs)} matched (max origin delta {max_dist:.3f})")
    print(f"  missing {len(missing)}, doubles {len(doubles)}, "
          f"no-model {sum(1 for s in spawned if s['engine_model'] == 0)}, "
          f"addon/script entities {len(addons)}")
    for row in missing[:20]:
        print(f"  MISSING model {row['model']} origin {row['origin']} "
              f"targetname {row['targetname'] or '-'}")
    for live in doubles[:20]:
        print(f"  DOUBLE ent {live['entnum']} model {live['model'] or '?'} "
              f"origin {live['origin']}")
    for live in addons[:20]:
        print(f"  ADDON ent {live['entnum']} model {live['model'] or '?'} "
              f"origin {live['origin']}")
    for row, live in angle_bad[:10]:
        print(f"  angle {row['model']} authored {row['angles']} live "
              f"{live['angles']} (ent {live['entnum']})")
    for row, live in flags_bad[:10]:
        print(f"  spawnflags {row['model']} authored {row['spawnflags']} "
              f"live {live['spawnflags']}")
    for row, live in name_bad[:10]:
        print(f"  targetname authored {row['targetname']!r} live "
              f"{live['targetname']!r}")
    if scale_bad:
        print(f"  modelscale differs on {len(scale_bad)} entity(s): the spawner "
              f"stores no 'modelscale' field")
        for row, live in scale_bad[:5]:
            print(f"    {row['model']} authored {row['scale']} live {live['scale']}")
    if dropped:
        print("  map keys no native entity field stores (GSC cannot read them): "
              + " ".join(dropped))

    result = {
        "zone": args.zone,
        "source": provenance,
        "authored": len(authored),
        "spawned": len(spawned),
        "matched": len(pairs),
        "missing": [{"model": r["model"], "origin": r["origin"]} for r in missing],
        "doubles": [{"entnum": s["entnum"], "model": s["model"]} for s in doubles],
        "addon_entities": [{"entnum": s["entnum"], "model": s["model"]}
                           for s in addons],
        "no_model": sum(1 for s in spawned if s["engine_model"] == 0),
        "angle_differences": len(angle_bad),
        "spawnflags_differences": len(flags_bad),
        "targetname_differences": len(name_bad),
        "modelscale_differences": len(scale_bad),
        "dropped_keys": dropped,
    }
    if args.json:
        args.json.parent.mkdir(parents=True, exist_ok=True)
        args.json.write_text(json.dumps(result, indent=2) + "\n", encoding="utf-8")

    return 1 if (missing or doubles or result["no_model"]) else 0


if __name__ == "__main__":
    sys.exit(main())
