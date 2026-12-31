#!/usr/bin/env python3
# SPDX-License-Identifier: AGPL-3.0-or-later
"""Pre-0.10.0 hardening, binary-hygiene, and v461 mod.ff parity regression guard."""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parent.parent


def read(rel: str) -> str:
    return (ROOT / rel).read_text(encoding="utf-8", errors="ignore")


def test_sv_consay_bounded():
    src = read("src/sv_cmds.c")
    m = re.search(r"static void SV_ConSay\b.*?\n\}", src, re.S)
    assert m, "SV_ConSay not found"
    body = m.group(0)
    assert not re.search(r"\bstrcpy\s*\(\s*text\s*,", body), "SV_ConSay still uses unbounded strcpy(text, ...)"
    assert not re.search(r"\bstrcat\s*\(\s*text\s*,", body), "SV_ConSay still uses unbounded strcat(text, ...)"


def test_client_clean_name_strips_quotes():
    src = read("src/g_sv_client.cpp")
    m = re.search(r"void ClientCleanName\b.*?\n\}", src, re.S)
    assert m, "ClientCleanName not found"
    body = m.group(0)
    assert "ch == '\"'" in body or "ch == '\"'" in body or "'\"'" in body, (
        "ClientCleanName must strip double quotes to prevent command framing injection"
    )


def test_oob_rate_limits_and_no_dup_rcon():
    src = read("src/sv_main.c")
    m = re.search(r"void SV_ConnectionlessPacket\b.*?\n\}", src, re.S)
    assert m, "SV_ConnectionlessPacket not found"
    body = m.group(0)
    assert body.count('Q_stricmp(c, "rcon")') == 1, "Duplicate rcon branch in SV_ConnectionlessPacket"
    for verb in ('"connect"', '"getchallenge"', '"stats"', '"heartbeat"', '"gamestateupdate"', '"v"'):
        idx = body.find(verb)
        assert idx != -1, f"Missing OOB verb {verb}"
        window = body[idx:idx + 320]
        assert "SVC_RateLimitAddress" in window, f"OOB verb {verb} lacks SVC_RateLimitAddress"
    for a2s in ("'V'", "'U'", "'W'"):
        idx = body.find(f"msg->data[4] == {a2s}")
        assert idx != -1, f"Missing A2S handler {a2s}"
        window = body[idx:idx + 220]
        assert "SVC_RateLimitAddress" in window, f"A2S handler {a2s} lacks SVC_RateLimitAddress"


def test_release_build_hardening_and_stripping():
    mk = read("Makefile")
    rel_line = mk.split("else\nDCFLAGS=")[1].splitlines()[0]
    for flag in (
        "-fstack-protector-strong",
        "-D_FORTIFY_SOURCE=2",
        "-ffunction-sections",
        "-msse4.1",
        "-fno-math-errno",
        "-fno-trapping-math",
        "-flto=auto",
    ):
        assert flag in rel_line, f"Release DCFLAGS missing {flag}"
    assert "-fdata-sections" not in rel_line, "Do not use -fdata-sections on MinGW32 PE (bloats .data with .bss)"
    assert "-ffast-math" not in rel_line, "Never enable -ffast-math globally (breaks isfinite/pmove parity)"
    assert "-fno-rtti" in mk, "CXXFLAGS missing -fno-rtti"
    assert "strip --strip-debug" in mk, "Release link rule missing strip --strip-debug"
    assert "-DLTC_NO_ROLC" not in read("src/tomcrypt/makefile"), "tomcrypt must keep x86 ROLC intrinsics enabled"
    assert "-msse2" in read("src/mbedtls/makefile"), "mbedtls must build with -msse2 -mfpmath=sse"
    assert 'optimize("-O3")' not in read("src/q_shared.h"), "Do not reintroduce GCC optimize(\"-O3\") attribute"
    rt = read("src/net_reliabletransport.c")
    assert "1024*1024*16" not in rt, "Dead 64 MB testdata array still present in net_reliabletransport.c"


def test_v461_mod_ff_parity():
    for rel in (
        "src/codol/assets/v461/v461_weapon.c",
        "src/codol/assets/v461/v461_attach.c",
        "src/codol/assets/v461/v461_tables.c",
    ):
        src = read(rel)
        assert "CODOL_ResolveModFastFile" in src or "mod_ff" in src, (
            f"{rel} does not apply active mod.ff overrides"
        )


def test_map_load_timings_logged():
    src = read("src/codol/assets/codol_asset_commands.c")
    assert "CoDOL map load timings:" in src, "Missing structured CoDOL map load timings log"


def main() -> int:
    tests = [
        test_sv_consay_bounded,
        test_client_clean_name_strips_quotes,
        test_oob_rate_limits_and_no_dup_rcon,
        test_release_build_hardening_and_stripping,
        test_v461_mod_ff_parity,
        test_map_load_timings_logged,
    ]
    failed = 0
    for fn in tests:
        try:
            fn()
            print(f"PASS {fn.__name__}")
        except AssertionError as e:
            print(f"FAIL {fn.__name__}: {e}")
            failed += 1
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
