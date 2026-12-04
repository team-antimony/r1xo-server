/* CoDOL 1.1.1.13 (version 334) and QA 3.3.3.3 (version 423) native fastfile
 * decryption and inflation. The archive contents remain user-owned; only format
 * code lives here. SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_assets.h"
#include "codol_client_crypto.h"
#include "mbedtls/aes.h"
#include "mbedtls/ctr_drbg.h"
#include "mbedtls/entropy.h"
#include "mbedtls/pk.h"
#include "mbedtls/rsa.h"
#include "mbedtls/sha256.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define FF_HEADER 0x115u
#define FF_VERSION_C1 334u
#define FF_VERSION_QA 423u
#define FF_VERSION_319                                                         \
  461u /* CoD Online 3.19.26.22: same container and key as QA (checked         \
          2026-11-17) */
#define FF_BLOCK 0x2000u

static void wipe(void *p, size_t n) {
  volatile uint8_t *b = p;
  while (n--)
    *b++ = 0;
}

static int ctr(mbedtls_aes_context *aes, const uint8_t iv[16],
               const uint8_t *in, uint8_t *out, size_t size) {
  uint8_t counter[16], stream[16];
  size_t offset, i, n;
  int ok = 0;
  memcpy(counter, iv, 16);
  for (offset = 0; offset < size; offset += n) {
    if (mbedtls_aes_crypt_ecb(aes, MBEDTLS_AES_ENCRYPT, counter, stream))
      goto done;
    n = size - offset;
    if (n > 16)
      n = 16;
    for (i = 0; i < n; ++i)
      out[offset + i] = in[offset + i] ^ stream[i];
    for (i = 0; i < 16; ++i)
      if (++counter[i])
        break;
  }
  ok = 1;
done:
  wipe(counter, sizeof(counter));
  wipe(stream, sizeof(stream));
  return ok;
}

static int hash_matches(const uint8_t *data, size_t size,
                        const uint8_t *expected) {
  uint8_t digest[32];
  return !mbedtls_sha256_ret(data, size, digest, 0) &&
         !memcmp(digest, expected, 32);
}

/* Why the last CODOL_OpenFastFile failed, for the mount error path. */
static const char *open_failure = "";
const char *CODOL_FastFileOpenFailure(void) { return open_failure; }

int CODOL_OpenFastFile(codol_zone_t *out, const char *path,
                       const char *client_exe) {
  FILE *file;
  long file_size;
  uint8_t *raw;
  int ok;
  open_failure = "archive format";
  if (!out || !path) {
    open_failure = "no path";
    return 0;
  }
  if (!(file = fopen(path, "rb"))) {
    open_failure = "fopen failed";
    return 0;
  }
  if (fseek(file, 0, SEEK_END) || (file_size = ftell(file)) < FF_HEADER ||
      (unsigned long)file_size > CODOL_ASSET_LIMIT ||
      fseek(file, 0, SEEK_SET)) {
    open_failure = "size/seek";
    fclose(file);
    return 0;
  }
  raw = malloc(file_size);
  if (!raw || fread(raw, 1, file_size, file) != (size_t)file_size) {
    open_failure = raw ? "short read" : "malloc(file image) failed";
    free(raw);
    fclose(file);
    return 0;
  }
  fclose(file);
  ok = CODOL_OpenFastFileImage(out, raw, (size_t)file_size, client_exe);
  free(raw);
  return ok;
}

int CODOL_OpenFastFileImage(codol_zone_t *out, const uint8_t *raw,
                            size_t file_size, const char *client_exe) {
  uint8_t *compressed = NULL, *zone = NULL;
  uint8_t key_iv[40] = {0}, header[FF_BLOCK], table[FF_BLOCK];
  size_t body_size, compressed_size = 0, zone_size = 0, i, section = 0,
                    table_index = 0;
  mbedtls_aes_context aes;
  int ok = 0, unsigned_file, unwrapped;
  uint32_t version;
  open_failure = "archive format";
  if (!out || !raw) {
    open_failure = "no image";
    return 0;
  }
  if (file_size < FF_HEADER || file_size > CODOL_ASSET_LIMIT) {
    open_failure = "size";
    return 0;
  }
  mbedtls_aes_init(&aes);
  unsigned_file = !memcmp(raw, "IWffu100", 8);
  version = (uint32_t)raw[8] | (uint32_t)raw[9] << 8 | (uint32_t)raw[10] << 16 |
            (uint32_t)raw[11] << 24;
  if ((!unsigned_file && memcmp(raw, "IWff0100", 8)) ||
      (version != FF_VERSION_C1 && version != FF_VERSION_QA &&
       version != FF_VERSION_319))
    goto done;
  body_size = file_size - FF_HEADER;
  if (!body_size ||
      (!unsigned_file && (body_size % FF_BLOCK || body_size < 3 * FF_BLOCK)))
    goto done;
  /* Same container and key; the 256-byte key blob at 0x15 is OAEP in 1.1.1.13,
   * PKCS #1 v1.5 in QA. */
  unwrapped = version == FF_VERSION_QA || version == FF_VERSION_319
                  ? CODOL_DecryptClientMaterialPkcs1(client_exe, raw + 0x15,
                                                     key_iv, sizeof(key_iv))
                  : CODOL_DecryptClientMaterial(client_exe, raw + 0x15, key_iv,
                                                sizeof(key_iv));
  if (!unwrapped || mbedtls_aes_setkey_enc(&aes, key_iv, 192))
    goto done;
  compressed = malloc(body_size);
  if (!compressed) {
    open_failure = "malloc(body) failed";
    goto done;
  }
  if (unsigned_file) {
    if (!ctr(&aes, key_iv + 24, raw + FF_HEADER, compressed, body_size))
      goto done;
    compressed_size = body_size;
  } else {
    if (!ctr(&aes, key_iv + 24, raw + FF_HEADER, header, FF_BLOCK) ||
        memcmp(header, "IWffs100", 8) ||
        !hash_matches(header + 0x12c, 0x1fd0 - 0x12c, header + 0xc))
      goto done;
    for (i = 1; i < body_size / FF_BLOCK; ++i) {
      const uint8_t *entry;
      if (!table_index) {
        if (section >= (0x1fd0 - 0x150) / 32)
          goto done;
        entry = header + 0x150 + section * 32;
        if (!ctr(&aes, entry, raw + FF_HEADER + i * FF_BLOCK, table,
                 FF_BLOCK) ||
            !hash_matches(table, FF_BLOCK, entry))
          goto done;
        table_index = 1;
      } else {
        entry = table + (table_index - 1) * 32;
        if (!ctr(&aes, entry, raw + FF_HEADER + i * FF_BLOCK,
                 compressed + compressed_size, FF_BLOCK) ||
            !hash_matches(compressed + compressed_size, FF_BLOCK, entry))
          goto done;
        compressed_size += FF_BLOCK;
        if (++table_index == 257) {
          ++section;
          table_index = 0;
        }
      }
    }
  }
  /* Signed-block files contain zlib padding to the last block boundary. */
  if (!CODOL_Inflate(compressed, compressed_size, &zone, &zone_size, 0,
                     !unsigned_file)) {
    /* An unsigned zone as Atlas writes it and the client reads it (a usermap):
     * only the file's first 256 KB is encrypted, the rest of the body is stored
     * as it is. One usermaps folder then serves client and server. A wrong
     * guess cannot pass: zlib rejects the stream. */
    const size_t first = 0x40000u - FF_HEADER;
    if (!unsigned_file || body_size <= first)
      goto done;
    memcpy(compressed + first, raw + FF_HEADER + first, body_size - first);
    if (!CODOL_Inflate(compressed, compressed_size, &zone, &zone_size, 0, 0))
      goto done;
  }
  ok = CODOL_OpenZoneImage(out, zone, zone_size);
  if (ok)
    out->version = version;
done:
  mbedtls_aes_free(&aes);
  wipe(key_iv, sizeof(key_iv));
  free(compressed);
  free(zone);
  return ok;
}
