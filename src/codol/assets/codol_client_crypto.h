#ifndef CODOL_CLIENT_CRYPTO_H
#define CODOL_CLIENT_CRYPTO_H
#include <stdint.h>
#include <stddef.h>
/* Read the verified C1 RSA material and decrypt an OAEP-SHA256 blob.
 * Failure leaves output unchanged. No key material is embedded in this source. */
int CODOL_DecryptClientMaterial(const char *,const uint8_t [256],uint8_t *,size_t);
/* The same key with PKCS #1 v1.5 padding: QA 3.3.3.3 fastfiles (version 423). Its loader sub_4843F0 calls
 * rsa_decrypt_key_ex(..., sha256, padding 1); the RSA key at qa3333.exe 0xC59FA0 is byte-identical to C1's. */
int CODOL_DecryptClientMaterialPkcs1(const char *,const uint8_t [256],uint8_t *,size_t);
/* The two C1.exe regions the server needs, as file offsets into C1.exe. */
#define CODOL_C1_IWD_BLOB_OFFSET 0x838b20u
#define CODOL_C1_IWD_BLOB_SIZE   256u
#define CODOL_C1_RSA_DER_OFFSET  0x83c248u
#define CODOL_C1_RSA_DER_SIZE    1191u
/* c1_keys.bin (tools/codol_export_c1_keys.py) holds exactly those two regions,
 * IWD blob then RSA DER, so a server can run without shipping C1.exe. Reads one
 * region at its C1.exe offset from either file; the callers' SHA-256 checks are
 * what make a wrong or truncated file fail. */
int CODOL_ReadClientRegion(const char *path,unsigned long exe_offset,uint8_t *out,size_t size);
/* A key block by its SHA-256: at its C1 position (C1.exe or c1_keys.bin), else wherever the program holds it. CoD
 * Online 3.19.26.22 (codoMP_client_shipRetail.exe, and the unpacked image of it) carries both blocks unchanged at
 * other offsets. 1 only when the bytes returned have that digest; failure leaves out unchanged. */
int CODOL_ReadVerifiedClientRegion(const char *path,unsigned long c1_offset,const uint8_t digest[32],uint8_t *out,
                                   size_t size);
/* <basepath>/c1_keys.bin. The launcher passes the 3.19 client program through
 * codol_clientExe; there is no C1.exe fallback. */
int CODOL_DefaultClientKeyPath(const char *basepath,char *out,size_t size);
#endif
