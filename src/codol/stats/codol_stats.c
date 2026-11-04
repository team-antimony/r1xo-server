/* SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_stats.h"
#include "codol_profile_updates.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#define CLIENTS 32
static struct { uint32_t received; uint8_t bytes[CODOL_STATS_SIZE]; } stats[CLIENTS];
/* Script edits live here so that every profile reader observes them while the
 * uploaded bytes above stay intact for upload accounting and authentication. */
static uint8_t *session[CLIENTS];
/* QA: the client's upload exactly as received (one zlib stream), see CODOL_ClientStatsQaRaw. */
static uint8_t *qa_raw[CLIENTS];
static size_t qa_raw_size[CLIENTS];
/* QA: the upload being put back together from its pieces, see CODOL_ClientStatsAcceptQa. */
static uint8_t *qa_upload[CLIENTS];
static unsigned qa_upload_total[CLIENTS];
static uint32_t qa_upload_received[CLIENTS];
static void drop_session(unsigned client)
{ if(client < CLIENTS) { free(session[client]); session[client] = NULL; } }
void CODOL_ResetClientStats(unsigned client)
{ if(client < CLIENTS) { drop_session(client); free(qa_raw[client]); qa_raw[client] = NULL;
    free(qa_upload[client]); qa_upload[client] = NULL; qa_upload_total[client] = 0; qa_upload_received[client] = 0;
    qa_raw_size[client] = 0; memset(&stats[client], 0, sizeof(stats[client]));
    CODOL_ResetProfileUpdates(client); } }
uint32_t CODOL_ClientStatsMissing(unsigned client)
{ return client < CLIENTS ? CODOL_STATS_MASK & ~stats[client].received : CODOL_STATS_MASK; }
const uint8_t *CODOL_ClientStatsUpload(unsigned client)
{ return client < CLIENTS && !CODOL_ClientStatsMissing(client) ? stats[client].bytes : NULL; }
const uint8_t *CODOL_ClientStats(unsigned client)
{ return client < CLIENTS && session[client] ? session[client] : CODOL_ClientStatsUpload(client); }
uint8_t *CODOL_ClientStatsWritable(unsigned client)
{
    const uint8_t *upload; uint8_t *copy;
    if(client >= CLIENTS) return NULL;
    if(session[client]) return session[client];
    upload = CODOL_ClientStatsUpload(client); if(!upload) return NULL;
    copy = malloc(CODOL_STATS_SIZE); if(!copy) return NULL;
    memcpy(copy, upload, CODOL_STATS_SIZE); session[client] = copy; return copy;
}
static uint32_t profile_word(const uint8_t *p)
{ return (uint32_t)p[0] | (uint32_t)p[1]<<8 | (uint32_t)p[2]<<16 | (uint32_t)p[3]<<24; }
int CODOL_ClientClassPerkItem(unsigned client,unsigned class_index,unsigned slot,int *out)
{
    const uint8_t *profile=CODOL_ClientStats(client); unsigned offset,value;
    if(!profile || !out || class_index>=8 || slot<1 || slot>5 ||
       profile_word(profile+4)!=220 || profile_word(profile+8)!=UINT32_C(0xe4fd5218)) return 0;
    offset=0x1511+class_index*92+(6+slot)*2;
    value=profile[offset] | (unsigned)profile[offset+1]<<8;
    *out=value>=0x8000 ? (int)value-0x10000 : (int)value;
    return 1;
}
int CODOL_AcceptClientStats(unsigned client, unsigned chunk, const uint8_t *data, size_t n)
{
    size_t offset, expected; uint32_t bit;
    if(client >= CLIENTS || chunk >= CODOL_STATS_COUNT || !data) return 0;
    offset = chunk * CODOL_STATS_CHUNK; expected = CODOL_STATS_SIZE - offset;
    if(expected > CODOL_STATS_CHUNK) expected = CODOL_STATS_CHUNK;
    if(n != expected) return 0;
    bit = UINT32_C(1) << chunk;
    if(stats[client].received & bit) return !memcmp(stats[client].bytes + offset, data, n);
    /* Fresh upload bytes supersede any script edit of this client's profile. */
    drop_session(client);
    memcpy(stats[client].bytes + offset, data, n); stats[client].received |= bit;
    if(!CODOL_ClientStatsMissing(client)) CODOL_ProfileUploadReplaced(client);
    return 1;
}
/* QA 3.3.3.3 uploads its profile as one zlib stream cut into 1238-byte pieces, not the
 * 27 raw 1240-byte chunks of 1.1.1.13 (CL_CheckForResend 0x465C00 -> 0x6D81A0; the piece
 * count (size + 1237) / 1238 is set at 0x6D80D0). Every 100 ms it resends the pieces whose
 * bits are still set in the last "statResponse" mask, which starts at 0x7ffffff, and it
 * stops at "statResponse 0" (0x6D7E10). The pieces are put back together here, and the
 * finished stream is also written to qa_stats_upload.bin in the server's working directory.
 * Returns the mask of pieces still missing. */
uint32_t CODOL_ClientStatsAcceptQa(unsigned client, unsigned piece, unsigned total, const uint8_t *data,
                                   size_t n)
{
    unsigned count;
    size_t offset, expected;
    uint32_t all;
    FILE *file;
    if(client >= CLIENTS) return CODOL_STATS_MASK;
    if(!CODOL_ClientStatsMissing(client)) return 0;
    count = (total + CODOL_QA_STATS_PIECE - 1) / CODOL_QA_STATS_PIECE;
    if(!data || !count || count > CODOL_STATS_COUNT || piece >= count) return CODOL_STATS_MASK;
    all = (UINT32_C(1) << count) - 1;
    if(qa_upload_total[client] != total) {
        /* the first piece of an upload, or a stream of another size: start over */
        free(qa_upload[client]);
        qa_upload[client] = malloc(total);
        qa_upload_total[client] = qa_upload[client] ? total : 0;
        qa_upload_received[client] = 0;
        if(!qa_upload[client]) return all;
    }
    offset = (size_t)piece * CODOL_QA_STATS_PIECE;
    expected = total - offset;
    if(expected > CODOL_QA_STATS_PIECE) expected = CODOL_QA_STATS_PIECE;
    if(n == expected) {
        memcpy(qa_upload[client] + offset, data, n);
        qa_upload_received[client] |= UINT32_C(1) << piece;
    }
    if(qa_upload_received[client] != all) return all & ~qa_upload_received[client];
    free(qa_raw[client]); qa_raw[client] = qa_upload[client]; qa_raw_size[client] = total;
    qa_upload[client] = NULL; qa_upload_total[client] = 0; qa_upload_received[client] = 0;
    stats[client].received = CODOL_STATS_MASK;
    file = fopen("qa_stats_upload.bin", "wb");
    if(file) { fwrite(qa_raw[client], 1, total, file); fclose(file); }
    return 0;
}
/* QA: give the client a C1 public profile to stand in for its QA-layout upload, so the
 * C1 gametype scripts' getPlayerData/setPlayerData have a profile they can read. */
void CODOL_ClientStatsSetQaStandIn(unsigned client, const uint8_t *profile)
{
    if(client >= CLIENTS || !profile) return;
    drop_session(client);
    memcpy(stats[client].bytes, profile, CODOL_STATS_SIZE);
}
const uint8_t *CODOL_ClientStatsQaRaw(unsigned client, size_t *size)
{
    if(client >= CLIENTS || !qa_raw[client] || !size) return NULL;
    *size = qa_raw_size[client]; return qa_raw[client];
}
size_t CODOL_WriteStatsResponse(uint8_t *out, size_t cap, uint32_t missing)
{
    char text[64]; int n;
    if(!out || (missing & ~CODOL_STATS_MASK)) return 0;
    n = snprintf(text, sizeof(text), "statResponse %u", missing);
    if(n < 0 || (size_t)n >= sizeof(text) || cap < (size_t)n + 5) return 0;
    memset(out, 255, 4); memcpy(out + 4, text, (size_t)n + 1); return (size_t)n + 5;
}
