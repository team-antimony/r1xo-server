"""Decrypt and inflate a CoDOL QA 3.3.3.3 fastfile (version 423) to its zone image.

Same container as 1.1.1.13 (src/codol/assets/codol_fastfile.c): 0x115-byte header ("IWff0100" or "IWffu100",
u32 version, then a 256-byte RSAblob at 0x15 holding the AES-192 key and 16-byte IV), AES-CTR
body; signed files carry an "IWffs100" block whose SHA-256 table covers every 0x2000-byte block. QA's loader
(qa3333.exe sub_4847E0 / key unwrap sub_4843F0) checks version 423 and uses the RSA key at 0xC59FA0, which is
byte-identical to the 1.1.1.13 key (SHA-256 3a2f7891...), so c1_keys.bin or C1.exe opens QA archives too.

Usage: uv run --with cryptography python -I tools/codol_qa_fastfile.py <file.ff> <keys: c1_keys.bin or exe> <out.zone>
No key material is printed or written.
"""
import hashlib
import struct
import sys
import zlib

from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

FF_HEADER = 0x115
FF_BLOCK = 0x2000
QA_VERSION = 423
C1_VERSION = 334
DER_SIZE = 1191
DER_SHA256 = '3a2f7891ac98f1fdf6a9a221c5586725157df270d6831e0ff82c383cd262cbb5'
C1_IWD_BLOB_SIZE = 256           # c1_keys.bin = IWD blob, then the RSA DER
C1_DER_OFFSET = 0x83C248         # in C1.exe
QA_DER_OFFSET = 0x859FA0         # in qa3333.exe / codoMP_client_shipRetail_loosefs_v2.exe


def load_key(path):
    data = open(path, 'rb').read()
    if len(data) == C1_IWD_BLOB_SIZE + DER_SIZE:
        der = data[C1_IWD_BLOB_SIZE:]
    else:
        der = next((data[o:o + DER_SIZE] for o in (QA_DER_OFFSET, C1_DER_OFFSET)
                    if hashlib.sha256(data[o:o + DER_SIZE]).hexdigest() == DER_SHA256), b'')
    if hashlib.sha256(der).hexdigest() != DER_SHA256:
        raise SystemExit('%s: no CoDOL archive key at the known offsets' % path)
    return serialization.load_der_private_key(der, password=None)


def ctr(key, iv, data):
    """AES-CTR with the counter incremented little-endian from byte 0 (codol_fastfile.c ctr())."""
    blocks = (len(data) + 15) // 16
    start = int.from_bytes(iv, 'little')
    counters = b''.join(((start + n) % (1 << 128)).to_bytes(16, 'little') for n in range(blocks))
    stream = Cipher(algorithms.AES(key), modes.ECB()).encryptor().update(counters)
    return bytes(a ^ b for a, b in zip(data, stream))


def open_fastfile(path, key):
    raw = open(path, 'rb').read()
    magic, version = raw[:8], struct.unpack_from('<I', raw, 8)[0]
    if magic not in (b'IWff0100', b'IWffu100'):
        raise SystemExit('%s: not a CoDOL fastfile (%r)' % (path, magic))
    if version not in (QA_VERSION, C1_VERSION):
        raise SystemExit('%s: version %d, expected %d (QA) or %d (1.1.1.13)' % (path, version, QA_VERSION, C1_VERSION))
    # QA's unwrap (sub_4843F0) calls rsa_decrypt_key_ex(..., hash sha256, padding 1): PKCS #1 v1.5, where
    # 1.1.1.13 archives use OAEP. Chosen by version: a v1.5 attempt on OAEP data does not reliably fail
    # (implicit rejection returns random bytes).
    blob = raw[0x15:0x15 + 256]
    if version == QA_VERSION:
        key_iv = key.decrypt(blob, padding.PKCS1v15())
    else:
        key_iv = key.decrypt(blob, padding.OAEP(mgf=padding.MGF1(hashes.SHA256()), algorithm=hashes.SHA256(),
                                                label=None))
    if len(key_iv) != 40:
        raise SystemExit('unexpected key blob size %d' % len(key_iv))
    aes_key, iv = key_iv[:24], key_iv[24:40]
    body = raw[FF_HEADER:]
    if magic == b'IWffu100':
        compressed = ctr(aes_key, iv, body)
    else:
        if len(body) % FF_BLOCK or len(body) < 3 * FF_BLOCK:
            raise SystemExit('signed body is not whole blocks')
        header = ctr(aes_key, iv, body[:FF_BLOCK])
        if header[:8] != b'IWffs100' or hashlib.sha256(header[0x12c:0x1fd0]).digest() != header[0xc:0x2c]:
            raise SystemExit('signed header check failed')
        out, section, table, index = [], 0, b'', 0
        for i in range(1, len(body) // FF_BLOCK):
            block = body[i * FF_BLOCK:(i + 1) * FF_BLOCK]
            if not index:
                entry = header[0x150 + section * 32:0x150 + section * 32 + 32]
                table = ctr(aes_key, entry[:16], block)
                if hashlib.sha256(table).digest() != entry:
                    raise SystemExit('hash table %d mismatch' % section)
                index = 1
            else:
                entry = table[(index - 1) * 32:index * 32]
                plain = ctr(aes_key, entry[:16], block)
                if hashlib.sha256(plain).digest() != entry:
                    raise SystemExit('block %d hash mismatch' % i)
                out.append(plain)
                index += 1
                if index == 257:
                    section, index = section + 1, 0
        compressed = b''.join(out)
    inflater = zlib.decompressobj()
    zone = inflater.decompress(compressed)
    return version, magic.decode(), zone


def main():
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    version, magic, zone = open_fastfile(sys.argv[1], load_key(sys.argv[2]))
    open(sys.argv[3], 'wb').write(zone)
    print('%s: %s v%d -> %d zone bytes, head %s' % (sys.argv[1], magic, version, len(zone), zone[:64].hex()))


if __name__ == '__main__':
    main()
