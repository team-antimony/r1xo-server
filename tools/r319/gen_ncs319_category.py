"""Build a 3.19 client numbering set for a non-mp gametype zone (codoMP_319).

The 3.19 client numbers its net-const configstrings per category (wep, mdl, vfx, ...) as the zones' netconststrings
lists back to back in load order: code_post_gfx, marketplace, common_mp, localized_common_mp, common_gametype_<cat>,
localized_common_gametype_<cat>, then the map's ncs_*_level lists. r1-mod dumps that table from a running client
(r1-mod_ncs319.tsv, with r1-mod_cstypes319.bin = the category id of every net-const slot, 255 elsewhere), but only
with the mp zones loaded. This swaps the mp gametype and level rows for another gametype zone's and a map's, read
offline with `obj/probe_zone319.exe <exe> <zone.ff> --ncs`.

usage: gen_ncs319_category.py <mp dump dir> <out dir> <gametype ncs dump> [<localized gametype ncs dump>] --level <map ncs dump>
       (dump = the probe's "ncs\t<asset>\t<i>\t<string>" lines). Other r1-mod_*319 files are copied unchanged.
SPDX-License-Identifier: AGPL-3.0-or-later
"""
import os
import shutil
import sys


def read_mp(path):
    rows = []
    with open(path, encoding="utf-8", errors="surrogateescape") as f:
        for line in f:
            parts = line.rstrip("\r\n").split("\t")
            if len(parts) < 3:
                continue
            idx, cat, name = int(parts[0]), parts[1], parts[2]
            src = parts[3] if len(parts) > 3 else ""
            rows.append((idx, cat, name, src))
    return rows


def read_dump(path):
    """-> list of (category, name, asset) in list order; category from ncs_<cat>_<zone>."""
    out = []
    with open(path, encoding="utf-8", errors="surrogateescape") as f:
        for line in f:
            parts = line.rstrip("\r\n").split("\t")
            if len(parts) != 4 or parts[0] != "ncs" or not parts[1].startswith("ncs_"):
                continue
            asset = parts[1]
            cat = asset[4:].split("_", 1)[0]
            out.append((cat, parts[3], asset))
    return out


def main(argv):
    args, level = [], None
    i = 1
    while i < len(argv):
        if argv[i] == "--level":
            level = argv[i + 1]
            i += 2
        else:
            args.append(argv[i])
            i += 1
    if len(args) < 3 or not level:
        print(__doc__)
        return 2
    mp_dir, out_dir, gt_dumps = args[0], args[1], args[2:]
    mp_rows = read_mp(os.path.join(mp_dir, "r1-mod_ncs319.tsv"))
    types = bytearray(open(os.path.join(mp_dir, "r1-mod_cstypes319.bin"), "rb").read())

    def is_mp_category_row(src):
        # the mp gametype zone, its localized twin, the dumped map's level lists, and the one unnamed ntk row
        # (the 23rd ncs_ntk_common_gametype_mp entry, dumped without a source)
        return (src == "" or src.endswith("_common_gametype_mp") or src.endswith("_level"))

    order, per_cat = [], {}
    for idx, cat, name, src in mp_rows:
        if cat not in per_cat:
            per_cat[cat] = {"rows": [], "slots": [], "type": None}
            order.append(cat)
        c = per_cat[cat]
        if idx >= 0:
            c["slots"].append(idx)
            if c["type"] is None and types[idx] != 255:
                c["type"] = types[idx]
        if not is_mp_category_row(src):
            c["rows"].append((name, src))

    added = {}
    for dump in gt_dumps + [level]:
        for cat, name, asset in read_dump(dump):
            if cat not in per_cat:
                added.setdefault(cat, 0)
                added[cat] += 1
                continue
            per_cat[cat]["rows"].append((name, asset))

    os.makedirs(out_dir, exist_ok=True)
    new_types = bytearray(types)
    lines, report = [], []
    for cat in order:
        c = per_cat[cat]
        if not c["slots"]:
            for name, src in c["rows"]:
                lines.append("-1\t%s\t%s\t%s\n" % (cat, name, src))
            report.append("%s: %d (unnumbered)" % (cat, len(c["rows"])))
            continue
        base = min(c["slots"]) - 1
        old_span = max(c["slots"])
        for s in c["slots"]:
            new_types[s] = 255
        for n, (name, src) in enumerate(c["rows"], 1):
            slot = base + n
            if slot > old_span and types[slot] != 255 and slot not in c["slots"]:
                print("WARNING: %s row %d (%s) lands on slot %d, typed %d by another category" %
                      (cat, n, name, slot, types[slot]))
            new_types[slot] = c["type"] if c["type"] is not None else 255
            lines.append("%d\t%s\t%s\t%s\n" % (slot, cat, name, src))
        report.append("%s: %d -> %d (first free %d)" % (cat, len(c["slots"]), len(c["rows"]), base + len(c["rows"]) + 1))
    with open(os.path.join(out_dir, "r1-mod_ncs319.tsv"), "w", encoding="utf-8", errors="surrogateescape",
              newline="") as f:
        f.writelines(lines)
    with open(os.path.join(out_dir, "r1-mod_cstypes319.bin"), "wb") as f:
        f.write(new_types)
    for name in os.listdir(mp_dir):
        if name.startswith("r1-mod_") and "319" in name and name not in ("r1-mod_ncs319.tsv", "r1-mod_cstypes319.bin") \
                and os.path.isfile(os.path.join(mp_dir, name)) and not name.endswith(".log"):
            shutil.copy2(os.path.join(mp_dir, name), os.path.join(out_dir, name))
    print("\n".join(report))
    if added:
        print("categories the mp table does not number (skipped): " +
              ", ".join("%s %d" % kv for kv in sorted(added.items())))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
