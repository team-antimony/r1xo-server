/* SPDX-License-Identifier: AGPL-3.0-or-later */
#include "v461_ifs_cache.h"
#include "mbedtls/aes.h"
#include "zlib/zlib.h"

#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static void put_le32(uint8_t *p, uint32_t v)
{
    p[0] = (uint8_t)(v & 0xFFu);
    p[1] = (uint8_t)((v >> 8) & 0xFFu);
    p[2] = (uint8_t)((v >> 16) & 0xFFu);
    p[3] = (uint8_t)((v >> 24) & 0xFFu);
}

static uint8_t *encode_loose(const uint8_t key[24], const char *base_name,
                             uint32_t trailer, const uint8_t *plain, size_t plain_len,
                             size_t *out_len)
{
    uLongf zlen = compressBound((uLong)plain_len);
    uint8_t *zbuf = (uint8_t *)malloc(zlen);
    uint8_t *enc;
    mbedtls_aes_context aes;
    uint32_t crc;
    size_t pos;

    assert(zbuf != NULL);
    assert(compress2(zbuf, &zlen, plain, (uLong)plain_len, Z_DEFAULT_COMPRESSION) == Z_OK);

    enc = (uint8_t *)malloc((size_t)zlen + 4);
    assert(enc != NULL);

    crc = V461_IfsNameCrc32(base_name);
    mbedtls_aes_init(&aes);
    assert(mbedtls_aes_setkey_enc(&aes, key, 192) == 0);
    for (pos = 0; pos < (size_t)zlen; pos += 0x8000u) {
        size_t clen = ((size_t)zlen - pos > 0x8000u) ? 0x8000u : ((size_t)zlen - pos);
        uint8_t iv[16], stream_block[16];
        size_t nc_off = 0;
        put_le32(iv + 0, crc);
        put_le32(iv + 4, trailer);
        put_le32(iv + 8, (uint32_t)pos);
        put_le32(iv + 12, (uint32_t)clen);
        memset(stream_block, 0, sizeof(stream_block));
        assert(mbedtls_aes_crypt_ctr(&aes, clen, &nc_off, iv, stream_block,
                                     zbuf + pos, enc + pos) == 0);
    }
    mbedtls_aes_free(&aes);
    free(zbuf);

    put_le32(enc + zlen, trailer);
    *out_len = (size_t)zlen + 4;
    return enc;
}

int main(void)
{
    static const uint8_t key[24] = {
        0x10,0x21,0x32,0x43,0x54,0x65,0x76,0x87,
        0x98,0xa9,0xba,0xcb,0xdc,0xed,0xfe,0x0f,
        0x11,0x22,0x33,0x44,0x55,0x66,0x77,0x88
    };
    uint8_t bad_key[24];
    uint8_t *payload;
    size_t payload_len = 90000; /* spans multiple 0x8000 chunks even after deflate */
    uint8_t *encoded;
    size_t encoded_len = 0;
    uint8_t *decoded = NULL;
    size_t decoded_len = 0;
    size_t i;
    uint32_t crc_lower, crc_upper;

    /* Name CRC must be case-sensitive and deterministic. */
    crc_lower = V461_IfsNameCrc32("mp_vehicle_hummv");
    crc_upper = V461_IfsNameCrc32("MP_vehicle_hummv");
    assert(crc_lower != 0);
    assert(crc_lower != crc_upper);

    /* Pseudo-random (incompressible) payload so compressed size > 0x10000 (3 chunks). */
    payload = (uint8_t *)malloc(payload_len);
    assert(payload != NULL);
    {
        uint32_t s = 0x12345678u;
        for (i = 0; i < payload_len; ++i) {
            s = s * 1664525u + 1013904223u;
            payload[i] = (uint8_t)(s >> 24);
        }
    }

    encoded = encode_loose(key, "TestModel_01", 0xDEADBEEFu, payload, payload_len, &encoded_len);
    assert(encoded_len > 0x10000u);

    /* Happy path: exact round-trip across 3 chunks. */
    assert(V461_IfsDecodeLooseFile(key, "TestModel_01", encoded, encoded_len, &decoded, &decoded_len) == 1);
    assert(decoded_len == payload_len);
    assert(memcmp(decoded, payload, payload_len) == 0);
    free(decoded);
    decoded = NULL;

    /* Wrong filename case must fail cleanly. */
    assert(V461_IfsDecodeLooseFile(key, "testmodel_01", encoded, encoded_len, &decoded, &decoded_len) == 0);
    assert(decoded == NULL);

    /* Wrong key must fail cleanly. */
    memcpy(bad_key, key, sizeof(bad_key));
    bad_key[0] ^= 0xFFu;
    assert(V461_IfsDecodeLooseFile(bad_key, "TestModel_01", encoded, encoded_len, &decoded, &decoded_len) == 0);
    assert(decoded == NULL);

    /* Short/invalid inputs must fail cleanly. */
    assert(V461_IfsDecodeLooseFile(key, "TestModel_01", encoded, 7, &decoded, &decoded_len) == 0);
    assert(V461_IfsDecodeLooseFile(key, "", encoded, encoded_len, &decoded, &decoded_len) == 0);

    free(encoded);
    free(payload);
    puts("test_v461_ifs_loose_decode: PASS");
    return 0;
}
