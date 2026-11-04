/* Native CoDOL netchan implementation. No binary patching or hooks.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifdef CODOL_SERVER
#include "netchan.h"
#include "codol_wire.h"
#include "codol_crypto.h"
#include <string.h>

/* QA's client writes up to 2048 payload bytes. Keep fragment bookkeeping
 * outside the engine's 2048-byte payload bank without changing netchan_t or
 * client_t: retained assembly depends on both layouts. Slots are bounded and
 * released whenever Netchan_Setup reuses a channel. Legacy storage is unchanged. */
static struct {
    netchan_t *owner;
    codol_fragments_t state;
} qa_fragment_states[MAX_CLIENTS];

void CODOL_NetchanResetFragments(netchan_t *chan)
{
    unsigned i;
    for (i = 0; i < MAX_CLIENTS; ++i) {
        if (qa_fragment_states[i].owner == chan) {
            memset(&qa_fragment_states[i], 0, sizeof(qa_fragment_states[i]));
            return;
        }
    }
}

static codol_fragments_t *qa_fragment_state(netchan_t *chan)
{
    unsigned i, available = MAX_CLIENTS;
    for (i = 0; i < MAX_CLIENTS; ++i) {
        if (qa_fragment_states[i].owner == chan) return &qa_fragment_states[i].state;
        if (!qa_fragment_states[i].owner && available == MAX_CLIENTS) available = i;
    }
    if (available == MAX_CLIENTS) return NULL;
    qa_fragment_states[available].owner = chan;
    memset(&qa_fragment_states[available].state, 0, sizeof(codol_fragments_t));
    return &qa_fragment_states[available].state;
}

qboolean CODOL_NetchanProcess(netchan_t *chan, msg_t *msg)
{
    uint32_t raw, sequence;
    codol_fragments_t fragments, *qa_state = NULL;
    byte *payload;
    size_t capacity;
    int has_qport = chan->sock == NS_SERVER && !CODOL_DtlsQa();
    int result, header = has_qport ? 6 : 4;
    MSG_BeginReading(msg);
    if (msg->cursize < header) return qfalse;
    raw = (uint32_t)MSG_ReadLong(msg);
    if (has_qport) MSG_ReadShort(msg);
    sequence = raw & CODOL_SEQUENCE_MASK;
    if (raw & CODOL_ACK_BIT) return qfalse;
    if (sequence <= (uint32_t)chan->incomingSequence) return qfalse;
    if (!(raw & CODOL_FRAGMENT_BIT)) {
        if (raw != sequence) return qfalse;
        chan->dropped = sequence - (chan->incomingSequence + 1);
        chan->incomingSequence = sequence;
        return qtrue;
    }
    if (!chan->fragmentBuffer || chan->fragmentBufferSize <= 0) return qfalse;
    payload = chan->fragmentBuffer;
    capacity = (size_t)chan->fragmentBufferSize;
    if (CODOL_DtlsQa()) {
        qa_state = qa_fragment_state(chan);
        if (!qa_state) return qfalse;
        fragments = *qa_state;
    } else {
        if (capacity <= sizeof(fragments)) return qfalse;
        memcpy(&fragments, payload, sizeof(fragments));
        payload += sizeof(fragments);
        capacity -= sizeof(fragments);
    }
    result = CODOL_ReadFragmentStride(&fragments, payload, capacity, raw,
        msg->data + header, msg->cursize - header,
        CODOL_DtlsQa() ? CODOL_QA_FRAGMENT_SIZE : CODOL_FRAGMENT_SIZE);
    if (result < 0) return qfalse;
    if (qa_state) *qa_state = fragments;
    else memcpy(chan->fragmentBuffer, &fragments, sizeof(fragments));
    if (result != CODOL_WIRE_COMPLETE) return qfalse;
    if (msg->maxsize < 4 || fragments.length > (unsigned)(msg->maxsize - 4))
        return qfalse;
    MSG_Init(msg, msg->data, msg->maxsize);
    MSG_WriteLong(msg, sequence);
    MSG_WriteData(msg, payload, fragments.length);
    msg->readcount = 4;
    msg->bit = 32;
    chan->fragmentSequence = sequence;
    chan->fragmentLength = 0;
    chan->dropped = sequence - (chan->incomingSequence + 1);
    chan->incomingSequence = sequence;
    return qtrue;
}

qboolean CODOL_NetchanTransmitNextFragment(netchan_t *chan)
{
    byte packet[MAX_PACKETLEN];
    size_t length, chunk;
    unsigned stride = CODOL_DtlsQa() ? CODOL_QA_FRAGMENT_SIZE : CODOL_FRAGMENT_SIZE;
    if (!chan->unsentFragments || chan->unsentFragmentStart < 0 ||
        chan->unsentLength <= chan->unsentFragmentStart) return qfalse;
    length = CODOL_WritePacketStride(packet, sizeof(packet), chan->outgoingSequence,
        chan->sock == NS_CLIENT && !CODOL_DtlsQa() ? chan->qport : -1, chan->unsentBuffer,
        chan->unsentLength, chan->unsentFragmentStart / stride, stride);
    if (!length || !NET_SendPacket(chan->sock, length, packet, &chan->remoteAddress))
        return qfalse;
    chunk = chan->unsentLength - chan->unsentFragmentStart;
    if (chunk > stride) chunk = stride;
    chan->unsentFragmentStart += chunk;
    if (chan->unsentFragmentStart == chan->unsentLength) {
        ++chan->outgoingSequence;
        chan->unsentFragments = qfalse;
    }
    return qtrue;
}

qboolean CODOL_NetchanTransmit(netchan_t *chan, int length, const byte *data)
{
    byte packet[MAX_PACKETLEN];
    size_t size;
    unsigned stride = CODOL_DtlsQa() ? CODOL_QA_FRAGMENT_SIZE : CODOL_FRAGMENT_SIZE;
    if (length < 0 || (!data && length) || length > chan->unsentBufferSize ||
        length > (int)(stride * CODOL_MAX_FRAGMENTS) || chan->unsentFragments ||
        (unsigned)chan->outgoingSequence > CODOL_SEQUENCE_MASK) return qfalse;
    if (length >= (int)stride) {
        if (!chan->unsentBuffer) return qfalse;
        chan->unsentFragmentStart = 0;
        chan->unsentFragments = qtrue;
        chan->unsentLength = length;
        memcpy(chan->unsentBuffer, data, length);
        return CODOL_NetchanTransmitNextFragment(chan);
    }
    size = CODOL_WritePacketStride(packet, sizeof(packet), chan->outgoingSequence,
        chan->sock == NS_CLIENT && !CODOL_DtlsQa() ? chan->qport : -1,
        data, length, 0, stride);
    if (!size || !NET_SendPacket(chan->sock, size, packet, &chan->remoteAddress))
        return qfalse;
    ++chan->outgoingSequence;
    return qtrue;
}
qboolean CODOL_NetchanSubmit(netchan_t *chan, int length, const byte *data)
{
    qboolean sent;
    if (!chan || chan->unsentFragments) return qfalse;
    sent = CODOL_NetchanTransmit(chan, length, data);
    /* C1's message reassembler consumes a fragment set as one snapshot. Send
     * the complete set in this server frame, matching the reference server's
     * split_or_whole/send loop. Draining one fragment per 50 ms server frame
     * made every ordinary two-fragment snapshot arrive at 10 Hz and kept the
     * client's command clock another full snapshot behind, producing visible
     * prediction replay. A socket failure leaves the owned queue intact for
     * the engine's normal retry path. */
    while (sent && chan->unsentFragments)
        sent = CODOL_NetchanTransmitNextFragment(chan);
    return sent;
}
#endif
