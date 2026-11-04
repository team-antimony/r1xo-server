/* Offline harness: load a QA configstring bank file and emit the gamestate. */
#include "codol_configstrings.h"
#include "codol_qa_gamestate.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define N CODOL_QA_MAX_CONFIGSTRINGS

static char *values[N];
static unsigned char types[N];
static unsigned char out[262144];

int main(int argc, char **argv)
{
    codol_msg_t msg;
    FILE *file;
    size_t n;
    unsigned long crc;
    if (argc != 5) return 4;
    file = fopen(argv[2], "rb");
    if (!file) return 5;
    n = fread(types, 1, sizeof(types), file);
    if (n != sizeof(types) || fgetc(file) != EOF) { fclose(file); return 5; }
    fclose(file);
    crc = strtoul(argv[3], NULL, 10);
    if (CODOL_QALoadConfigstringBank(argv[1], values, N, types, N)) {
        puts("FAIL");
        return 0;
    }
    CODOL_MsgWriteInit(&msg, out, sizeof(out));
    if (!CODOL_WriteQAGamestate(&msg, (const char *const *)values, types, N,
                                argv[4], "mp", (uint32_t)crc, 7, 0, 0x11223344u)) {
        puts("FAIL");
        return 0;
    }
    {
        size_t i;
        for (i = 0; i < msg.size; ++i) printf("%02x", out[i]);
        printf("\n");
    }
    return 0;
}
