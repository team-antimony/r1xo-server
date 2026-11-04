/* Exact QA3333 wire helpers, isolated from the C1 API.
 * Static evidence: qa3333.exe SHA256
 * e3823fd6afc80fb25fa84747e6e9634707b9a0b189357a5466921cda354af37b,
 * Com_HashKey 0x62D850 (signed bytes and arithmetic shifts).
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_usercmd.h"

/* Defined arithmetical right shift without implementation-defined signed >>. */
static uint32_t sar10(uint32_t x)
{
    return (x >> 10) | ((x & UINT32_C(0x80000000)) ? UINT32_C(0xffc00000) : 0);
}

uint32_t CODOL_QAUsercmdKey(uint32_t ack, uint32_t checksum,
                           const uint8_t *command, size_t length)
{
    uint32_t hash = 0; size_t i;
    if (length > 32) length = 32;
    if (command) for (i = 0; i < length && command[i]; ++i) {
        int32_t c = command[i] < 128 ? command[i] : (int32_t)command[i] - 256;
        hash += (uint32_t)(c * (119 + (int32_t)i));
    }
    return ack ^ checksum ^ hash ^ sar10(hash ^ sar10(hash));
}
