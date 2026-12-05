#ifndef CODOL_IWD_CRYPTO_H
#define CODOL_IWD_CRYPTO_H
#include <stdint.h>
#include <stddef.h>
int CODOL_ReadIwdKey(const char *client_exe,uint8_t out[24]);
/* A path that yields the 24-byte archive key: `preferred` when it carries the
 * two key blocks (C1.exe, the packed or unpacked 3.19 program, c1_keys.bin),
 * otherwise <basepath>/C1.exe or <basepath>/c1_keys.bin. 1 on success; 0 when
 * neither works, out untouched. Lets a stale codol_clientExe fall back to the
 * key file instead of failing the startup mount. */
int CODOL_ResolveKeySource(const char *preferred,const char *basepath,
    char *out,size_t size);
/* Archive key is CRC32 of the archive basename, including .iwd. Filenames use
 * the central-directory ordinal. Data is processed in 0x4000-byte chunks using
 * each chunk's absolute file offset; never reseed at a caller's read boundary. */
int CODOL_IwdCryptFilename(const uint8_t key[24],uint32_t archive_key,uint32_t index,
    const uint8_t *,uint8_t *,size_t);
int CODOL_IwdCryptDataChunk(const uint8_t key[24],uint32_t archive_key,uint32_t offset,
    const uint8_t *,uint8_t *,size_t);
#endif
