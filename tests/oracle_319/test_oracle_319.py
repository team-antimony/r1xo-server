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
        os.path.join(CODOL, "snapshot", "codol_glass_snapshot.c"),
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
        # Actor team (offset 8) and ownerClient (offset 16): FFA owner=0, axis owner=5, default allies/-1, FFA owner=3
        assert s2["actors"][0][8] == 0 and s2["actors"][0][16] == 0, f"actor 0 team/owner: {s2['actors'][0]}"
        assert s2["actors"][1][8] == 1 and s2["actors"][1][16] == 5, f"actor 1 team/owner: {s2['actors'][1]}"
        assert s2["actors"][2][8] == 2 and s2["actors"][2][16] == 0xFFFFFFFF, f"actor 2 team/owner: {s2['actors'][2]}"
        assert s2["actors"][3][8] == 0 and s2["actors"][3][16] == 3, f"actor 3 team/owner: {s2['actors'][3]}"
        assert set(s2["clients"].keys()) == {0, 3}
        assert s2["ps"]["_stats"].get(0) == 100 and s2["ps"]["_stats"].get(2) == 100
        assert len(s2["ps"].get("_hud_current", [])) == 1
        objs = s2["ps"].get("_objectives", [])
        assert len(objs) == 32 and objs[0].get("_state") == 1 and objs[0].get(32) == 271 and objs[0].get(16) == 2047, f"objective 0 mismatch: {objs[0] if objs else objs}"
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

        # 4b. Delta snapshot with client delta (delta_num = 2 against msg_seq 3) + float clears/XOR + sparse glass
        raw_dc = open(os.path.join(tmp, "delta_clients.bin"), "rb").read()
        m4b = oracle.parse_server_message(raw_dc, msg_seq=5)
        s4b = m4b["snapshots"][0]
        assert s4b["delta_num"] == 2 and s4b["delta_seq"] == 3
        assert set(s4b["clients"].keys()) == {0, 5}, f"got clients {set(s4b['clients'].keys())}"
        assert s4b["clients"][0][4] == 2 and s4b["clients"][5][4] == 1, f"teams: {s4b['clients']}"
        assert s4b["clients"][0].get(176) == 0, f"ability[0] +0.0f mismatch: {s4b['clients'][0].get(176):#x}"
        assert abs(u2f(s4b["clients"][0].get(180, 0)) - 2.25) < 1e-6, f"ability[1] 2.25f XOR mismatch: {s4b['clients'][0].get(180)}"
        assert s4b["clients"][0].get(184) == 0x80000000, f"ability[2] -0.0f mismatch: {s4b['clients'][0].get(184):#x}"
        assert 7 in s4b["glass"] and s4b["glass"][7][0] == 2, f"glass mismatch: {s4b['glass']}"
        print(f"PASS delta_clients: {m4b['bytes_read']} bytes, clients {{0(team=2, floats=+0.0/2.25/-0.0), 5(team=1)}} + sparse glass[7], exact EOF")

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

        # 6. Composed alt-fire wire checks (same-slot fallback, Match 2+ remap on f39/f40, orphan drop)
        o2 = Oracle319(map_center=(12.6501, 460.6, -14.0))
        m5a = o2.parse_server_message(open(os.path.join(tmp, "composed_alt_same.bin"), "rb").read(), msg_seq=5)
        ps5a = m5a["snapshots"][0]["ps"]
        assert ps5a.get(1016) == 1368 and ps5a.get(1020) == 1367, f"5a fields mismatch: {ps5a.get(1016)}/{ps5a.get(1020)}"
        assert ps5a["_weapons"][0][0] == 1367 and ps5a["_weapons"][1][0] == 1368, f"5a weapons mismatch: {ps5a['_weapons']}"

        m5b = o2.parse_server_message(open(os.path.join(tmp, "composed_alt_remap.bin"), "rb").read(), msg_seq=6)
        ps5b = m5b["snapshots"][0]["ps"]
        assert ps5b.get(1016) == 1412 and ps5b.get(1020) == 1412, f"5b f39/f40 remap mismatch: {ps5b.get(1016)}/{ps5b.get(1020)}"
        assert ps5b["_weapons"][0][0] == 1367 and ps5b["_weapons"][1][0] == 1412, f"5b weapons remap mismatch: {ps5b['_weapons']}"

        m5c = o2.parse_server_message(open(os.path.join(tmp, "composed_alt_orphan.bin"), "rb").read(), msg_seq=7)
        ps5c = m5c["snapshots"][0]["ps"]
        assert ps5c["_weapons"][0][0] == 42 and 1 not in ps5c["_weapons"], f"5c orphan alt leaked: {ps5c['_weapons']}"
        print("PASS composed_alt (valid-parent preserve, Match2+ f39/f40 remap, orphan omit)")

        # 7. Zarena 7-slot skill wire block (pre-objective gate 1 @ ps+14560..14615)
        m6 = o2.parse_server_message(open(os.path.join(tmp, "zarena_skills.bin"), "rb").read(), msg_seq=8)
        skills6 = m6["snapshots"][0]["ps"].get("_zarena_skills", [])
        expected6 = [(101, 0), (0, 0), (204, 0), (0, 0), (0, 0), (0, 0), (307, 0)]
        assert skills6 == expected6, f"zarena_skills mismatch: {skills6} != {expected6}"
        print(f"PASS zarena_skills: {m6['bytes_read']} bytes, slots {{0:101, 2:204, 6:307}}, exact EOF")

        # 8. Actor 18-bit packed EV_PLAY_FX_ON_TAG (113) + EV_STOP_FX_ON_TAG (115)
        m7 = o2.parse_server_message(open(os.path.join(tmp, "fx_on_tag.bin"), "rb").read(), msg_seq=9)
        e50 = m7["snapshots"][0]["entities"][50]
        expected_packed = (22 & 0x1FF) | ((47 & 0xFF) << 9)
        assert e50.get(184) == 113 and e50.get(188) == expected_packed, f"EV_PLAY_FX_ON_TAG mismatch: ev={e50.get(184)} parm={e50.get(188)}"
        assert e50.get(192) == 115 and e50.get(196) == expected_packed, f"EV_STOP_FX_ON_TAG mismatch: ev={e50.get(192)} parm={e50.get(196)}"
        print(f"PASS fx_on_tag: {m7['bytes_read']} bytes, EV_PLAY_FX_ON_TAG(113) & EV_STOP_FX_ON_TAG(115) packed={expected_packed:#x} (fx=22, bone=47), exact EOF")

        # 9. Actor corpse (eType 21) full + delta with TR_RAGDOLL and codec -56 attach pairs
        m8 = o2.parse_server_message(open(os.path.join(tmp, "actor_corpse.bin"), "rb").read(), msg_seq=10)
        e51 = m8["snapshots"][0]["entities"][51]
        assert e51.get(4) == 21, f"corpse eType mismatch: {e51.get(4)}"
        assert e51.get(12) == 10 and e51.get(48) == 10, f"corpse TR_RAGDOLL mismatch: {e51.get(12)}/{e51.get(48)}"
        assert e51.get(88) == (3 | (2 << 8) | (412 << 16)), f"corpse +88 mismatch: {e51.get(88):#x}"
        assert e51.get(108) == (517 | (621 << 16)), f"corpse +108 mismatch: {e51.get(108):#x}"
        assert e51.get(112) == 703, f"corpse +112 mismatch: {e51.get(112):#x}"
        m8d = o2.parse_server_message(open(os.path.join(tmp, "actor_corpse_delta.bin"), "rb").read(), msg_seq=11)
        e51d = m8d["snapshots"][0]["entities"][51]
        assert e51d.get(108) == (517 | (644 << 16)), f"corpse delta +108 mismatch: {e51d.get(108):#x}"
        assert e51d.get(112) == (719 << 16), f"corpse delta +112 mismatch: {e51d.get(112):#x}"
        print(f"PASS actor_corpse: full {m8['bytes_read']}B + delta {m8d['bytes_read']}B, eType 21 +88/-56/TR_RAGDOLL, exact EOF")

        # 10. Direct native 3.19 playerState fields (62-slot anims, meleeChargeYaw fangle, action slots, high fields, hint2)
        m9 = o2.parse_server_message(open(os.path.join(tmp, "native_ps_319.bin"), "rb").read(), msg_seq=12)
        ps9 = m9["snapshots"][0]["ps"]
        assert ps9.get(700) == (55 | (3 << 10)), f"hand0 62-slot weapAnim mismatch: {ps9.get(700)}"
        assert ps9.get(728) == (61 | (2 << 10)), f"hand1 62-slot weapAnim mismatch: {ps9.get(728)}"
        assert abs(u2f(ps9.get(1388, 0)) - 90.0) < 0.05, f"meleeChargeYaw fangle mismatch: {u2f(ps9.get(1388, 0))}"
        assert ps9.get(1392) == 64 and ps9.get(1396) == 10600, f"meleeCharge dist/time mismatch: {ps9.get(1392)}/{ps9.get(1396)}"
        assert [ps9.get(1600 + 4 * k) for k in range(5)] == [1, 2, 3, 1, 2], f"actionSlotType mismatch"
        assert [ps9.get(1620 + 4 * k) for k in range(5)] == [101, 202, 303, 404, 505], f"actionSlotWeapon mismatch"
        assert ps9.get(1380) == 1337, f"kill_counter mismatch: {ps9.get(1380)}"
        assert ps9.get(1040) == 19 and ps9.get(1044) == 2, f"spread_override mismatch: {ps9.get(1040)}/{ps9.get(1044)}"
        assert abs(u2f(ps9.get(172, 0)) - 1.0) < 1e-6 and ps9.get(584) == 2047, f"scale/camref mismatch"
        assert ps9.get(1352) == 17 and ps9.get(1356) == 999, f"high 241/245 mismatch: {ps9.get(1352)}/{ps9.get(1356)}"
        assert ps9.get(608) == 0x25 and ps9.get(1684) == 1500 and ps9.get(1048) == 1, f"hint2 mismatch"
        print(f"PASS native_ps_319: {m9['bytes_read']} bytes, 62-slot anims + meleeChargeYaw(90.0) + 5 action slots + hint2, exact EOF")


if __name__ == "__main__":
    main()
