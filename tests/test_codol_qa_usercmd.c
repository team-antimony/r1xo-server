/* Offline PE32 codec harness; no engine or network dependencies. */
#include "codol_usercmd.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
extern uint32_t CODOL_QAUsercmdKey(uint32_t, uint32_t, const uint8_t *, size_t) __attribute__((weak));
_Static_assert(sizeof(void *) == 4, "run real PE32 harness");
_Static_assert(sizeof(codol_usercmd_t) == 32, "legacy ABI must remain unchanged");
int main(void)
{
    char op[8], hex[8192]; unsigned ack, checksum; size_t i, n; uint8_t bytes[4096];
    while (scanf("%7s %u %u %8191s", op, &ack, &checksum, hex) == 4) {
        n = strcmp(hex, "-") ? strlen(hex) / 2 : 0;
        for (i = 0; i < n; ++i) { unsigned v; if (sscanf(hex + 2*i, "%2x", &v) != 1) return 2; bytes[i] = (uint8_t)v; }
        if (!strcmp(op, "K")) {
            if (!CODOL_QAUsercmdKey) puts("MISSING_QA_KEY");
            else printf("%u\n", (unsigned)CODOL_QAUsercmdKey(ack, checksum, bytes, n));
        } else if (!strcmp(op, "L")) printf("%u\n", (unsigned)CODOL_UsercmdKey(ack, checksum, bytes, n));
        else return 3;
    }
    return 0;
}
