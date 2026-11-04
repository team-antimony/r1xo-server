/* Offline PE32 harness for the QA 3.3.3.3 clc-move decoder.
 * No engine, network, or client dependency. Reads test vectors on stdin and
 * prints decoded fields; the Python driver owns the independent oracle. */
#include "codol_qa_usermove.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

_Static_assert(sizeof(void *) == 4, "run the real PE32 harness");
_Static_assert(sizeof(codol_usercmd_t) == 32, "legacy usercmd ABI stayed 32 bytes");

static int hexval(int c)
{
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

static size_t parse(const char *hex, unsigned char *out, size_t cap)
{
    size_t n = 0;
    if (!strcmp(hex, "-")) return 0;
    while (hex[0] && hex[1]) {
        int hi = hexval(hex[0]), lo = hexval(hex[1]);
        if (hi < 0 || lo < 0 || n >= cap) return (size_t)-1;
        out[n++] = (unsigned char)(hi * 16 + lo);
        hex += 2;
    }
    if (hex[0]) return (size_t)-1;
    return n;
}

static void base_from(codol_usercmd_t *b, const unsigned v[17])
{
    memset(b, 0, sizeof(*b));
    b->serverTime = v[0]; b->buttons = v[1];
    b->angles[0] = (uint16_t)v[2]; b->angles[1] = (uint16_t)v[3];
    b->angles[2] = (uint16_t)v[4];
    b->weapon = (uint16_t)v[5]; b->offHandIndex = (uint16_t)v[6];
    b->altModeWeapon = (uint16_t)v[7]; b->meleeChargeYaw = (uint16_t)v[8];
    b->direction = (uint8_t)v[9]; b->meleeChargeDist = (uint8_t)v[10];
    b->selectedLocation[0] = (uint8_t)v[11]; b->selectedLocation[1] = (uint8_t)v[12];
    b->selectedLocationAngle = (uint8_t)v[13];
    b->remoteAngles[0] = (uint8_t)v[14]; b->remoteAngles[1] = (uint8_t)v[15];
}

static void emit(const char *tag, const codol_usercmd_t *c, unsigned extra)
{
    printf("%s %u %u %u %u %u %u %u %u %u %u %u %u %u %u %u %u %u\n", tag,
        c->serverTime, c->buttons, c->angles[0], c->angles[1], c->angles[2],
        c->weapon, c->offHandIndex, c->altModeWeapon, c->meleeChargeYaw,
        c->direction, c->meleeChargeDist, c->selectedLocation[0],
        c->selectedLocation[1], c->selectedLocationAngle,
        c->remoteAngles[0], c->remoteAngles[1], extra);
}

int main(void)
{
    char op[4], hex[20000];
    unsigned v[17], key, count, cut;
    codol_usercmd_t base, cmd[CODOL_MAX_USERCMDS];
    unsigned char bytes[8000];
    size_t n;

    while (scanf("%3s %u", op, &key) == 2) {
        if (!strcmp(op, "U")) {
            unsigned extra = 0, i;
            codol_msg_t m;
            if (scanf("%u %u %u %u %u %u %u %u %u %u %u %u %u %u %u %u",
                      &v[0], &v[1], &v[2], &v[3], &v[4], &v[5], &v[6], &v[7],
                      &v[8], &v[9], &v[10], &v[11], &v[12], &v[13], &v[14], &v[15]) != 16)
                return 2;
            if (scanf("%19999s", hex) != 1) return 2;
            (void)i;
            n = parse(hex, bytes, sizeof(bytes));
            if (n == (size_t)-1) return 2;
            base_from(&base, v);
            CODOL_MsgReadInit(&m, bytes, n);
            if (!CODOL_ReadQAUsercmd(&m, key, &base, &cmd[0], (uint16_t *)&extra)) {
                puts("FAIL");
                continue;
            }
            emit("D", &cmd[0], extra);
        } else if (!strcmp(op, "M")) {
            float origin[3]; uint32_t time = 0, extra = 0; unsigned i;
            if (scanf("%u", &count) != 1) return 2;
            for (i = 0; i < 16; ++i) if (scanf("%u", &v[i]) != 1) return 2;
            if (scanf("%19999s", hex) != 1) return 2;
            n = parse(hex, bytes, sizeof(bytes));
            if (n == (size_t)-1) return 2;
            base_from(&base, v);
            {
                msg_t msg;
                memset(&msg, 0, sizeof(msg));
                msg.data = (byte *)bytes; msg.cursize = (int)n; msg.maxsize = (int)sizeof(bytes);
                if (!CODOL_ReadQAUsermoveMSGFrom(&msg, key, count, &base, cmd,
                        CODOL_MAX_USERCMDS, origin, &time, &extra)) {
                    puts("FAIL");
                    continue;
                }
                printf("MOK %u %u %u", time, extra, count);
                for (i = 0; i < 3; ++i) {
                    uint32_t w;
                    memcpy(&w, origin + i, 4);
                    printf(" %u", w);
                }
                putchar('\n');
            }
            for (i = 0; i < count; ++i) emit("CMD", &cmd[i], 0);
        } else if (!strcmp(op, "T")) {
            codol_msg_t m;
            unsigned extra = 0, i;
            if (scanf("%u", &cut) != 1) return 2;
            for (i = 0; i < 16; ++i) if (scanf("%u", &v[i]) != 1) return 2;
            if (scanf("%19999s", hex) != 1) return 2;
            n = parse(hex, bytes, sizeof(bytes));
            if (n == (size_t)-1 || cut > n) return 2;
            base_from(&base, v);
            CODOL_MsgReadInit(&m, bytes, cut);
            puts(CODOL_ReadQAUsercmd(&m, key, &base, &cmd[0], (uint16_t *)&extra) ?
                 "UNEXPECTED_OK" : "FAIL");
        } else return 3;
    }
    return 0;
}
