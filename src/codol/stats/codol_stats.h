/* SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_STATS_H
#define CODOL_STATS_H
#include <stddef.h>
#include <stdint.h>
#define CODOL_STATS_SIZE 32768u
#define CODOL_STATS_CHUNK 1240u
#define CODOL_STATS_COUNT 27u
#define CODOL_STATS_MASK UINT32_C(0x07ffffff)
void CODOL_ResetClientStats(unsigned);
int CODOL_AcceptClientStats(unsigned client, unsigned chunk, const uint8_t *, size_t);
/* QA 3.3.3.3 sends its zlib profile upload in pieces of this many bytes. */
#define CODOL_QA_STATS_PIECE 1238u
/* QA 3.3.3.3 only (codol_dtlsQa): store piece `piece` of a `total`-byte zlib profile upload.
 * Returns the mask of pieces still missing, 0 once the upload is complete. */
uint32_t CODOL_ClientStatsAcceptQa(unsigned client, unsigned piece, unsigned total, const uint8_t *data,
                                   size_t n);
/* The QA upload exactly as received (zlib stream of the 32 KB playerdata), or NULL. */
const uint8_t *CODOL_ClientStatsQaRaw(unsigned client, size_t *size);
/* QA only: replace the (all-zero) public profile with a C1 stand-in, CODOL_STATS_SIZE bytes. */
void CODOL_ClientStatsSetQaStandIn(unsigned client, const uint8_t *profile);
uint32_t CODOL_ClientStatsMissing(unsigned);
/* The view every profile reader shares: the session copy a script edit made,
 * otherwise the uploaded bytes. NULL until this client's upload is complete. */
const uint8_t *CODOL_ClientStats(unsigned);
/* The uploaded bytes themselves, ignoring session edits. Upload accounting and
 * any authentication of the stored blob use this, never the shared view. */
const uint8_t *CODOL_ClientStatsUpload(unsigned);
/* Copy-on-write session view of the completed upload, owned here. It is never
 * uploaded, stored or re-authenticated, and it is dropped by
 * CODOL_ResetClientStats and by any further upload data for this client.
 * NULL without a complete upload, or when the copy cannot be made. */
uint8_t *CODOL_ClientStatsWritable(unsigned);
/* Patched 1.1.1.13 playerdata v220/e4fd5218: eight packed 92-byte classes
 * at 0x1511, perk item words 7..11. Slots are one-based (1..5).
 * Requires this client's complete upload and matching schema. Preserves out
 * on failure; signed item values (including -1/0 empty) are retained.
 * Does not validate the profile CRC or interpret marketplace item names. */
int CODOL_ClientClassPerkItem(unsigned client,unsigned class_index,unsigned slot,int *out);
size_t CODOL_WriteStatsResponse(uint8_t *, size_t, uint32_t missing);
#endif
