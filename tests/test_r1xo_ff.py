#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Round-trip unit test for tools/r1xo_ff.py (v461 external link -> inspect -> unlink)."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
TOOL = ROOT / "tools" / "r1xo_ff.py"


def main() -> int:
    with tempfile.TemporaryDirectory(prefix="r1xo_ff_test_") as td:
        base = Path(td)
        src = base / "src_mod"
        (src / "rawfiles" / "maps" / "mp").mkdir(parents=True)
        (src / "stringtables" / "mp").mkdir(parents=True)
        (src / "blobs").mkdir(parents=True)

        gsc_bytes = b"init() { level.r1xo_mod_ok = true; }\n"
        (src / "rawfiles" / "maps" / "mp" / "r1xo_test.gsc").write_bytes(gsc_bytes)
        csv_text = "key,val,desc\nweapon_test,100,Custom rifle\n"
        (src / "stringtables" / "mp" / "r1xo_test.csv").write_text(csv_text, encoding="utf-8")
        blob_bytes = b"\x01\x02\x03\x04TESTBLOB"
        (src / "blobs" / "custom.bin").write_bytes(blob_bytes)

        manifest = {
            "version": 461,
            "script_strings": ["r1xo_test_tag", "j_mainroot"],
            "assets": [
                {"type": "rawfile", "name": "maps/mp/r1xo_test.gsc", "file": "rawfiles/maps/mp/r1xo_test.gsc"},
                {"type": "stringtable", "name": "mp/r1xo_test.csv", "file": "stringtables/mp/r1xo_test.csv"},
                {"type": "localize", "name": "R1XO_MOD_HELLO", "value": "Hello from modded v461 fastfile"},
                {"type": 43, "file": "blobs/custom.bin"},
            ],
        }
        (src / "zone.json").write_text(json.dumps(manifest, indent=2), encoding="utf-8")

        ff_out = base / "mod.ff"
        subprocess.run([sys.executable, str(TOOL), "link", str(src), "-o", str(ff_out)], check=True)
        assert ff_out.is_file()
        raw_hdr = ff_out.read_bytes()[:12]
        assert raw_hdr[:8] == b"IWffu100", f"bad magic: {raw_hdr[:8]!r}"
        assert int.from_bytes(raw_hdr[8:12], "little") == 461

        ins = subprocess.run([sys.executable, str(TOOL), "inspect", str(ff_out)], check=True, capture_output=True, text=True)
        assert "maps/mp/r1xo_test.gsc" in ins.stdout
        assert "mp/r1xo_test.csv" in ins.stdout
        assert "R1XO_MOD_HELLO" in ins.stdout

        unlinked = base / "unlinked"
        subprocess.run([sys.executable, str(TOOL), "unlink", str(ff_out), "-o", str(unlinked)], check=True)

        assert (unlinked / "rawfiles" / "maps" / "mp" / "r1xo_test.gsc").read_bytes() == gsc_bytes
        assert (unlinked / "stringtables" / "mp" / "r1xo_test.csv").read_text(encoding="utf-8") == csv_text
        un_manifest = json.loads((unlinked / "zone.json").read_text(encoding="utf-8"))
        assert un_manifest["script_strings"] == ["r1xo_test_tag", "j_mainroot"]
        loc_entries = [a for a in un_manifest["assets"] if a["type"] == "localize"]
        assert loc_entries == [{"type": "localize", "name": "R1XO_MOD_HELLO", "value": "Hello from modded v461 fastfile"}]
        blob_entries = [a for a in un_manifest["assets"] if a["type"] == 43]
        assert len(blob_entries) == 1
        assert (unlinked / blob_entries[0]["file"]).read_bytes() == blob_bytes

    print("PASS test_r1xo_ff round-trip (link -> inspect -> unlink)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
