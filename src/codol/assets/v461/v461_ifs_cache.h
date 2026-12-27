/*
 * On-demand 3.19.26.22 IIPS (.ifs) fastfile cache loader.
 *
 * Fresh retail CoD Online 3.19.26.22 installations keep all .ff zones inside
 * <game>\IIPS\IIPSDownload\ff_*.ifs and have no loose
 * client_shipRetail\chinese\ directory on disk. When a 3.19 zone is not found
 * loose on disk, this module extracts it once via the installation's own 32-bit
 * IIPS\IFS2.dll into codol_319CachePath and returns the cached .ff path to the
 * existing loaders.
 */
#ifndef V461_IFS_CACHE_H
#define V461_IFS_CACHE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Register codol_319IipsPath, codol_319CachePath, and codol_319ModelCachePath
 * startup cvars. */
void V461_IfsRegisterCvars(void);

/* Returns 1 when codol_319IipsPath is non-empty. The memory APIs need nothing
 * else; codol_319CachePath is optional and only enables the path wrappers. */
int V461_IfsIsConfigured(void);

/* Deterministic 64-bit fingerprint of all ff_*.ifs archives under
 * codol_319IipsPath\IIPS\IIPSDownload (0 when IIPS is not configured). */
uint64_t V461_IfsArchiveFingerprint(void);

/* Ensure <zone_name>.ff exists in codol_319CachePath (extracting from
 * codol_319IipsPath\IIPS\IIPSDownload\ff_*.ifs on first miss).
 * Returns 1 and writes the cached .ff path to out_path on success, 0 otherwise.
 */
int V461_IfsEnsureZone(const char *zone_name, char *out_path, size_t out_sz);

/* Read the stored .ff bytes of a 3.19 zone straight from the ff_*.ifs archives,
 * with no cache file: the bytes still hold the IWff0100 container, so the
 * caller runs CODOL_OpenFastFileImage on them. Only codol_319IipsPath is
 * required; codol_319CachePath, when set, is used for the persistent index
 * cache. Returns 1 and a malloc'd buffer the caller frees, 0 otherwise. */
int V461_IfsReadZoneImage(const char *zone_name, uint8_t **out,
                          size_t *out_len);

/* Resolve <zone_name> to its archive and member path without reading it
 * (provenance/logging). Strings are copied when the buffers are big enough;
 * a truncation returns 0. */
int V461_IfsResolveZone(const char *zone_name, char *ifs_name, size_t ifs_sz,
                        char *inner_path, size_t inner_sz);

/* Ensure decoded streamed model <model_name> exists in codol_319ModelCachePath
 * (extracting and decoding main\models\<model_name> from lf_*.ifs on first
 * miss). Returns 1 and writes the cached model path to out_path on success, 0
 * otherwise. */
int V461_IfsEnsureModel(const char *model_name, char *out_path, size_t out_sz);

/* Decode streamed model <model_name> from lf_*.ifs in memory, with no cache
 * file. Needs codol_319IipsPath and the client key (codol_clientExe, the game
 * exe, or c1_keys.bin). Returns 1 and a malloc'd buffer the caller frees. */
int V461_IfsReadModelImage(const char *model_name, uint8_t **out,
                           size_t *out_len);

/* 3.19 IIPS loose-file name CRC-32 (sub_62EE80): seeded with
 * ~strlen(base_name), final ~. */
uint32_t V461_IfsNameCrc32(const char *base_name);

/* Decode a raw 3.19 IIPS loose file (AES-192-CTR per 0x8000 chunk + LE trailer,
 * then zlib inflate). Caller frees *out with free(). Returns 1 on success, 0 on
 * failure. */
int V461_IfsDecodeLooseFile(const uint8_t key[24], const char *base_name,
                            const uint8_t *in, size_t in_len, uint8_t **out,
                            size_t *out_len);

#ifdef __cplusplus
}
#endif

#endif /* V461_IFS_CACHE_H */
