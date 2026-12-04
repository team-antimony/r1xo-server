/* SPDX-License-Identifier: AGPL-3.0-or-later */
/*
 * Standalone 32-bit unit test for src/codol/codol_debug_spec.c:
 * verifies deduplication, hit counting, power-of-10 rate-limiting,
 * table-full overflow safety, and codol_spec_report / codol_spec_clear.
 */

#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CODOL_DEBUG_BUILD 1

#include "../src/q_shared.h"
#include "../src/qcommon_io.h"
#include "../src/sys_main.h"
#include "../src/cvar.h"
#include "../src/cmd.h"

#define CHECK(cond) do { \
    if (!(cond)) { \
        fprintf(stderr, "CHECK FAILED at %s:%d: %s\n", __FILE__, __LINE__, #cond); \
        return 1; \
    } \
} while (0)

static int g_warnCount;
static int g_printCount;
static int g_backtraceCount;
static unsigned int g_nowMs = 1000u;
static char g_lastPrint[1024];
static cvar_t g_strictCvar;
static int g_cmdCount;

void QDECL Com_PrintWarning(conChannel_t channel, const char *fmt, ...)
{
    va_list ap;
    (void)channel;
    va_start(ap, fmt);
    vsnprintf(g_lastPrint, sizeof(g_lastPrint), fmt, ap);
    va_end(ap);
    g_warnCount++;
}

void QDECL Com_Printf(conChannel_t channel, const char *fmt, ...)
{
    va_list ap;
    (void)channel;
    va_start(ap, fmt);
    vsnprintf(g_lastPrint, sizeof(g_lastPrint), fmt, ap);
    va_end(ap);
    g_printCount++;
}

void Sys_PrintBacktrace(void)
{
    g_backtraceCount++;
}

unsigned int Sys_Milliseconds(void)
{
    return g_nowMs;
}

cvar_t *Cvar_RegisterInt(const char *var_name, int var_value, int min_value, int max_value, unsigned short flags, const char *var_description)
{
    (void)var_name; (void)min_value; (void)max_value; (void)flags; (void)var_description;
    g_strictCvar.integer = var_value;
    return &g_strictCvar;
}

qboolean Cmd_AddCommand(const char *cmd_name, xcommand_t function)
{
    (void)cmd_name; (void)function;
    g_cmdCount++;
    return qtrue;
}

#include "../src/codol/codol_debug_spec.c"

int main(void)
{
    int i;

    CODOL_SpecInit();
    CHECK(g_cmdCount == 2);

    /* 1. Automatic report on empty table stays quiet */
    g_printCount = 0;
    CODOL_SpecReport("SV_Shutdown");
    CHECK(g_printCount == 0);

    /* 2. Manual report on empty table prints clean summary */
    CODOL_SpecReport(NULL);
    CHECK(g_printCount > 0);

    /* 3. Deduplication + power-of-10 rate-limiting across 100 hits of same site */
    g_warnCount = 0;
    g_backtraceCount = 0;
    for (i = 0; i < 100; i++)
    {
        g_nowMs += 50;
        CODOL_SpecViolation(SPEC_WIRE, "src/codol/test_wire.c", 42, "hit %d", i + 1);
    }
    CHECK(CODOL_SpecTotalCount() == 100u);
    CHECK(CODOL_SpecUniqueCount() == 1u);
    CHECK(g_backtraceCount == 1); /* backtrace only on hit #1 */
    CHECK(g_warnCount == 3);      /* logged only on hits #1, #10, #100 */

    /* 4. Different category at same file:line is tracked separately */
    CODOL_SpecViolation(SPEC_WEAPON, "src/codol/test_wire.c", 42, "weapon check");
    CHECK(CODOL_SpecUniqueCount() == 2u);
    CHECK(CODOL_SpecTotalCount() == 101u);

    /* 5. Report prints non-empty summary when reason is set */
    g_printCount = 0;
    CODOL_SpecReport("Sys_Quit");
    CHECK(g_printCount >= 5);

    /* 6. Clear resets all state */
    CODOL_SpecClear();
    CHECK(CODOL_SpecTotalCount() == 0u);
    CHECK(CODOL_SpecUniqueCount() == 0u);

    /* 7. Table-full overflow safety (> CODOL_SPEC_MAX_ENTRIES unique sites) */
    g_warnCount = 0;
    g_backtraceCount = 0;
    for (i = 0; i < CODOL_SPEC_MAX_ENTRIES + 25; i++)
    {
        CODOL_SpecViolation(SPEC_SCRIPT, "overflow.c", i + 1, "site %d", i + 1);
    }
    CHECK(CODOL_SpecUniqueCount() == CODOL_SPEC_MAX_ENTRIES);
    CHECK(CODOL_SpecTotalCount() == (unsigned int)(CODOL_SPEC_MAX_ENTRIES + 25));
    CHECK(s_overflowCount == 25u);
    CHECK(g_backtraceCount == CODOL_SPEC_MAX_ENTRIES);
    /* 256 first hits + overflow #1 and #10 = 258 warnings */
    CHECK(g_warnCount == CODOL_SPEC_MAX_ENTRIES + 2);

    CODOL_SpecClear();
    printf("test_codol_debug_spec: ALL PASSED\n");
    return 0;
}
