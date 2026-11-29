/* The archive keys come out the same from every file that carries the two blocks, and from nothing else.
 *
 *   test_codol_client_keys <reference> <other>...      each file must yield the reference's key
 *
 * <reference> is any file known to work (c1_keys.bin, C1.exe or a 3.19 client program); the others are checked
 * against it. Damaged copies of <reference> and a missing file must fail. No key byte is printed. The files are the
 * user's own and are not in the repository.
 *
 * Build (from the tree's root, after a server build has made lib/):
 *   gcc -m32 -O1 -Isrc -Isrc/codol/assets tests/test_codol_client_keys.c src/codol/assets/codol_client_crypto.c
 *       src/codol/assets/codol_iwd_crypto.c -Llib -lmbedtls -lmbedcrypto -lbcrypt -ladvapi32 -o obj/test_client_keys.exe
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_client_crypto.h"
#include "codol_iwd_crypto.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int failures;
static void check(int ok, const char *what, const char *file)
{
    printf("%s  %s  %s\n", ok ? "ok  " : "FAIL", what, file);
    failures += !ok;
}

/* a copy of src with every byte inverted: no block can be found in it */
static int damaged_copy(const char *src, const char *dst)
{
    FILE *in = fopen(src, "rb"), *out = in ? fopen(dst, "wb") : NULL;
    int c;
    if (!out) { if (in) fclose(in); return 0; }
    while ((c = fgetc(in)) != EOF) fputc(c ^ 0xFF, out);
    fclose(in);
    return !fclose(out);
}

int main(int argc, char **argv)
{
    uint8_t reference[24], key[24];
    const char *bad = "obj/test_client_keys.damaged";
    int i;
    if (argc < 2) { puts("usage: test_codol_client_keys <reference> <other>..."); return 2; }
    check(CODOL_ReadIwdKey(argv[1], reference), "key read", argv[1]);
    if (failures) return 1;
    for (i = 2; i < argc; ++i) {
        memset(key, 0, sizeof(key));
        check(CODOL_ReadIwdKey(argv[i], key), "key read", argv[i]);
        check(!memcmp(key, reference, sizeof(key)), "same key as the reference", argv[i]);
        check(CODOL_ReadIwdKey(argv[i], key) && !memcmp(key, reference, sizeof(key)), "same key on a second read", argv[i]);
    }
    check(damaged_copy(argv[1], bad), "damaged copy written", bad);
    memset(key, 0x5A, sizeof(key));
    check(!CODOL_ReadIwdKey(bad, key), "damaged file is refused", bad);
    for (i = 0; i < 24 && key[i] == 0x5A; ++i) {}
    check(i == 24, "output untouched on failure", bad);
    check(!CODOL_ReadIwdKey("obj/test_client_keys.missing", key), "missing file is refused", "obj/test_client_keys.missing");
    remove(bad);
    memset(reference, 0, sizeof(reference));
    memset(key, 0, sizeof(key));
    printf("%d failure(s)\n", failures);
    return failures != 0;
}
