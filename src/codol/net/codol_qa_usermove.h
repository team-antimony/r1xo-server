/* QA 3.3.3.3 client movement (clc move) decoding.
 *
 * Wire evidence: the QA 3.3.3.3 clc move body, checked against qa3333.exe MSG_WriteDeltaUsercmdKey
 * 0x5A1BE0 and the independent decoder tests/qa_oracle/codol_usercmd.py (field34 variant).
 *
 * The QA command is the C1 command plus one optional 11-bit field (+34) inside
 * the buttons&4 group, and its move body carries FIVE trailing u32 words
 * (predicted origin x/y/z, serverTime, QA extra word) where C1 carries four.
 * None of this changes codol_usercmd_t: the QA-only field is returned
 * separately so the legacy 32-byte ABI stays intact.
 *
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_QA_USERMOVE_H
#define CODOL_QA_USERMOVE_H
#include "codol_usercmd.h"
#include "msg.h"
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif

/* QA Com_HashKey 0x62D850 (signed bytes, no legacy '%'/high-byte sanitising)
 * combined with the acknowledged command, checksum feed and sequence.
 * Implemented in codol_qa_usercmd.c. */
uint32_t CODOL_QAUsercmdKey(uint32_t ack, uint32_t checksum,
                            const uint8_t *command, size_t length);

/* Atomic: on failure *to is untouched and the caller sees failed/m->failed. */
int CODOL_ReadQAUsercmd(codol_msg_t *m, uint32_t key,
                        const codol_usercmd_t *from, codol_usercmd_t *to,
                        uint16_t *field34);

/* One QA move body: `count` delta commands, then origin[3], serverTime and the
 * QA extra u32. Consumes the whole body and advances msg only on success.
 * `trailer` (optional) receives the QA extra word so callers can log it. */
int CODOL_ReadQAUsermoveMSGFrom(msg_t *msg, uint32_t key, unsigned count,
                                const codol_usercmd_t *from,
                                codol_usercmd_t *commands, size_t capacity,
                                float origin[3], uint32_t *origin_time,
                                uint32_t *trailer);

#ifdef CODOL_SERVER
/* cvar codol_qaUsermoveProbe; effective only together with codol_qaGamestateProbe. */
int CODOL_QAUsermoveProbeEnabled(void);
#endif
#ifdef __cplusplus
}
#endif
#endif
