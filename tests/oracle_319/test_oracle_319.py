"""Unit & round-trip test for the standalone 3.19.26.22 oracle (oracle_319.py).

Compiles emit_319_test.c against the real r1xo-server 3.19 wire writers,
generates baseline, full, 155-actor-anim, and delta snapshots, and verifies
100% clean parse with zero bit-alignment, range, or truncation errors.

SPDX-License-Identifier: AGPL-3.0-or-later
"""
import os
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
SERVER_ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
SRC = os.path.join(SERVER_ROOT, "src")
CODOL = os.path.join(SRC, "codol")
R319 = os.path.join(CODOL, "r319")

sys.path.insert(0, HERE)
from oracle_319 import Oracle319, ParseError, u2f


def build_emitter(exe_path):
    env = os.environ.copy()
    if os.name == "nt":
        env["PATH"] = r"C:\msys64\mingw32\bin;C:\msys64\usr\bin;" + env.get("PATH", "")
        gcc = r"C:\msys64\mingw32\bin\gcc.exe"
    else:
        gcc = shutil.which("gcc") or "gcc"
    sub_dirs = [SRC, CODOL]
    for root, dirs, _files in os.walk(CODOL):
        for d in dirs:
            sub_dirs.append(os.path.join(root, d))
    sources = [
        os.path.join(HERE, "emit_319_test.c"),
        os.path.join(R319, "codol_319_snapshot.c"),
        os.path.join(R319, "codol_319_entities.c"),
        os.path.join(CODOL, "snapshot", "codol_qa_playerstate.c"),
        os.path.join(CODOL, "snapshot", "codol_delta.c"),
        os.path.join(CODOL, "snapshot", "codol_player_arrays.c"),
        os.path.join(CODOL, "net", "codol_msg.c"),
    ]
    cmd = [
        gcc, "-m32", "-O2", "-std=gnu11", "-Wall", "-DCODOL_SERVER",
        *[f"-I{d}" for d in sub_dirs],
        *sources, "-lm", "-o", exe_path,
    ]
    res = subprocess.run(cmd, env=env, capture_output=True, text=True)
    if res.returncode != 0:
        raise RuntimeError(f"gcc failed:\n{res.stdout}\n{res.stderr}")


def main():
    with tempfile.TemporaryDirectory() as tmp:
        exe = os.path.join(tmp, "emit_319_test.exe")
        build_emitter(exe)
        res = subprocess.run([exe, tmp], capture_output=True, text=True)
        if res.returncode != 0:
            raise RuntimeError(f"emit_319_test failed:\n{res.stdout}\n{res.stderr}")
        print(res.stdout.strip())

        oracle = Oracle319(map_center=(12.6501, 460.6, -14.0))

        # 1. Baseline
        raw_base = open(os.path.join(tmp, "baseline.bin"), "rb").read()
        m1 = oracle.parse_server_message(raw_base, msg_seq=1)
        assert len(m1["snapshots"]) == 1
        s1 = m1["snapshots"][0]
        assert s1["server_time"] == 10000 and s1["snap_flags"] == 8
        assert len(s1["entities"]) == 0 and len(s1["clients"]) == 0
        print(f"PASS baseline: {m1['bytes_read']} bytes, exact EOF")

        # 2. Full basic
        raw_full = open(os.path.join(tmp, "full_basic.bin"), "rb").read()
        m2 = oracle.parse_server_message(raw_full, msg_seq=2)
        assert len(m2["commands"]) == 1 and m2["commands"][0] == (1, 'c "hello 319"')
        s2 = m2["snapshots"][0]
        assert s2["server_time"] == 10100
        assert len(s2["entities"]) == 4 and set(s2["entities"].keys()) == {0, 10, 100, 200}
        assert set(s2["actors"].keys()) == {0, 1, 2, 3}
        assert set(s2["clients"].keys()) == {0, 3}
        assert s2["ps"]["_stats"].get(0) == 100 and s2["ps"]["_stats"].get(2) == 100
        assert len(s2["ps"].get("_hud_current", [])) == 1
        assert abs(u2f(s2["entities"][0][24]) - 100.0) <= 1.0
        assert s2["entities"][100][236] == (1 | (253 << 16)), f"world gun link mismatch: {s2['entities'][100].get(236):#x}"
        print(f"PASS full_basic: {m2['bytes_read']} bytes, 4 ents, 4 actors, 2 clients, 1 HUD, world-gun link OK, exact EOF")

        # 3. Full with 155 actor anim commands (all 6 types!)
        raw_anim = open(os.path.join(tmp, "full_anims_155.bin"), "rb").read()
        m3 = oracle.parse_server_message(raw_anim, msg_seq=3)
        s3 = m3["snapshots"][0]
        assert len(s3["anims"]) == 155, f"expected 155 anims, got {len(s3['anims'])}"
        assert len(s3["entities"]) == 4 and len(s3["actors"]) == 4 and len(s3["clients"]) == 2
        for idx, rec in enumerate(s3["anims"]):
            assert rec["entity"] == 10 + (idx % 4)
        print(f"PASS full_anims_155: {m3['bytes_read']} bytes, 155 anim cmds (all 6 types), 4 ents, 4 actors, exact EOF")

        # 4. Delta snapshot (delta_num = 1 against msg_seq 3)
        raw_delta = open(os.path.join(tmp, "delta_1.bin"), "rb").read()
        m4 = oracle.parse_server_message(raw_delta, msg_seq=4)
        s4 = m4["snapshots"][0]
        assert s4["delta_num"] == 1 and s4["delta_seq"] == 3
        assert set(s4["entities"].keys()) == {0, 10, 100}, f"got {set(s4['entities'].keys())}"
        assert abs(u2f(s4["entities"][0][24]) - 115.0) <= 1.0
        print(f"PASS delta_1: {m4['bytes_read']} bytes, 3 ents (200 removed), exact EOF")

        # 5. Negative tests: truncated / trailing / bad EOF must all raise ParseError
        bad_cases = [
            raw_full[:0], raw_full[:5], raw_full[:len(raw_full) // 2],
            raw_full[:-1], raw_full + b"\x00", raw_full[:-1] + b"\x06",
            raw_anim[:-2], raw_anim + b"\x05",
        ]
        for b in bad_cases:
            try:
                Oracle319(map_center=(12.6501, 460.6, -14.0)).parse_server_message(b, msg_seq=99)
            except ParseError:
                continue
            raise AssertionError("Malformed 3.19 snapshot was accepted!")
        print(f"PASS negative tests: {len(bad_cases)} malformed/truncated variants rejected")


if __name__ == "__main__":
    main()
