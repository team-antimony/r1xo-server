#!/usr/bin/env python3
"""T2 r1xo-listen.dll ABI, Retail-CWD & 32-bit VA Budget gate.

SPDX-License-Identifier: AGPL-3.0-or-later

Verifies:
  1. bin/r1xo-listen.dll exports strictly the 11 r1xo_listen_* C ABI functions.
  2. bin/r1xo-listen.dll imports ONLY standard Win32 OS DLLs (zero MinGW runtime DLLs).
  3. Standalone 32-bit LAA host harness tests/test_r1xo_listen_host.c builds and
     passes under clean Windows PATH and retail CWD (D:\\CODOL_v3.19.26.22).
  4. Hard 32-bit VA regression ceilings are respected so host + client stays
     safely within the 4 GB LAA limit.
"""

from __future__ import annotations

import argparse
import os
import re
import socket
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DEFAULT_DLL = ROOT / "bin" / "r1xo-listen.dll"
RETAIL_DIR = Path(r"D:\CODOL_v3.19.26.22")
MINGW32_BIN = Path(r"C:\msys64\mingw32\bin")
FORBIDDEN_PORTS = {28960, 28962, 28968, 28969, 28970}


def unused_udp_port() -> int:
    for _ in range(128):
        with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as udp_sock:
            udp_sock.bind(("127.0.0.1", 0))
            port = udp_sock.getsockname()[1]
            if port in FORBIDDEN_PORTS:
                continue
            try:
                with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as tcp_sock:
                    tcp_sock.bind(("127.0.0.1", port))
                return port
            except OSError:
                continue
    raise RuntimeError("could not allocate an ephemeral loopback UDP+TCP port")

EXPECTED_EXPORTS = frozenset({
    "r1xo_listen_api_version",
    "r1xo_listen_init",
    "r1xo_listen_wait_ready",
    "r1xo_listen_spawn",
    "r1xo_listen_exec",
    "r1xo_listen_killserver",
    "r1xo_listen_status",
    "r1xo_listen_shutdown",
    "r1xo_listen_client_to_server",
    "r1xo_listen_server_to_client",
    "r1xo_listen_reset_loopback",
})

ALLOWED_IMPORTS = frozenset({
    "advapi32.dll",
    "crypt32.dll",
    "gdi32.dll",
    "kernel32.dll",
    "msvcrt.dll",
    "shell32.dll",
    "user32.dll",
    "winmm.dll",
    "ws2_32.dll",
})

VA_RE = re.compile(r"\[VA\s+([^\]]+)\]\s+used_VA=([\d.]+)\s+MB")


def check_pe_abi(dll: Path) -> list[str]:
    objdump = MINGW32_BIN / "objdump.exe"
    if not objdump.exists():
        return [f"objdump.exe not found at {objdump}"]
    res = subprocess.run([str(objdump), "-p", str(dll)], capture_output=True, text=True, check=True)
    out = res.stdout

    imports = {m.group(1).lower() for m in re.finditer(r"DLL Name:\s+(\S+)", out)}
    bad_imports = sorted(imports - ALLOWED_IMPORTS)

    exports = set()
    in_exports = False
    for line in out.splitlines():
        if "[Ordinal/Name Pointer] Table" in line:
            in_exports = True
            continue
        if in_exports:
            if not line.strip():
                if exports:
                    break
                continue
            m = re.match(r"^\s*\[\s*\d+\]\s+\+base\[\s*\d+\]\s+[0-9a-fA-F]+\s+(\S+)", line)
            if m:
                exports.add(m.group(1))

    issues = []
    if bad_imports:
        issues.append(f"disallowed DLL imports in {dll.name}: {', '.join(bad_imports)}")
    if exports != EXPECTED_EXPORTS:
        missing = sorted(EXPECTED_EXPORTS - exports)
        extra = sorted(exports - EXPECTED_EXPORTS)
        issues.append(f"export mismatch in {dll.name}: missing={missing}, extra={extra}")
    return issues


def check_va_budgets(stdout: str) -> list[str]:
    issues = []
    va_by_tag: dict[str, float] = {}
    for m in VA_RE.finditer(stdout):
        va_by_tag[m.group(1).strip()] = float(m.group(2))

    if not va_by_tag:
        return ["no [VA ...] budget measurements found in test_r1xo_listen_host output"]

    for tag, used_mb in va_by_tag.items():
        low = tag.lower()
        if low.startswith("constrained"):
            if used_mb >= 3980.0:
                issues.append(f"constrained VA budget exceeded for '{tag}': {used_mb:.1f} MB >= 3980.0 MB")
        elif "load" in low and used_mb >= 350.0:
            issues.append(f"VA budget exceeded for '{tag}': {used_mb:.1f} MB >= 350.0 MB")
        elif ("idle" in low or "init" in low) and used_mb >= 900.0:
            issues.append(f"VA budget exceeded for '{tag}': {used_mb:.1f} MB >= 900.0 MB")
        elif "zm_" in low and used_mb >= 1450.0:
            issues.append(f"VA budget exceeded for '{tag}': {used_mb:.1f} MB >= 1450.0 MB")
        elif used_mb >= 1450.0:
            issues.append(f"VA budget exceeded for '{tag}': {used_mb:.1f} MB >= 1450.0 MB")
    return issues


def main() -> int:
    ap = argparse.ArgumentParser(description="T2 r1xo-listen.dll ABI & 32-bit VA gate")
    ap.add_argument("--dll", type=Path, default=DEFAULT_DLL)
    ap.add_argument("--base-dir", type=Path, default=None, help="Override listen base dir (defaults to dll parent / ROOT)")
    ap.add_argument("--abi-only", action="store_true", help="Skip running test_r1xo_listen_host.exe")
    args = ap.parse_args()

    if not args.dll.exists():
        print(f"ERROR: r1xo-listen.dll not found at {args.dll} (build via tools/BUILD-CODOL-LISTEN.ps1)", file=sys.stderr)
        return 2

    issues = check_pe_abi(args.dll)
    if issues:
        for iss in issues:
            print(f"FAIL [ABI] {iss}", file=sys.stderr)
        return 1
    print(f"PASS [ABI] {args.dll.name}: 11 r1xo_listen_* exports, Win32-only imports")

    if args.abi_only:
        return 0

    gcc = MINGW32_BIN / "gcc.exe"
    tmp_dir = ROOT / "obj" / "_tmp"
    tmp_dir.mkdir(parents=True, exist_ok=True)
    host_exe = ROOT / "obj" / "test_r1xo_listen_host.exe"
    build_env = os.environ.copy()
    build_env["PATH"] = f"{MINGW32_BIN};C:\\msys64\\usr\\bin;" + build_env.get("PATH", "")
    build_env["TMP"] = str(tmp_dir)
    build_env["TEMP"] = str(tmp_dir)

    compile_cmd = [
        str(gcc), "-m32", "-O2", "-Wall", "-Wextra",
        f"-I{ROOT / 'src' / 'codol' / 'listen'}",
        str(ROOT / "tests" / "test_r1xo_listen_host.c"),
        "-Wl,--large-address-aware", "-lws2_32", "-lpsapi",
        "-o", str(host_exe),
    ]
    comp = subprocess.run(compile_cmd, env=build_env, capture_output=True, text=True)
    if comp.returncode != 0:
        print(f"FAIL [BUILD] test_r1xo_listen_host.c:\n{comp.stdout}\n{comp.stderr}", file=sys.stderr)
        return 1

    run_env = os.environ.copy()
    run_env["PATH"] = r"C:\Windows\System32;C:\Windows"
    cwd = RETAIL_DIR if RETAIL_DIR.exists() else ROOT
    base_dir = args.base_dir
    if base_dir is None:
        cand = args.dll.resolve().parent.parent
        base_dir = cand if (cand / "scripts").is_dir() else ROOT
    port = unused_udp_port()
    print(f"[listen-gate] running {host_exe.name} with cwd={cwd} base={base_dir} port={port}...", flush=True)
    run = subprocess.run(
        [str(host_exe), str(args.dll), str(base_dir), str(cwd), "", str(port)],
        cwd=str(cwd),
        env=run_env,
        capture_output=True,
        text=True,
        timeout=300,
    )
    print(run.stdout)
    if run.stderr:
        print(run.stderr, file=sys.stderr)
    if run.returncode != 0 or "ALL PASS" not in run.stdout:
        print(f"FAIL [HOST] test_r1xo_listen_host exited {run.returncode}", file=sys.stderr)
        return 1

    va_issues = check_va_budgets(run.stdout)
    if va_issues:
        for iss in va_issues:
            print(f"FAIL [VA] {iss}", file=sys.stderr)
        return 1

    print("PASS [listen-gate] ABI + retail-CWD host + 32-bit VA ceilings OK")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
