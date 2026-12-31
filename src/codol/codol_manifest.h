/* SPDX-License-Identifier: AGPL-3.0-or-later */
/* Runtime binary name, version, and SHA-256 manifest verification for r1xo_dedrun. */
#ifndef CODOL_MANIFEST_H
#define CODOL_MANIFEST_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef enum {
    CODOL_MANIFEST_OK = 0,
    CODOL_MANIFEST_ERR_RENAMED = 1,
    CODOL_MANIFEST_ERR_MISSING = 2,
    CODOL_MANIFEST_ERR_PARSE = 3,
    CODOL_MANIFEST_ERR_COMPONENT = 4,
    CODOL_MANIFEST_ERR_BINARY_NAME = 5,
    CODOL_MANIFEST_ERR_VERSION_MISMATCH = 6,
    CODOL_MANIFEST_ERR_VERSION_HASH = 7,
    CODOL_MANIFEST_ERR_HASH_MISMATCH = 8,
    CODOL_MANIFEST_ERR_IO = 9
} codol_manifest_status_t;

typedef struct {
    int verified;
    codol_manifest_status_t status;
    char version[64];
    char binary_name[64];
    char binary_sha256[65];
    char version_hash[65];
    char manifest_path[512];
    uint64_t binary_size;
} codol_manifest_info_t;

/* Canonical executable filename for the compiled profile and platform. */
const char *CODOL_ManifestCanonicalExeName(void);

/* Compute lowercase hex SHA-256 and byte length of a file on disk. */
int CODOL_ManifestSha256File(const char *path, char out_hex[65], uint64_t *out_size);

/* Compute version_hash = SHA256("<component>|<version>|<binary_name>|<binary_sha256>"). */
void CODOL_ManifestComputeVersionHash(const char *component,
                                      const char *version,
                                      const char *binary_name,
                                      const char *binary_sha256,
                                      char out_hex[65]);

/* Verify running executable path against manifest.json (auto-discovered if manifest_path is NULL). */
codol_manifest_status_t CODOL_ManifestVerify(const char *exe_path,
                                             const char *manifest_path,
                                             const char *expected_version,
                                             const char *expected_exe_name,
                                             codol_manifest_info_t *out_info,
                                             char *err_buf,
                                             size_t err_sz);

/* Record and retrieve the startup verification result for banners/diagnostics. */
void CODOL_ManifestSetRuntimeInfo(const codol_manifest_info_t *info);
const codol_manifest_info_t *CODOL_ManifestGetRuntimeInfo(void);

#ifdef __cplusplus
}
#endif

#endif /* CODOL_MANIFEST_H */
