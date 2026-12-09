"""Record a demo on a running r1xo server and validate it.

Unlike ``test_codol_spec_qa.py`` this starts nothing: it talks to an already
running server over RCON, records every active client for a few seconds, stops,
and parses the produced ``demos/*.dm_1`` with ``test_codol_demo.py``. Use it on
a live match (for example port 28968) while a human is connected, because a bot
is never sent snapshots (``SV_SendClientMessages`` skips NA_BOT) and its demo
would hold the gamestate only.

    python tools/capture-demo.py --port 28968 --seconds 20
    python tools/capture-demo.py --port 28968 --home D:/r1xo-dev/r1xo-server/server/data/home/mp-28968
"""

import argparse
import json
import re
import socket
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))
from test_codol_demo import DemoError, parse_demo  # noqa: E402


def rcon(port, password, command, timeout=1.0):
    message = b"\xff\xff\xff\xffrcon \"" + password.encode("ascii") + b"\" " + command.encode("ascii")
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as sock:
        sock.bind(("127.0.0.1", 0))
        sock.settimeout(timeout)
        sock.sendto(message, ("127.0.0.1", port))
        try:
            raw = sock.recv(65536)
        except (socket.timeout, ConnectionResetError):
            return ""
    if raw.startswith(b"\xff\xff\xff\xff"):
        raw = raw[4:]
    if raw.startswith(b"print\n"):
        raw = raw[6:]
    return raw.decode("ascii", errors="replace").strip()


def default_home(port, kind):
    name = kind if port == (28966 if kind == "zm" else 28962) else f"{kind}-{port}"
    return ROOT.parent / "r1xo-server" / "server" / "data" / "home" / name


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--port", type=int, default=28968)
    parser.add_argument("--kind", choices=("mp", "zm"), default="mp",
                        help="match kind, only used to derive the default home")
    parser.add_argument("--home", type=Path, default=None,
                        help="server fs_homepath (default: data/home/<kind>[-<port>])")
    parser.add_argument("--password", default="r1modlocal")
    parser.add_argument("--seconds", type=int, default=20)
    parser.add_argument("--pattern", default="codolqa_")
    args = parser.parse_args()

    status = rcon(args.port, args.password, "r1xo_status")
    if "r1xo_status" not in status:
        raise SystemExit(f"no r1xo_status reply on 127.0.0.1:{args.port}")
    humans = int(re.search(r"humans=(\d+)", status).group(1))
    print(status)
    if humans < 1:
        raise SystemExit("no human client connected: a bot demo would only hold the gamestate")

    home = (args.home or default_home(args.port, args.kind)).resolve()
    folder = home / "demos"
    started = time.time() - 2
    # record all covers the human(s) and any bots; the name argument is ignored
    # for "all", so files are demo_<playerid>_<nnnn>.dm_1.
    reply = rcon(args.port, args.password, f"record all {args.pattern}")
    print("record:", reply or "(no reply)")
    time.sleep(args.seconds)
    print("stoprecord:", rcon(args.port, args.password, "stoprecord all") or "(no reply)")

    files = [p for p in sorted(folder.glob("*.dm_1"), key=lambda p: p.stat().st_mtime)
             if p.stat().st_mtime >= started]
    if not files:
        raise SystemExit(f"no new demo under {folder}")
    failed = False
    for path in files:
        entry = {"path": str(path), "size": path.stat().st_size}
        try:
            entry.update(parse_demo(path.read_bytes()))
            print(json.dumps(entry, indent=2))
            if entry["archives"] == 0:
                print(f"warning: {path.name} has no per-command archive records")
            if entry["archive_zero_velocity"]:
                print(f"note: {path.name} archives carry zero velocity (SV_WriteDemoArchive layout)")
        except DemoError as error:
            print(f"invalid: {path.name}: {error}")
            failed = True
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
