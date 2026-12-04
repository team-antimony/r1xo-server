/* SPDX-License-Identifier: AGPL-3.0-or-later */
/*
 * Centralized engine spec-violation tracker (CODOL_DEBUG_BUILD only).
 *
 * Deduplicates violations by (category, file, line) in a fixed-size table with
 * zero heap allocation in the hot path, rate-limits console output to hit #1
 * (with backtrace) and powers of 10 (10, 100, 1000, ...), and exposes
 * `codol_spec_report`, `codol_spec_clear`, and `codol_specStrict`.
 */

#include "codol_debug_spec.h"

#ifdef CODOL_DEBUG_BUILD

#include "../q_shared.h"
#include "../qcommon_io.h"
#include "../sys_main.h"
#include "../cvar.h"
#include "../cmd.h"

#include <stdarg.h>
#include <stdio.h>
#include <string.h>

#ifdef _WIN32
#include <windows.h>
#endif

#define CODOL_SPEC_MAX_ENTRIES 256
#define CODOL_SPEC_DETAIL_LEN  256

typedef struct {
    int used;
    codol_spec_cat_t cat;
    const char *file;
    int line;
    unsigned int count;
    unsigned int firstMs;
    unsigned int lastMs;
    char detail[CODOL_SPEC_DETAIL_LEN];
} codol_spec_entry_t;

static codol_spec_entry_t s_entries[CODOL_SPEC_MAX_ENTRIES];
static unsigned int s_uniqueCount;
static unsigned int s_totalCount;
static unsigned int s_overflowCount;
static cvar_t *s_specStrict;
static int s_initialized;
static volatile int s_inViolation;

static const char *const s_catNames[SPEC_CAT_COUNT] = {
    "WIRE",
    "PMOVE",
    "WEAPON",
    "SCRIPT",
    "MEM",
    "TICK",
    "THREAD"
};

const char *CODOL_SpecCategoryName(codol_spec_cat_t cat)
{
    if ((unsigned int)cat < (unsigned int)SPEC_CAT_COUNT)
        return s_catNames[cat];
    return "UNKNOWN";
}

static const char *spec_basename(const char *path)
{
    const char *s;
    const char *b;
    if (!path)
        return "?";
    s = strrchr(path, '/');
    b = strrchr(path, '\\');
    if (b && (!s || b > s))
        s = b;
    return s ? s + 1 : path;
}

static int spec_is_power_of_10(unsigned int n)
{
    if (n == 0)
        return 0;
    while (n >= 10u && (n % 10u) == 0u)
        n /= 10u;
    return n == 1u;
}

static unsigned int spec_now_ms(void)
{
    return (unsigned int)Sys_Milliseconds();
}

static void CODOL_SpecReport_f(void)
{
    CODOL_SpecReport(NULL);
}

static void CODOL_SpecClear_f(void)
{
    CODOL_SpecClear();
    Com_Printf(CON_CHANNEL_SYSTEM, "codol_spec: cleared all recorded spec violations.\n");
}

#ifdef CODOL_SERVER
extern void CODOL_DebugDump319Snap_f(void);
#endif

void CODOL_SpecInit(void)
{
    if (s_initialized)
        return;
    s_initialized = 1;
    s_specStrict = Cvar_RegisterInt("codol_specStrict", 0, 0, 1, 0,
        "DEBUG build: 1 triggers int3 / minidump on the first engine spec violation");
    Cmd_AddCommand("codol_spec_report", CODOL_SpecReport_f);
    Cmd_AddCommand("codol_spec_clear", CODOL_SpecClear_f);
#ifdef CODOL_SERVER
    Cmd_AddCommand("codol_dump_319_snap", CODOL_DebugDump319Snap_f);
#endif
}

void CODOL_SpecClear(void)
{
    memset(s_entries, 0, sizeof(s_entries));
    s_uniqueCount = 0;
    s_totalCount = 0;
    s_overflowCount = 0;
}

unsigned int CODOL_SpecTotalCount(void)
{
    return s_totalCount;
}

unsigned int CODOL_SpecUniqueCount(void)
{
    return s_uniqueCount;
}

void CODOL_SpecViolation(codol_spec_cat_t cat, const char *file, int line, const char *fmt, ...)
{
    va_list ap;
    char detail[CODOL_SPEC_DETAIL_LEN];
    const char *baseFile;
    unsigned int nowMs;
    unsigned int i;
    codol_spec_entry_t *slot = NULL;
    int isFirst = 0;

    if (s_inViolation)
        return;
    s_inViolation = 1;

    if (fmt)
    {
        va_start(ap, fmt);
        vsnprintf(detail, sizeof(detail), fmt, ap);
        va_end(ap);
        detail[sizeof(detail) - 1] = '\0';
    }
    else
    {
        detail[0] = '\0';
    }

    baseFile = spec_basename(file);
    nowMs = spec_now_ms();
    s_totalCount++;

    for (i = 0; i < s_uniqueCount; i++)
    {
        if (s_entries[i].cat == cat &&
            s_entries[i].line == line &&
            s_entries[i].file &&
            strcmp(s_entries[i].file, baseFile) == 0)
        {
            slot = &s_entries[i];
            break;
        }
    }

    if (!slot)
    {
        if (s_uniqueCount < CODOL_SPEC_MAX_ENTRIES)
        {
            slot = &s_entries[s_uniqueCount++];
            slot->used = 1;
            slot->cat = cat;
            slot->file = baseFile;
            slot->line = line;
            slot->count = 1;
            slot->firstMs = nowMs;
            slot->lastMs = nowMs;
            strncpy(slot->detail, detail, sizeof(slot->detail) - 1);
            slot->detail[sizeof(slot->detail) - 1] = '\0';
            isFirst = 1;
        }
        else
        {
            s_overflowCount++;
            if (spec_is_power_of_10(s_overflowCount))
            {
                Com_PrintWarning(CON_CHANNEL_SYSTEM,
                    "^3[SPEC:%s] %s:%d (table full, overflow #%u): %s\n",
                    CODOL_SpecCategoryName(cat), baseFile, line, s_overflowCount, detail);
            }
            s_inViolation = 0;
            return;
        }
    }
    else
    {
        slot->count++;
        slot->lastMs = nowMs;
        strncpy(slot->detail, detail, sizeof(slot->detail) - 1);
        slot->detail[sizeof(slot->detail) - 1] = '\0';
    }

    if (isFirst)
    {
        Com_PrintWarning(CON_CHANNEL_SYSTEM,
            "^3[SPEC:%s] %s:%d: %s\n",
            CODOL_SpecCategoryName(cat), baseFile, line, detail);
        Sys_PrintBacktrace();
        if (s_specStrict && s_specStrict->integer)
        {
            s_inViolation = 0;
            asm("int $3");
            return;
        }
    }
    else if (spec_is_power_of_10(slot->count))
    {
        Com_PrintWarning(CON_CHANNEL_SYSTEM,
            "^3[SPEC:%s] %s:%d (x%u): %s\n",
            CODOL_SpecCategoryName(cat), baseFile, line, slot->count, detail);
    }

    s_inViolation = 0;
}

void CODOL_SpecReport(const char *reason)
{
    unsigned int cat, i;

    /* Automatic shutdown/map-change dumps stay quiet when zero violations occurred. */
    if (reason && s_totalCount == 0)
        return;

    Com_Printf(CON_CHANNEL_SYSTEM,
        "\n==================== CODOL SPEC VIOLATION REPORT%s%s ====================\n",
        reason ? " (" : "", reason ? reason : "");
    if (reason)
        Com_Printf(CON_CHANNEL_SYSTEM, "Trigger: %s\n", reason);

    if (s_totalCount == 0)
    {
        Com_Printf(CON_CHANNEL_SYSTEM, "  No engine spec violations recorded.\n");
        Com_Printf(CON_CHANNEL_SYSTEM, "======================================================================\n");
        return;
    }

    Com_Printf(CON_CHANNEL_SYSTEM, "  Total hits: %u  |  Unique sites: %u%s\n",
        s_totalCount, s_uniqueCount,
        s_overflowCount ? "  (table overflowed)" : "");

    for (cat = 0; cat < (unsigned int)SPEC_CAT_COUNT; cat++)
    {
        unsigned int catHits = 0;
        for (i = 0; i < s_uniqueCount; i++)
        {
            if (s_entries[i].cat == (codol_spec_cat_t)cat)
                catHits += s_entries[i].count;
        }
        if (catHits == 0)
            continue;

        Com_Printf(CON_CHANNEL_SYSTEM, "  [%s] (%u total)\n",
            CODOL_SpecCategoryName((codol_spec_cat_t)cat), catHits);
        for (i = 0; i < s_uniqueCount; i++)
        {
            if (s_entries[i].cat != (codol_spec_cat_t)cat)
                continue;
            Com_Printf(CON_CHANNEL_SYSTEM, "    x%-6u %s:%d  %s\n",
                s_entries[i].count, s_entries[i].file, s_entries[i].line, s_entries[i].detail);
        }
    }

    if (s_overflowCount > 0)
    {
        Com_Printf(CON_CHANNEL_SYSTEM, "  [OVERFLOW] %u additional violations beyond %d unique sites\n",
            s_overflowCount, CODOL_SPEC_MAX_ENTRIES);
    }
    Com_Printf(CON_CHANNEL_SYSTEM, "======================================================================\n");
}

#else
/* Release build: empty translation unit sentinel to satisfy ISO C. */
typedef int codol_debug_spec_unused_t;
#endif /* CODOL_DEBUG_BUILD */
