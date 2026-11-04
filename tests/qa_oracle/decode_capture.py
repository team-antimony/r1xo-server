"""Decode a CODOL loopback capture.

Usage: python -I decode_capture.py <capture.pcapng> <serverPort> [maxPackets]

Checks, per packet:
  * OOB text commands (FF FF FF FF prefix); records the challenge from challengeResponse.
  * Netchan header: sequence and flag bits (fragment / reliable / ack), fragment fields.
  * In-band header (server->client: serverMessageSequence, reliableAck; client->server:
    serverId, serverMessageSequence, serverCommandSequence).
  * Payload cipher with an empty key string (valid while no reliable commands exist):
    key byte = challenge ^ serverMessageSequence (^ serverId for client->server).
    Reports the first decrypted byte so the svc/clc opcode numbering can be checked.
"""
import struct
import subprocess
import sys
import zlib

TSHARK = r"C:\Program Files\Wireshark\tshark.exe"
FRAG, RELIABLE, ACK = 0x80000000, 0x40000000, 0x20000000


def packets(path):
    out = subprocess.run(
        [TSHARK, "-r", path, "-T", "fields", "-e", "frame.number", "-e", "frame.time_relative",
         "-e", "udp.srcport", "-e", "udp.dstport", "-e", "udp.payload"],
        capture_output=True, text=True, check=True).stdout
    for line in out.splitlines():
        parts = line.split("\t")
        if len(parts) < 5 or not parts[4]:
            continue
        yield int(parts[0]), float(parts[1]), int(parts[2]), int(parts[3]), bytes.fromhex(parts[4].replace(":", ""))


def xor_payload(data, key, s=b""):
    out = bytearray(data)
    j = 0
    for i in range(len(out)):
        if j >= len(s) or s[j] == 0:
            j = 0
        c = s[j] if j < len(s) else 0
        j += 1
        key = (key ^ ((c << (i & 1)) & 0xFF)) & 0xFF
        out[i] ^= key
    return bytes(out)


def printable(b, n=120):
    return "".join(chr(c) if 32 <= c < 127 else "." for c in b[:n])


def main():
    path, server_port = sys.argv[1], int(sys.argv[2])
    limit = int(sys.argv[3]) if len(sys.argv) > 3 else 400
    quiet = "--quiet" in sys.argv  # skip heartbeats and empty (EOF-only) server messages
    challenge = None
    stats = {"oob": 0, "frag": 0, "ack": 0, "plain": 0}
    for n, (num, t, sport, dport, data) in enumerate(packets(path)):
        if n >= limit:
            break
        to_server = dport == server_port
        d = "C->S" if to_server else "S->C"
        if data[:4] == b"\xff\xff\xff\xff":
            stats["oob"] += 1
            text = data[4:]
            if quiet and text.startswith((b"heartbeat", b"statResponse")):
                continue
            print(f"#{num:5} {t:8.3f} {d} OOB  {printable(text)}")
            if text.startswith(b"challengeResponse"):
                digits = text.split()[1].split(b"\0")[0] if len(text.split()) > 1 else b""
                try:
                    challenge = int(digits)
                except ValueError:
                    pass
            continue
        if len(data) < 4:
            print(f"#{num:5} {t:8.3f} {d} short {data.hex()}")
            continue
        hdr = struct.unpack_from("<I", data)[0]
        seq = hdr & 0x1FFFFFFF
        if hdr & FRAG:
            kind = "ACK " if hdr & ACK else ("FRGR" if hdr & RELIABLE else "FRAG")
            stats["ack" if hdr & ACK else "frag"] += 1
            if len(data) >= 10:
                idx, last, size, length = struct.unpack_from("<BBHH", data, 4)
                extra = f"idx={idx} last={last} size={size} len={length}"
                if size != 1154:
                    extra += "  <-- size != 1154"
                if hdr & ACK and len(data) >= 26:
                    extra += " bitmap=" + data[10:26].hex()
            else:
                extra = data.hex()
            print(f"#{num:5} {t:8.3f} {d} {kind} seq={seq} {extra}")
            continue
        stats["plain"] += 1
        body = data[4:]
        if to_server:
            if len(body) < 9:
                print(f"#{num:5} {t:8.3f} {d} SEQ  seq={seq} short body {body.hex()}")
                continue
            server_id = body[0]
            sms, scs = struct.unpack_from("<II", body, 1)
            line = f"#{num:5} {t:8.3f} {d} SEQ  seq={seq} serverId={server_id} sms={sms} scs={scs} len={len(body)}"
            if challenge is not None:
                key = (server_id ^ challenge ^ sms) & 0xFF
                dec = xor_payload(body[9:], key)
                line += f" | dec[0:8]={dec[:8].hex()} op3bits={dec[0] & 7 if dec else None}"
            print(line)
        else:
            # The client rereads the netchan sequence as serverMessageSequence.
            if len(body) < 4:
                print(f"#{num:5} {t:8.3f} {d} SEQ  seq={seq} short body {body.hex()}")
                continue
            sms = seq
            ack = struct.unpack_from("<I", body)[0]
            zflag = ack >> 31
            if quiet and len(body) <= 5:
                stats["empty"] = stats.get("empty", 0) + 1
                continue
            line = f"#{num:5} {t:8.3f} {d} SEQ  seq={seq} ack={ack & 0x7FFFFFFF} zlib={zflag} len={len(body)}"
            if challenge is not None:
                key = (challenge ^ sms) & 0xFF
                dec = xor_payload(body[4:], key)
                line += f" | dec[0:8]={dec[:8].hex()}"
                if zflag:
                    try:
                        dec = zlib.decompress(dec)
                        line += f" inflated={len(dec)} first={dec[:8].hex()}"
                    except zlib.error as e:
                        line += f" zlib-fail({e})"
                line += f" op={dec[0] if dec else None}"
            print(line)
    print("challenge:", challenge, "counts:", stats)


if __name__ == "__main__":
    main()
