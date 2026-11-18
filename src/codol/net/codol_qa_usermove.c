/* QA 3.3.3.3 client movement decoding. See codol_qa_usermove.h for evidence.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_qa_usermove.h"
#include "codol_319_csmap.h"
#include <limits.h>
#include <math.h>
#include <string.h>
#ifdef CODOL_SERVER
#include "codol_qa_gamestate.h"
#include "cvar.h"
#endif

static uint32_t qa_delta_bits(codol_msg_t *m, uint32_t key, uint32_t old, unsigned n)
{
    return CODOL_ReadBits(m, 1) ?
        (CODOL_ReadBits(m, n) ^ (key & ((UINT32_C(1) << n) - 1))) : old;
}
static uint16_t qa_delta_short(codol_msg_t *m, uint32_t key, uint16_t old)
{
    return CODOL_ReadBits(m, 1) ? (uint16_t)(CODOL_ReadShort(m) ^ key) : old;
}
static uint8_t qa_delta_byte(codol_msg_t *m, uint32_t key, uint8_t old)
{
    return CODOL_ReadBits(m, 1) ? (uint8_t)(CODOL_ReadByte(m) ^ key) : old;
}

int CODOL_ReadQAUsercmd(codol_msg_t *m, uint32_t key,
                        const codol_usercmd_t *from, codol_usercmd_t *to,
                        uint16_t *field34)
{
    codol_msg_t r;
    codol_usercmd_t c;
    uint16_t extra = 0;
    uint32_t k, fire, upper;
    unsigned expected = 7, i;
    /* CoD Online 3.19.26.22 (MSG_WriteDeltaUsercmdKey sub_66F410) writes the same command with the three weapon
     * fields 11 bits wide (weapon numbers grew with its weapon list); read at QA's 10 every 3.19 move failed and
     * the player was held at the spawn point. */
    const unsigned wbits = CODOL_319Enabled() ? 11 : 10;

    if (!m || !from || !to) return 0;
    r = *m;
    c = *from;

    c.serverTime = CODOL_ReadBits(&r, 1) ? from->serverTime + CODOL_ReadByte(&r) :
                                          CODOL_ReadLong(&r);
    if (CODOL_ReadBits(&r, 1) ^ (key & 1)) {
        if (!(CODOL_ReadBits(&r, 1) ^ (key & 1))) {
            expected = 2;
            k = key ^ c.serverTime;
            c.buttons = (from->buttons & ~UINT32_C(1)) | (CODOL_ReadBits(&r, 1) ^ (k & 1));
            c.angles[0] = qa_delta_short(&r, k, from->angles[0]);
            c.angles[1] = qa_delta_short(&r, k, from->angles[1]);
            c.direction = (uint8_t)qa_delta_bits(&r, k, from->direction, 4);
        } else {
            expected = 5;
            fire = CODOL_ReadBits(&r, 1) ^ (key & 1);
            c.angles[0] = qa_delta_short(&r, key, from->angles[0]);
            c.angles[1] = qa_delta_short(&r, key, from->angles[1]);
            c.direction = (uint8_t)qa_delta_bits(&r, key, from->direction, 4);
            k = key ^ c.serverTime;
            c.angles[2] = qa_delta_short(&r, k, from->angles[2]);
            upper = qa_delta_bits(&r, k, from->buttons >> 1, 29);
            c.buttons = upper * 2 | fire;
            c.weapon = (uint16_t)qa_delta_bits(&r, k, from->weapon, wbits);
            c.offHandIndex = (uint16_t)qa_delta_bits(&r, k, from->offHandIndex, wbits);
            c.altModeWeapon = (uint16_t)qa_delta_bits(&r, k, from->altModeWeapon, wbits);
            if (c.buttons & 0x20000) {
                for (i = 0; i < 2; ++i)
                    c.selectedLocation[i] = qa_delta_byte(&r, k, from->selectedLocation[i]);
                c.selectedLocationAngle = qa_delta_byte(&r, k, from->selectedLocationAngle);
            }
            if (c.buttons & 0x200000)
                for (i = 0; i < 2; ++i)
                    c.remoteAngles[i] = qa_delta_byte(&r, k, from->remoteAngles[i]);
            if (c.buttons & 4) {
                c.meleeChargeYaw = qa_delta_short(&r, k, from->meleeChargeYaw);
                c.meleeChargeDist = (uint8_t)qa_delta_bits(&r, k, from->meleeChargeDist, 8);
                /* QA-only 11-bit field. Present whenever the melee group is,
                 * regardless of its value, so it cannot be skipped. */
                extra = (uint16_t)qa_delta_bits(&r, k, 0, 11);
            }
        }
    }
    if (CODOL_ReadBits(&r, 3) != expected || r.failed) {
        m->failed = 1;
        return 0;
    }
    *to = c;
    if (field34) *field34 = extra;
    *m = r;
    return 1;
}

int CODOL_ReadQAUsermoveMSGFrom(msg_t *msg, uint32_t key, unsigned count,
                                const codol_usercmd_t *from,
                                codol_usercmd_t *commands, size_t capacity,
                                float origin[3], uint32_t *origin_time,
                                uint32_t *trailer)
{
    codol_usercmd_t decoded[CODOL_MAX_USERCMDS], base;
    codol_msg_t wire;
    float position[3];
    uint32_t time, extra;
    unsigned i;

    if (!msg) return 0;
    if (!commands || !origin || !origin_time || !count || count > CODOL_MAX_USERCMDS ||
        count > capacity || msg->overflowed || msg->splitData || msg->cursize < 0 ||
        msg->readcount < 0 || msg->bit < 0 || msg->readcount > msg->cursize ||
        msg->cursize > INT_MAX / 8 ||
        ((msg->bit & 7) && msg->bit / 8 >= msg->readcount))
        goto fail;

    memset(&base, 0, sizeof(base));
    if (from) base = *from;

    CODOL_MsgReadInit(&wire, msg->data, (size_t)msg->cursize);
    wire.cursor = (size_t)msg->readcount;
    wire.bit = (size_t)msg->bit;
    for (i = 0; i < count; ++i) {
        if (!CODOL_ReadQAUsercmd(&wire, key, &base, &decoded[i], NULL)) goto fail;
        base = decoded[i];
    }
    for (i = 0; i < 3; ++i) {
        uint32_t word = CODOL_ReadLong(&wire);
        memcpy(position + i, &word, 4);
        if (!isfinite(position[i])) goto fail;
    }
    time = CODOL_ReadLong(&wire);
    extra = CODOL_ReadLong(&wire);
    if (wire.failed) goto fail;

    memcpy(commands, decoded, count * sizeof(*commands));
    memcpy(origin, position, sizeof(position));
    *origin_time = time;
    if (trailer) *trailer = extra;
    msg->readcount = (int)wire.cursor;
    msg->bit = (int)wire.bit;
    return 1;
fail:
    msg->overflowed = qtrue;
    return 0;
}

#ifdef CODOL_SERVER
int CODOL_QAUsermoveProbeEnabled(void)
{
    const cvar_t *flag = Cvar_FindVar("codol_qaUsermoveProbe");
    return CODOL_QAGamestateProbeEnabled() && flag && flag->boolean;
}
#endif
