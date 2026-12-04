"""Parse and validate an IW4/CoDOL server demo (``demos/*.dm_1``).

The server writes the file in three places (``src/sv_demo.c``):

  0x02  header       i32 protocol, i32 -1, i32 0, i32 0
  0x00  message      i32 sequence, i32 length, payload (length < 0 ends the file)
  0x01  archive      i32 index, 48 bytes (origin, velocity, two longs, command
                     time, viewangles) -- one per executed client command, so a
                     player's own demo can follow the recorded camera above the
                     30 Hz snapshot rate
  0x00/i32 -1/i32 -1 trailer

``SV_RecordClient`` writes one 0x00 record carrying the gamestate before any
snapshot, so a demo is self-contained from the moment recording starts.
``test_codol_spec_qa.py --demo-probe`` records a live stream and runs this
parser; it also works standalone:

    python tests/test_codol_demo.py <path.dm_1> [--quiet]
"""

import argparse
import json
import math
import struct
import sys


class DemoError(Exception):
    pass


def parse_demo(data):
    """Return a summary dict, raising DemoError on a structural problem."""
    if len(data) < 5:
        raise DemoError("file is shorter than the header")
    pos = 0
    protocol = None
    messages = []
    archives = []
    first_payload = None
    terminated = False

    def take(count):
        nonlocal pos
        if pos + count > len(data):
            raise DemoError(f"truncated at {pos}: need {count} bytes")
        chunk = data[pos:pos + count]
        pos += count
        return chunk

    while pos < len(data):
        kind = take(1)[0]
        if kind == 2:
            if protocol is not None:
                raise DemoError("second header record")
            protocol, datalen, a, b = struct.unpack("<iiii", take(16))
            if protocol <= 0 or protocol > 0x7FFF:
                raise DemoError(f"implausible protocol {protocol}")
            if datalen != -1:
                raise DemoError(f"header datalen is {datalen}, not -1")
            if (a, b) != (0, 0):
                raise DemoError(f"header reserved words are {a},{b}, not 0,0")
        elif kind == 0:
            sequence, length = struct.unpack("<ii", take(8))
            if length < 0:
                # Trailer: a second -1 follows (SV_StopRecord writes two).
                rest = take(len(data) - pos)
                terminated = True
                if rest and rest != b"\xff\xff\xff\xff":
                    raise DemoError(f"{len(rest)} stray bytes after the trailer")
                break
            if length > len(data) - pos:
                raise DemoError(f"message length {length} runs past the file")
            payload = take(length)
            messages.append((sequence, length))
            if first_payload is None:
                first_payload = payload
        elif kind == 1:
            index, = struct.unpack("<i", take(4))
            if index < 0 or index > 255:
                raise DemoError(f"archive index {index} outside 0..255")
            origin = struct.unpack("<fff", take(12))
            velocity = struct.unpack("<fff", take(12))
            a, b, command_time = struct.unpack("<iii", take(12))
            angles = struct.unpack("<fff", take(12))
            for value in origin + velocity + angles:
                if not math.isfinite(value):
                    raise DemoError(f"archive {index} carries a non-finite value")
            archives.append({
                "index": index, "origin": origin, "velocity": velocity,
                "angles": angles, "commandTime": command_time,
                "reserved": (a, b),
            })
        else:
            raise DemoError(f"unknown record type {kind} at offset {pos - 1}")

    if protocol is None:
        raise DemoError("no header record")
    if not messages:
        raise DemoError("no server messages")
    if not terminated:
        raise DemoError("no end-of-demo trailer")

    spans = [max(o[i] for o in (a["origin"] for a in archives)) -
             min(o[i] for o in (a["origin"] for a in archives))
             for i in range(3)] if archives else [0.0, 0.0, 0.0]
    return {
        "protocol": protocol,
        "bytes": len(data),
        "messages": len(messages),
        "first_message_payload": len(first_payload) if first_payload else 0,
        "archives": len(archives),
        "archive_span": spans,
        "archive_zero_velocity": bool(archives) and all(
            v == 0.0 for a in archives for v in a["velocity"]),
        "archive_first_time": archives[0]["commandTime"] if archives else None,
        "archive_last_time": archives[-1]["commandTime"] if archives else None,
        "sequences": [s for s, _ in messages[:3]] + ([messages[-1][0]] if messages else []),
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("path")
    parser.add_argument("--quiet", action="store_true")
    args = parser.parse_args()
    data = open(args.path, "rb").read()
    try:
        summary = parse_demo(data)
    except DemoError as error:
        print(f"invalid: {error}")
        return 1
    if not args.quiet:
        print(json.dumps(summary, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
