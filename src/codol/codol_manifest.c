/* SPDX-License-Identifier: AGPL-3.0-or-later */
/* Runtime binary name, version, and SHA-256 manifest verification for r1xo_dedrun.
 * Prevents filetype/filename renaming and mismatched binary/manifest runs before
 * users can report bugs against incorrect or tampered versions. */

#include "codol_manifest.h"

#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static codol_manifest_info_t g_runtime_manifest;

/* ---- Minimal standalone FIPS 180-4 SHA-256 ---- */

typedef struct {
    uint32_t state[8];
    uint64_t count;
    uint8_t buf[64];
} r1_sha256_ctx_t;

static const uint32_t k_sha256[64] = {
    0x428a2f98u, 0x71374491u, 0xb5c0fbcfu, 0xe9b5dba5u,
    0x3956c25bu, 0x59f111f1u, 0x923f82a4u, 0xab1c5ed5u,
    0xd807aa98u, 0x12835b01u, 0x243185beu, 0x550c7dc3u,
    0x72be5d74u, 0x80deb1feu, 0x9bdc06a7u, 0xc19bf174u,
    0xe49b69c1u, 0xefbe4786u, 0x0fc19dc6u, 0x240ca1ccu,
    0x2de92c6fu, 0x4a7484aau, 0x5cb0a9dcu, 0x76f988dau,
    0x983e5152u, 0xa831c66du, 0xb00327c8u, 0xbf597fc7u,
    0xc6e00bf3u, 0xd5a79147u, 0x06ca6351u, 0x14292967u,
    0x27b70a85u, 0x2e1b2138u, 0x4d2c6dfcu, 0x53380d13u,
    0x650a7354u, 0x766a0abbu, 0x81c2c92eu, 0x92722c85u,
    0xa2bfe8a1u, 0xa81a664bu, 0xc24b8b70u, 0xc76c51a3u,
    0xd192e819u, 0xd6990624u, 0xf40e3585u, 0x106aa070u,
    0x19a4c116u, 0x1e376c08u, 0x2748774cu, 0x34b0bcb5u,
    0x391c0cb3u, 0x4ed8aa4au, 0x5b9cca4fu, 0x682e6ff3u,
    0x748f82eeu, 0x78a5636fu, 0x84c87814u, 0x8cc70208u,
    0x90befffau, 0xa4506cebu, 0xbef9a3f7u, 0xc67178f2u
};

static inline uint32_t sha_rotr(uint32_t x, unsigned n) {
    return (x >> n) | (x << (32u - n));
}

static void sha256_transform(r1_sha256_ctx_t *ctx, const uint8_t block[64]) {
    uint32_t w[64];
    uint32_t a, b, c, d, e, f, g, h;
    unsigned i;

    for (i = 0; i < 16; ++i) {
        w[i] = ((uint32_t)block[i * 4] << 24) |
               ((uint32_t)block[i * 4 + 1] << 16) |
               ((uint32_t)block[i * 4 + 2] << 8) |
               ((uint32_t)block[i * 4 + 3]);
    }
    for (i = 16; i < 64; ++i) {
        uint32_t s0 = sha_rotr(w[i - 15], 7) ^ sha_rotr(w[i - 15], 18) ^ (w[i - 15] >> 3);
        uint32_t s1 = sha_rotr(w[i - 2], 17) ^ sha_rotr(w[i - 2], 19) ^ (w[i - 2] >> 10);
        w[i] = w[i - 16] + s0 + w[i - 7] + s1;
    }

    a = ctx->state[0]; b = ctx->state[1]; c = ctx->state[2]; d = ctx->state[3];
    e = ctx->state[4]; f = ctx->state[5]; g = ctx->state[6]; h = ctx->state[7];

    for (i = 0; i < 64; ++i) {
        uint32_t S1 = sha_rotr(e, 6) ^ sha_rotr(e, 11) ^ sha_rotr(e, 25);
        uint32_t ch = (e & f) ^ ((~e) & g);
        uint32_t temp1 = h + S1 + ch + k_sha256[i] + w[i];
        uint32_t S0 = sha_rotr(a, 2) ^ sha_rotr(a, 13) ^ sha_rotr(a, 22);
        uint32_t maj = (a & b) ^ (a & c) ^ (b & c);
        uint32_t temp2 = S0 + maj;

        h = g; g = f; f = e; e = d + temp1;
        d = c; c = b; b = a; a = temp1 + temp2;
    }

    ctx->state[0] += a; ctx->state[1] += b; ctx->state[2] += c; ctx->state[3] += d;
    ctx->state[4] += e; ctx->state[5] += f; ctx->state[6] += g; ctx->state[7] += h;
}

static void sha256_init(r1_sha256_ctx_t *ctx) {
    ctx->state[0] = 0x6a09e667u; ctx->state[1] = 0xbb67ae85u;
    ctx->state[2] = 0x3c6ef372u; ctx->state[3] = 0xa54ff53au;
    ctx->state[4] = 0x510e527fu; ctx->state[5] = 0x9b05688cu;
    ctx->state[6] = 0x1f83d9abu; ctx->state[7] = 0x5be0cd19u;
    ctx->count = 0;
}

static void sha256_update(r1_sha256_ctx_t *ctx, const uint8_t *data, size_t len) {
    size_t idx = (size_t)(ctx->count & 63u);
    ctx->count += (uint64_t)len;

    if (idx > 0 && idx + len >= 64) {
        size_t take = 64 - idx;
        memcpy(ctx->buf + idx, data, take);
        sha256_transform(ctx, ctx->buf);
        data += take;
        len -= take;
        idx = 0;
    }
    while (len >= 64) {
        sha256_transform(ctx, data);
        data += 64;
        len -= 64;
    }
    if (len > 0) {
        memcpy(ctx->buf + idx, data, len);
    }
}

static void sha256_final_hex(r1_sha256_ctx_t *ctx, char out_hex[65]) {
    static const char hex[] = "0123456789abcdef";
    uint64_t bits = ctx->count * 8u;
    size_t idx = (size_t)(ctx->count & 63u);
    unsigned i;

    ctx->buf[idx++] = 0x80u;
    if (idx > 56) {
        memset(ctx->buf + idx, 0, 64 - idx);
        sha256_transform(ctx, ctx->buf);
        idx = 0;
    }
    memset(ctx->buf + idx, 0, 56 - idx);
    for (i = 0; i < 8; ++i) {
        ctx->buf[56 + i] = (uint8_t)(bits >> (56u - i * 8u));
    }
    sha256_transform(ctx, ctx->buf);

    for (i = 0; i < 8; ++i) {
        uint32_t v = ctx->state[i];
        out_hex[i * 8 + 0] = hex[(v >> 28) & 0xfu];
        out_hex[i * 8 + 1] = hex[(v >> 24) & 0xfu];
        out_hex[i * 8 + 2] = hex[(v >> 20) & 0xfu];
        out_hex[i * 8 + 3] = hex[(v >> 16) & 0xfu];
        out_hex[i * 8 + 4] = hex[(v >> 12) & 0xfu];
        out_hex[i * 8 + 5] = hex[(v >> 8) & 0xfu];
        out_hex[i * 8 + 6] = hex[(v >> 4) & 0xfu];
        out_hex[i * 8 + 7] = hex[v & 0xfu];
    }
    out_hex[64] = '\0';
}

/* ---- Helpers ---- */

const char *CODOL_ManifestCanonicalExeName(void) {
#if defined(_WIN32)
#if defined(R1XO_PROFILE_WORKER)
    return "r1xo_dedrun_worker.exe";
#elif defined(CODOL_DEBUG_BUILD)
    return "r1xo_dedrun_debug.exe";
#else
    return "r1xo_dedrun.exe";
#endif
#else
#if defined(R1XO_PROFILE_WORKER)
    return "r1xo_dedrun_worker";
#elif defined(CODOL_DEBUG_BUILD)
    return "r1xo_dedrun_debug";
#else
    return "r1xo_dedrun";
#endif
#endif
}

static int name_eq(const char *a, const char *b) {
    if (!a || !b) {
        return 0;
    }
#ifdef _WIN32
    while (*a && *b) {
        if (tolower((unsigned char)*a) != tolower((unsigned char)*b)) {
            return 0;
        }
        ++a;
        ++b;
    }
    return *a == '\0' && *b == '\0';
#else
    return strcmp(a, b) == 0;
#endif
}

static int hex_eq(const char *a, const char *b) {
    size_t i;
    if (!a || !b) {
        return 0;
    }
    if (strlen(a) != 64 || strlen(b) != 64) {
        return 0;
    }
    for (i = 0; i < 64; ++i) {
        if (tolower((unsigned char)a[i]) != tolower((unsigned char)b[i])) {
            return 0;
        }
    }
    return 1;
}

static const char *path_basename(const char *path) {
    const char *p;
    const char *last = path;
    if (!path) {
        return "";
    }
    for (p = path; *p; ++p) {
        if (*p == '\\' || *p == '/') {
            last = p + 1;
        }
    }
    return last;
}

static int copy_dir(const char *path, char *out, size_t out_sz) {
    const char *last = NULL;
    const char *p;
    size_t len;
    if (!path || !out || out_sz == 0) {
        return 0;
    }
    for (p = path; *p; ++p) {
        if (*p == '\\' || *p == '/') {
            last = p;
        }
    }
    if (!last) {
        out[0] = '\0';
        return 0;
    }
    len = (size_t)(last - path);
    if (len >= out_sz) {
        len = out_sz - 1;
    }
    memcpy(out, path, len);
    out[len] = '\0';
    return 1;
}

static int file_readable(const char *path) {
    FILE *f;
    if (!path || !path[0]) {
        return 0;
    }
    f = fopen(path, "rb");
    if (!f) {
        return 0;
    }
    fclose(f);
    return 1;
}

static int find_manifest_path(const char *exe_path, char *out, size_t out_sz) {
    char exe_dir[480];
    char parent_dir[480];
    char cand[512];
    const char *sep =
#ifdef _WIN32
        "\\";
#else
        "/";
#endif

    if (!copy_dir(exe_path, exe_dir, sizeof(exe_dir))) {
        return 0;
    }

    /* 1) Standard staged layout: <server>/bin/r1xo_dedrun.exe -> <server>/manifest.json */
    if (copy_dir(exe_dir, parent_dir, sizeof(parent_dir)) && parent_dir[0]) {
        snprintf(cand, sizeof(cand), "%s%smanifest.json", parent_dir, sep);
        if (file_readable(cand)) {
            snprintf(out, out_sz, "%s", cand);
            return 1;
        }
    }

    /* 2) Flat layout: <dir>/r1xo_dedrun.exe -> <dir>/manifest.json */
    snprintf(cand, sizeof(cand), "%s%smanifest.json", exe_dir, sep);
    if (file_readable(cand)) {
        snprintf(out, out_sz, "%s", cand);
        return 1;
    }

    return 0;
}

/* Minimal JSON extractors scoped to flat or single-object ("binary": { ... }) fields. */
static const char *find_json_key_in_range(const char *start, const char *end, const char *key) {
    char pat[80];
    size_t pat_len;
    const char *p = start;
    int depth = 0;
    int in_str = 0;

    snprintf(pat, sizeof(pat), "\"%s\"", key);
    pat_len = strlen(pat);

    while (p < end) {
        if (*p == '"' && (p == start || p[-1] != '\\')) {
            if (!in_str && depth == 0 && (size_t)(end - p) >= pat_len &&
                memcmp(p, pat, pat_len) == 0) {
                const char *q = p + pat_len;
                while (q < end && (*q == ' ' || *q == '\t' || *q == '\r' || *q == '\n')) {
                    ++q;
                }
                if (q < end && *q == ':') {
                    ++q;
                    while (q < end && (*q == ' ' || *q == '\t' || *q == '\r' || *q == '\n')) {
                        ++q;
                    }
                    return q;
                }
            }
            in_str = !in_str;
        } else if (!in_str) {
            if (*p == '{' || *p == '[') {
                ++depth;
            } else if (*p == '}' || *p == ']') {
                if (depth > 0) {
                    --depth;
                }
            }
        }
        ++p;
    }
    return NULL;
}

static int json_extract_string(const char *start, const char *end, const char *key,
                               char *out, size_t out_sz) {
    const char *v = find_json_key_in_range(start, end, key);
    size_t o = 0;
    if (!v || v >= end || *v != '"') {
        return 0;
    }
    ++v;
    while (v < end && *v != '"' && o + 1 < out_sz) {
        if (*v == '\\' && v + 1 < end) {
            ++v;
        }
        out[o++] = *v++;
    }
    if (v >= end || *v != '"') {
        return 0;
    }
    out[o] = '\0';
    return 1;
}

static int json_extract_u64(const char *start, const char *end, const char *key, uint64_t *out) {
    const char *v = find_json_key_in_range(start, end, key);
    uint64_t val = 0;
    int digits = 0;
    if (!v || v >= end) {
        return 0;
    }
    while (v < end && isdigit((unsigned char)*v)) {
        val = val * 10u + (uint64_t)(*v - '0');
        ++digits;
        ++v;
    }
    if (!digits) {
        return 0;
    }
    *out = val;
    return 1;
}

static int json_find_object(const char *start, const char *end, const char *key,
                            const char **obj_start, const char **obj_end) {
    const char *v = find_json_key_in_range(start, end, key);
    const char *p;
    int depth = 0;
    int in_str = 0;
    if (!v || v >= end || *v != '{') {
        return 0;
    }
    for (p = v; p < end; ++p) {
        if (*p == '"' && (p == v || p[-1] != '\\')) {
            in_str = !in_str;
        } else if (!in_str) {
            if (*p == '{') {
                ++depth;
            } else if (*p == '}') {
                --depth;
                if (depth == 0) {
                    *obj_start = v + 1;
                    *obj_end = p;
                    return 1;
                }
            }
        }
    }
    return 0;
}

int CODOL_ManifestSha256File(const char *path, char out_hex[65], uint64_t *out_size) {
    FILE *f;
    r1_sha256_ctx_t ctx;
    uint8_t buf[16384];
    size_t n;
    uint64_t total = 0;

    if (!path || !out_hex) {
        return 0;
    }
    f = fopen(path, "rb");
    if (!f) {
        return 0;
    }
    sha256_init(&ctx);
    while ((n = fread(buf, 1, sizeof(buf), f)) > 0) {
        sha256_update(&ctx, buf, n);
        total += (uint64_t)n;
    }
    if (ferror(f)) {
        fclose(f);
        return 0;
    }
    fclose(f);
    sha256_final_hex(&ctx, out_hex);
    if (out_size) {
        *out_size = total;
    }
    return 1;
}

void CODOL_ManifestComputeVersionHash(const char *component,
                                      const char *version,
                                      const char *binary_name,
                                      const char *binary_sha256,
                                      char out_hex[65]) {
    char payload[512];
    char lower_sha[65];
    size_t i;
    int len;
    r1_sha256_ctx_t ctx;

    for (i = 0; i < 64 && binary_sha256 && binary_sha256[i]; ++i) {
        lower_sha[i] = (char)tolower((unsigned char)binary_sha256[i]);
    }
    lower_sha[i] = '\0';

    len = snprintf(payload, sizeof(payload), "%s|%s|%s|%s",
                   component ? component : "",
                   version ? version : "",
                   binary_name ? binary_name : "",
                   lower_sha);
    if (len < 0) {
        len = 0;
    }
    if ((size_t)len >= sizeof(payload)) {
        len = (int)(sizeof(payload) - 1);
    }
    sha256_init(&ctx);
    sha256_update(&ctx, (const uint8_t *)payload, (size_t)len);
    sha256_final_hex(&ctx, out_hex);
}

static void set_err(char *err_buf, size_t err_sz, const char *msg) {
    if (err_buf && err_sz > 0) {
        snprintf(err_buf, err_sz, "%s", msg ? msg : "");
    }
}

codol_manifest_status_t CODOL_ManifestVerify(const char *exe_path,
                                             const char *manifest_path,
                                             const char *expected_version,
                                             const char *expected_exe_name,
                                             codol_manifest_info_t *out_info,
                                             char *err_buf,
                                             size_t err_sz) {
    codol_manifest_info_t info;
    const char *actual_name;
    char resolved_manifest[512];
    FILE *f;
    char json[16384];
    size_t json_len;
    const char *root_start;
    const char *root_end;
    const char *bin_start;
    const char *bin_end;
    uint64_t schema = 0;
    uint64_t manifest_size = 0;
    int has_size = 0;
    char component[64];
    char manifest_ver[64];
    char manifest_bin_name[64];
    char manifest_sha[65];
    char manifest_ver_hash[65];
    char computed_ver_hash[65];
    char actual_sha[65];
    uint64_t actual_size = 0;
    char msg[640];

    memset(&info, 0, sizeof(info));
    if (err_buf && err_sz > 0) {
        err_buf[0] = '\0';
    }

    if (!expected_exe_name || !expected_exe_name[0]) {
        expected_exe_name = CODOL_ManifestCanonicalExeName();
    }
    actual_name = path_basename(exe_path);

    /* 1) Reject renamed binaries immediately (prevents filetype/filename spoofing). */
    if (!name_eq(actual_name, expected_exe_name)) {
        info.status = CODOL_MANIFEST_ERR_RENAMED;
        snprintf(msg, sizeof(msg),
                 "Server executable was renamed: running '%s', expected '%s'. "
                 "Do not rename r1xo dedicated server binaries; re-download the official r1xo-server release.",
                 actual_name, expected_exe_name);
        set_err(err_buf, err_sz, msg);
        if (out_info) *out_info = info;
        return info.status;
    }

    /* 2) Locate manifest.json. */
    if (manifest_path && manifest_path[0]) {
        snprintf(resolved_manifest, sizeof(resolved_manifest), "%s", manifest_path);
    } else if (!find_manifest_path(exe_path, resolved_manifest, sizeof(resolved_manifest))) {
        info.status = CODOL_MANIFEST_ERR_MISSING;
        snprintf(msg, sizeof(msg),
                 "Missing r1xo-server manifest.json next to '%s'. "
                 "Refusing to run an unverified binary; re-extract the complete r1xo-server release.",
                 exe_path ? exe_path : expected_exe_name);
        set_err(err_buf, err_sz, msg);
        if (out_info) *out_info = info;
        return info.status;
    }
    snprintf(info.manifest_path, sizeof(info.manifest_path), "%s", resolved_manifest);

    f = fopen(resolved_manifest, "rb");
    if (!f) {
        info.status = CODOL_MANIFEST_ERR_MISSING;
        snprintf(msg, sizeof(msg),
                 "Cannot open r1xo-server manifest '%s'. Re-extract the complete r1xo-server release.",
                 resolved_manifest);
        set_err(err_buf, err_sz, msg);
        if (out_info) *out_info = info;
        return info.status;
    }
    json_len = fread(json, 1, sizeof(json) - 1, f);
    fclose(f);
    json[json_len] = '\0';

    /* Locate outermost object boundaries. */
    root_start = strchr(json, '{');
    root_end = strrchr(json, '}');
    if (!root_start || !root_end || root_end <= root_start) {
        info.status = CODOL_MANIFEST_ERR_PARSE;
        set_err(err_buf, err_sz, "Malformed r1xo-server manifest.json (invalid JSON object).");
        if (out_info) *out_info = info;
        return info.status;
    }
    ++root_start;

    if (!json_extract_u64(root_start, root_end, "schema", &schema) || schema != 1 ||
        !json_extract_string(root_start, root_end, "component", component, sizeof(component)) ||
        !json_extract_string(root_start, root_end, "version", manifest_ver, sizeof(manifest_ver)) ||
        !json_extract_string(root_start, root_end, "version_hash", manifest_ver_hash, sizeof(manifest_ver_hash)) ||
        !json_find_object(root_start, root_end, "binary", &bin_start, &bin_end) ||
        !json_extract_string(bin_start, bin_end, "name", manifest_bin_name, sizeof(manifest_bin_name)) ||
        !json_extract_string(bin_start, bin_end, "sha256", manifest_sha, sizeof(manifest_sha))) {
        info.status = CODOL_MANIFEST_ERR_PARSE;
        set_err(err_buf, err_sz,
                "Malformed r1xo-server manifest.json (missing required schema/component/version/binary/version_hash fields).");
        if (out_info) *out_info = info;
        return info.status;
    }
    has_size = json_extract_u64(bin_start, bin_end, "size", &manifest_size);

    /* 3) Verify component identity. */
    if (strcmp(component, "r1xo-server") != 0) {
        info.status = CODOL_MANIFEST_ERR_COMPONENT;
        snprintf(msg, sizeof(msg),
                 "Manifest component mismatch: expected 'r1xo-server', found '%s'.",
                 component);
        set_err(err_buf, err_sz, msg);
        if (out_info) *out_info = info;
        return info.status;
    }

    /* 4) Verify manifest binary name matches canonical binary name. */
    if (!name_eq(manifest_bin_name, expected_exe_name)) {
        info.status = CODOL_MANIFEST_ERR_BINARY_NAME;
        snprintf(msg, sizeof(msg),
                 "Manifest binary name mismatch: manifest specifies '%s', expected '%s'.",
                 manifest_bin_name, expected_exe_name);
        set_err(err_buf, err_sz, msg);
        if (out_info) *out_info = info;
        return info.status;
    }

    /* 5) Verify version matches compiled-in R1XO_SERVER_VERSION. */
    if (expected_version && expected_version[0] && strcmp(manifest_ver, expected_version) != 0) {
        info.status = CODOL_MANIFEST_ERR_VERSION_MISMATCH;
        snprintf(msg, sizeof(msg),
                 "Server version mismatch: running %s v%s, but manifest.json is for v%s. "
                 "Install a matching r1xo-server release before running or reporting bugs.",
                 expected_exe_name, expected_version, manifest_ver);
        set_err(err_buf, err_sz, msg);
        if (out_info) *out_info = info;
        return info.status;
    }

    /* 6) Verify version_hash binds component + version + binary.name + binary.sha256. */
    CODOL_ManifestComputeVersionHash(component, manifest_ver, manifest_bin_name, manifest_sha, computed_ver_hash);
    if (!hex_eq(manifest_ver_hash, computed_ver_hash)) {
        info.status = CODOL_MANIFEST_ERR_VERSION_HASH;
        snprintf(msg, sizeof(msg),
                 "Manifest version_hash verification failed for %s v%s (manifest may be edited or corrupted).",
                 expected_exe_name, manifest_ver);
        set_err(err_buf, err_sz, msg);
        if (out_info) *out_info = info;
        return info.status;
    }

    /* 7) Hash running executable on disk and verify size + SHA-256. */
    if (!CODOL_ManifestSha256File(exe_path, actual_sha, &actual_size)) {
        info.status = CODOL_MANIFEST_ERR_IO;
        snprintf(msg, sizeof(msg), "Failed to read executable '%s' for SHA-256 verification.", exe_path);
        set_err(err_buf, err_sz, msg);
        if (out_info) *out_info = info;
        return info.status;
    }

    if ((has_size && manifest_size != actual_size) || !hex_eq(actual_sha, manifest_sha)) {
        info.status = CODOL_MANIFEST_ERR_HASH_MISMATCH;
        snprintf(msg, sizeof(msg),
                 "Binary SHA-256 mismatch for %s v%s: expected %.16s..., got %.16s.... "
                 "Binary does not match manifest.json (mismatched version, renamed file, or corrupted install).",
                 expected_exe_name, manifest_ver, manifest_sha, actual_sha);
        set_err(err_buf, err_sz, msg);
        if (out_info) *out_info = info;
        return info.status;
    }

    info.verified = 1;
    info.status = CODOL_MANIFEST_OK;
    snprintf(info.version, sizeof(info.version), "%s", manifest_ver);
    snprintf(info.binary_name, sizeof(info.binary_name), "%s", manifest_bin_name);
    snprintf(info.binary_sha256, sizeof(info.binary_sha256), "%s", actual_sha);
    snprintf(info.version_hash, sizeof(info.version_hash), "%s", computed_ver_hash);
    info.binary_size = actual_size;
    if (out_info) {
        *out_info = info;
    }
    return CODOL_MANIFEST_OK;
}

void CODOL_ManifestSetRuntimeInfo(const codol_manifest_info_t *info) {
    if (info) {
        g_runtime_manifest = *info;
    } else {
        memset(&g_runtime_manifest, 0, sizeof(g_runtime_manifest));
    }
}

const codol_manifest_info_t *CODOL_ManifestGetRuntimeInfo(void) {
    return &g_runtime_manifest;
}
