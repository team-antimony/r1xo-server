/* SPDX-License-Identifier: AGPL-3.0-or-later */
/*
 * Standalone 32-bit unit test for CODOL_DEBUG_BUILD zone allocator poisoning
 * and canary integrity checks in src/qcommon_mem.c.
 */

#include <setjmp.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define CODOL_DEBUG_BUILD 1
#define CODOL_MEM_STANDALONE_TEST 1

#include "../src/q_shared.h"
#include "../src/qcommon_mem.h"
#include "../src/qcommon.h"
#include "../src/qcommon_logprint.h"
#include "../src/filesystem.h"
#include "../src/cvar.h"
#include "../src/cmd.h"

#define CHECK(cond) do { \
    if (!(cond)) { \
        fprintf(stderr, "CHECK FAILED at %s:%d: %s\n", __FILE__, __LINE__, #cond); \
        return 1; \
    } \
} while (0)

static jmp_buf g_err_jmp;
static int g_err_armed;
static char g_last_err[512];

void QDECL Com_Error(int code, const char *fmt, ...)
{
    va_list ap;
    (void)code;
    va_start(ap, fmt);
    vsnprintf(g_last_err, sizeof(g_last_err), fmt, ap);
    va_end(ap);
    if (g_err_armed)
    {
        g_err_armed = 0;
        longjmp(g_err_jmp, 1);
    }
    fprintf(stderr, "UNEXPECTED Com_Error: %s\n", g_last_err);
    abort();
}

void QDECL Com_Printf(conChannel_t channel, const char *fmt, ...) { (void)channel; (void)fmt; }
void QDECL Com_PrintError(conChannel_t channel, const char *fmt, ...) { (void)channel; (void)fmt; }
int QDECL Com_sprintf(char *dest, int size, const char *fmt, ...)
{
    va_list ap;
    int n;
    va_start(ap, fmt);
    n = vsnprintf(dest, (size_t)size, fmt, ap);
    va_end(ap);
    return n;
}
void Com_Memset(void *dest, byte val, int count) { memset(dest, val, (size_t)count); }

static cvar_t g_zone_megs_cvar;
cvar_t *Cvar_RegisterInt(const char *var_name, int var_value, int min_value, int max_value, unsigned short flags, const char *var_description)
{
    (void)var_name; (void)var_value; (void)min_value; (void)max_value; (void)flags; (void)var_description;
    g_zone_megs_cvar.integer = 8;
    return &g_zone_megs_cvar;
}
qboolean Cmd_AddCommand(const char *cmd_name, xcommand_t function) { (void)cmd_name; (void)function; return qtrue; }
qboolean FS_Initialized(void) { return qfalse; }
fileHandle_t FS_FOpenFileAppend(const char *filename) { (void)filename; return 0; }
int FS_Write(const void *buffer, int len, fileHandle_t f) { (void)buffer; (void)len; (void)f; return 0; }
qboolean FS_FCloseFile(fileHandle_t f) { (void)f; return qtrue; }
void *Hunk_AllocInternal(int size) { (void)size; return NULL; }

#include "../src/qcommon_mem.c"

static int expect_fatal(void (*fn)(void *), void *arg, const char *needle)
{
    g_last_err[0] = '\0';
    g_err_armed = 1;
    if (setjmp(g_err_jmp) == 0)
    {
        fn(arg);
        g_err_armed = 0;
        fprintf(stderr, "FAIL: expected Com_Error containing '%s', but succeeded\n", needle);
        return 0;
    }
    if (strstr(g_last_err, needle) == NULL)
    {
        fprintf(stderr, "FAIL: expected '%s' in '%s'\n", needle, g_last_err);
        return 0;
    }
    return 1;
}

static void call_z_free(void *p) { Z_Free(p); }
static void call_z_checkheap(void *p) { (void)p; Z_CheckHeap(); }

int main(void)
{
    Com_InitSmallZoneMemory();
    Com_InitZoneMemory();

    /* 1. Z_Malloc preserves zero-initialization contract */
    {
        byte *p = (byte *)Z_Malloc(37);
        CHECK(p != NULL);
        for (int i = 0; i < 37; i++)
            CHECK(p[i] == 0);
        Z_CheckHeap();

        /* 2. Z_Free poisons freed payload with 0xDD */
        Z_Free(p);
        for (int i = 0; i < 37; i++)
            CHECK(p[i] == ZONE_DEBUG_FREE_POISON);
    }

    /* 3. Z_TryMallocGarbage poisons uninitialized bytes with 0xCD */
    {
        char *g = Z_TryMallocGarbage(29, "test", 0);
        CHECK(g != NULL);
        for (int i = 0; i < 29; i++)
            CHECK((byte)g[i] == ZONE_DEBUG_GARBAGE_POISON);
        Z_CheckHeap();
        Z_Free(g - 164);
    }

    /* 4. Exact 1-byte buffer overrun past unaligned allocSize is caught by Z_CheckHeap and Z_Free */
    {
        byte *p = (byte *)Z_Malloc(13);
        p[13] = 0x42; /* 1 byte past allocSize */
        CHECK(expect_fatal(call_z_checkheap, NULL, "buffer overrun past allocSize 13"));
        CHECK(expect_fatal(call_z_free, p, "buffer overrun past allocSize 13"));
        /* Restore canary so subsequent heap checks stay clean */
        uint32_t ok = ZONE_DEBUG_END_CANARY;
        memcpy(p + 13, &ok, sizeof(ok));
        Z_Free(p);
    }

    /* 5. Front canary underrun is caught */
    {
        byte *p = (byte *)S_Malloc(19);
        p[-1] = 0x00; /* corrupts debugFrontCanary right before payload */
        CHECK(expect_fatal(call_z_checkheap, NULL, "front canary corrupted"));
        CHECK(expect_fatal(call_z_free, p, "front canary corrupted"));
        memblock_t *blk = (memblock_t *)(p - sizeof(memblock_t));
        blk->debugFrontCanary = ZONE_DEBUG_FRONT_CANARY;
        Z_Free(p);
    }

    /* 6. Double-free is caught */
    {
        byte *p = (byte *)Z_Malloc(24);
        Z_Free(p);
        CHECK(expect_fatal(call_z_free, p, "freed a freed pointer"));
    }

    Z_CheckHeap();
    printf("test_codol_debug_mem: ALL PASSED\n");
    return 0;
}
