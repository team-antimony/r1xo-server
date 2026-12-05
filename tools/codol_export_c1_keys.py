#!/usr/bin/env python3
"""Write c1_keys.bin from any CoD Online program that carries the archive keys.

The server reads exactly two regions: the 256-byte RSA-OAEP blob that encrypts
the 24-byte IWD archive key, and the 1191-byte RSA private key (DER) that
decrypts it and the per-fastfile key blob in every .ff header. c1_keys.bin is
those two regions back to back (1447 bytes).

Both regions are located by their SHA-256, never by a fixed offset, because
every program that carries them is accepted:

    1.1.1.13        C1.exe                          file 0x838b20 / 0x83c248
    3.19.26.22      codoMP_client_shipRetail.exe    moved by the packer
    3.19.26.22      cod319_1649370_unpacked.exe     moved by the linker
    any             an existing c1_keys.bin         blob then DER

So a hoster with only the 3.19 client can regenerate the key file from the
program they already run, without a 1.1.1.13 installation:

    python tools/codol_export_c1_keys.py "<install>/codoMP_client_shipRetail.exe" data/base/c1_keys.bin

The output is the game's archive decryption key: keep it with the game files,
never in a repository or a published image.

SPDX-License-Identifier: AGPL-3.0-or-later
"""
import hashlib
import sys

BLOB_SIZE = 256
BLOB_SHA = "e0ad40d9aef669c1a49a5b7da0e316ff7042e271ffd61cf134012b4bfb393cb3"
DER_SIZE = 1191
DER_SHA = "3a2f7891ac98f1fdf6a9a221c5586725157df270d6831e0ff82c383cd262cbb5"
C1_BLOB_OFFSET = 0x838B20
C1_DER_OFFSET = 0x83C248
KEYS_SIZE = BLOB_SIZE + DER_SIZE


def _sha(data):
    return hashlib.sha256(data).hexdigest()


def _find(image, size, expected, c1_offset, is_der):
    """Offset of the block with digest `expected`, or -1. Mirrors the server's
    CODOL_ReadVerifiedClientRegion: C1's position first, then a scan."""
    if image[c1_offset:c1_offset + size] and \
            _sha(image[c1_offset:c1_offset + size]) == expected:
        return c1_offset
    if is_der:
        at = image.find(b"\x30\x82")
        while at >= 0:
            if at + 4 <= len(image) and \
                    ((image[at + 2] << 8) | image[at + 3]) == size - 4 and \
                    _sha(image[at:at + size]) == expected:
                return at
            at = image.find(b"\x30\x82", at + 1)
        return -1
    for at in range(0, len(image) - size + 1, 8):
        if _sha(image[at:at + size]) == expected:
            return at
    return -1


def read_regions(carrier):
    """Return (blob, der, blob_offset, der_offset) from a carrier file's bytes.

    Raises ValueError when the bytes are not a carrier of the pinned regions.
    """
    if len(carrier) == KEYS_SIZE:
        blob, der = carrier[:BLOB_SIZE], carrier[BLOB_SIZE:]
        if _sha(blob) != BLOB_SHA or _sha(der) != DER_SHA:
            raise ValueError("a %d-byte file, but not the two pinned regions"
                             % KEYS_SIZE)
        return blob, der, 0, BLOB_SIZE
    blob_at = _find(carrier, BLOB_SIZE, BLOB_SHA, C1_BLOB_OFFSET, False)
    if blob_at < 0:
        raise ValueError("no IWD key blob (sha256 %s...)" % BLOB_SHA[:12])
    der_at = _find(carrier, DER_SIZE, DER_SHA, C1_DER_OFFSET, True)
    if der_at < 0:
        raise ValueError("no RSA private key (sha256 %s...)" % DER_SHA[:12])
    return (carrier[blob_at:blob_at + BLOB_SIZE],
            carrier[der_at:der_at + DER_SIZE], blob_at, der_at)


def export(carrier_path, out_path, check=False):
    """Write (or with check, only verify) out_path. Returns (ok, message)."""
    try:
        with open(carrier_path, "rb") as handle:
            carrier = handle.read()
    except OSError as error:
        return False, "cannot read %s: %s" % (carrier_path, error.strerror or error)
    try:
        blob, der, blob_at, der_at = read_regions(carrier)
    except ValueError as error:
        return False, "%s: %s" % (carrier_path, error)
    where = "IWD key blob at 0x%x, RSA key at 0x%x" % (blob_at, der_at)
    if check:
        return True, "%s carries the archive keys (%s)" % (carrier_path, where)
    try:
        with open(out_path, "wb") as handle:
            handle.write(blob)
            handle.write(der)
    except OSError as error:
        return False, "cannot write %s: %s" % (out_path, error.strerror or error)
    return True, "wrote %s (%d bytes; %s)" % (out_path, KEYS_SIZE, where)


def main(argv):
    args = argv[1:]
    check = "--check" in args
    args = [arg for arg in args if arg != "--check"]
    if len(args) != (1 if check else 2):
        print(__doc__.strip().splitlines()[0])
        print("usage: codol_export_c1_keys.py <carrier> <out c1_keys.bin> [--check]")
        return 2
    ok, message = export(args[0], args[0] if check else args[1], check)
    print(message, file=sys.stdout if ok else sys.stderr)
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
