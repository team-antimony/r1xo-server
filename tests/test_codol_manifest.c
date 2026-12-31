/* SPDX-License-Identifier: AGPL-3.0-or-later */
/* Standalone 32-bit unit tests for r1xo_dedrun manifest, rename, version, and SHA-256 verification. */

#include "codol_manifest.h"

#include <assert.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#ifdef _WIN32
#include <direct.h>
#define MKDIR(p) _mkdir(p)
#define PATH_SEP "\\"
#else
#include <sys/stat.h>
#define MKDIR(p) mkdir((p), 0755)
#define PATH_SEP "/"
#endif

static void write_file(const char *path, const void *data, size_t len) {
    FILE *f = fopen(path, "wb");
    assert(f != NULL);
    assert(fwrite(data, 1, len, f) == len);
    fclose(f);
}

static void write_manifest(const char *path,
                           const char *component,
                           const char *version,
                           const char *bin_name,
                           size_t bin_size,
                           const char *bin_sha,
                           const char *ver_hash) {
    char buf[2048];
    int n = snprintf(buf, sizeof(buf),
                     "{\n"
                     "  \"schema\": 1,\n"
                     "  \"component\": \"%s\",\n"
                     "  \"version\": \"%s\",\n"
                     "  \"compat\": 1,\n"
                     "  \"binary\": {\n"
                     "    \"name\": \"%s\",\n"
                     "    \"path\": \"bin/%s\",\n"
                     "    \"profile\": \"dedicated\",\n"
                     "    \"size\": %u,\n"
                     "    \"sha256\": \"%s\"\n"
                     "  },\n"
                     "  \"version_hash\": \"%s\"\n"
                     "}\n",
                     component, version, bin_name, bin_name,
                     (unsigned)bin_size, bin_sha, ver_hash);
    assert(n > 0 && (size_t)n < sizeof(buf));
    write_file(path, buf, (size_t)n);
}

int main(void) {
    const char *base = "obj" PATH_SEP "_manifest_test_tmp";
    const char *bin_dir = "obj" PATH_SEP "_manifest_test_tmp" PATH_SEP "bin";
    const char *exe_ok = "obj" PATH_SEP "_manifest_test_tmp" PATH_SEP "bin" PATH_SEP "r1xo_dedrun.exe";
    const char *exe_renamed = "obj" PATH_SEP "_manifest_test_tmp" PATH_SEP "bin" PATH_SEP "codoMP_319.exe";
    const char *manifest = "obj" PATH_SEP "_manifest_test_tmp" PATH_SEP "manifest.json";
    const char payload[] = "MZ-r1xo-dedrun-test-payload-0.9.1";
    const char tampered[] = "MZ-r1xo-dedrun-MODIFIED-0.9.1!!!!";
    char sha[65], vh[65], err[512];
    uint64_t sz = 0;
    codol_manifest_info_t info;
    codol_manifest_status_t st;

    MKDIR("obj");
    MKDIR(base);
    MKDIR(bin_dir);

    /* 1) Known SHA-256 vector ("abc") via version_hash / file hash. */
    write_file(exe_ok, "abc", 3);
    assert(CODOL_ManifestSha256File(exe_ok, sha, &sz) == 1);
    assert(sz == 3);
    assert(strcmp(sha, "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad") == 0);

    /* 2) Valid manifest + canonical r1xo_dedrun.exe passes (auto-discovered ../manifest.json). */
    write_file(exe_ok, payload, sizeof(payload) - 1);
    assert(CODOL_ManifestSha256File(exe_ok, sha, &sz) == 1);
    assert(sz == sizeof(payload) - 1);
    CODOL_ManifestComputeVersionHash("r1xo-server", "0.9.1", "r1xo_dedrun.exe", sha, vh);
    write_manifest(manifest, "r1xo-server", "0.9.1", "r1xo_dedrun.exe", (size_t)sz, sha, vh);

    st = CODOL_ManifestVerify(exe_ok, NULL, "0.9.1", "r1xo_dedrun.exe", &info, err, sizeof(err));
    assert(st == CODOL_MANIFEST_OK);
    assert(info.verified == 1);
    assert(strcmp(info.version, "0.9.1") == 0);
    assert(strcmp(info.binary_sha256, sha) == 0);
    assert(strcmp(info.version_hash, vh) == 0);

    /* 3) Renamed binary (codoMP_319.exe) is rejected before reading manifest. */
    write_file(exe_renamed, payload, sizeof(payload) - 1);
    st = CODOL_ManifestVerify(exe_renamed, manifest, "0.9.1", "r1xo_dedrun.exe", &info, err, sizeof(err));
    assert(st == CODOL_MANIFEST_ERR_RENAMED);
    assert(info.verified == 0);
    assert(strstr(err, "renamed") != NULL);

    /* 4) Mismatched version (binary 0.9.2 vs manifest 0.9.1) is rejected. */
    st = CODOL_ManifestVerify(exe_ok, manifest, "0.9.2", "r1xo_dedrun.exe", &info, err, sizeof(err));
    assert(st == CODOL_MANIFEST_ERR_VERSION_MISMATCH);
    assert(info.verified == 0);

    /* 5) Tampered version_hash in manifest is rejected. */
    write_manifest(manifest, "r1xo-server", "0.9.1", "r1xo_dedrun.exe", (size_t)sz, sha,
                   "0000000000000000000000000000000000000000000000000000000000000000");
    st = CODOL_ManifestVerify(exe_ok, manifest, "0.9.1", "r1xo_dedrun.exe", &info, err, sizeof(err));
    assert(st == CODOL_MANIFEST_ERR_VERSION_HASH);

    /* 6) Modified/replaced binary on disk fails SHA-256 verification. */
    write_manifest(manifest, "r1xo-server", "0.9.1", "r1xo_dedrun.exe", (size_t)sz, sha, vh);
    write_file(exe_ok, tampered, sizeof(tampered) - 1);
    st = CODOL_ManifestVerify(exe_ok, manifest, "0.9.1", "r1xo_dedrun.exe", &info, err, sizeof(err));
    assert(st == CODOL_MANIFEST_ERR_HASH_MISMATCH);

    /* 7) Missing manifest is rejected. */
    remove(manifest);
    write_file(exe_ok, payload, sizeof(payload) - 1);
    st = CODOL_ManifestVerify(exe_ok, NULL, "0.9.1", "r1xo_dedrun.exe", &info, err, sizeof(err));
    assert(st == CODOL_MANIFEST_ERR_MISSING);

    remove(exe_ok);
    remove(exe_renamed);
    printf("test_codol_manifest: ALL PASS\n");
    return 0;
}
