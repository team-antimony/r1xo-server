/* CoD Online 3.19.26.22 player animation numbering. See codol_319_anims.h.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_319_anims.h"
#include "codol_animation_tables.h"
#include "v461_tables.h"
#include "q_shared.h"
#include "qcommon_io.h"
#include "cvar.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define ANIM_TOGGLE 0x400u
#define ANIM_INDEX 0x3ffu

static short map[CODOL_ANIM_RECORD_COUNT];
static unsigned mapped_count;           /* CODOL_AnimationCount the map was built for; 0 = not built */
static char loaded_path[260];
static char names319[1024][64];
static unsigned count319;

void CODOL_319ResetPlayerAnims(void) { mapped_count = 0; }

static int loaded_native;

static void build(void)
{
    const cvar_t *path = Cvar_FindVar("codol_319AnimsPath");
    char line[256];
    unsigned i, j, matched = 0;
    FILE *f;
    memset(map, 0, sizeof(map));
    memset(names319, 0, sizeof(names319));
    count319 = 0;
    loaded_native = 0;
    mapped_count = CODOL_AnimationCount ? CODOL_AnimationCount : 1;
    if (V461_TablesIsLoaded() || V461_TablesBuild()) {
        unsigned n = V461_TablesPlayerAnimCount();
        for (i = 0; i < n && i < 1024; ++i) {
            const char *nm = V461_TablesPlayerAnimName(i);
            if (nm)
                Q_strncpyz(names319[i], nm, sizeof(names319[i]));
        }
        count319 = n <= 1024 ? n : 1024;
        loaded_native = 1;
        loaded_path[0] = 0;
    } else {
        Q_strncpyz(loaded_path, path ? path->string : "", sizeof(loaded_path));
        if (!loaded_path[0] || !(f = fopen(loaded_path, "rb"))) {
            Com_PrintWarning(CON_CHANNEL_SERVER, "3.19 anims: no codol_319AnimsPath and no v461 zones; "
                             "player legs / torso animations are not sent\n");
            return;
        }
        while (fgets(line, sizeof(line), f)) {
            char *tab, *end;
            long index = strtol(line, &tab, 10);
            if (*tab != '\t' || index < 0 || index >= 1024) continue;
            end = strpbrk(tab + 1, "\r\n");
            if (end) *end = 0;
            Q_strncpyz(names319[index], tab + 1, sizeof(names319[index]));
            if ((unsigned)index + 1 > count319) count319 = (unsigned)index + 1;
        }
        fclose(f);
    }
    for (i = 1; i < CODOL_AnimationCount && i < CODOL_ANIM_RECORD_COUNT; ++i) {
        const char *name = (const char *)&CODOL_AnimationRecords[0x60 * i];
        if (!name[0] || !Q_stricmp(name, "unused")) continue;
        for (j = 1; j < count319; ++j)
            if (!Q_stricmp(names319[j], name)) { map[i] = (short)j; ++matched; break; }
    }
    Com_Printf(CON_CHANNEL_SERVER, "3.19 anims: %u of %u server animations mapped to %u 3.19 entries\n",
               matched, CODOL_AnimationCount, count319);
    for (i = 1; i < CODOL_AnimationCount && i < CODOL_ANIM_RECORD_COUNT; ++i) {
        const char *name = (const char *)&CODOL_AnimationRecords[0x60 * i];
        if (!map[i] && name[0] && Q_stricmp(name, "unused"))
            Com_DPrintf(CON_CHANNEL_SERVER, "3.19 anims: unmapped %u %s\n", i, name);
    }
}

static void ensure(void)
{
    const cvar_t *path = Cvar_FindVar("codol_319AnimsPath");
    if (mapped_count != (CODOL_AnimationCount ? CODOL_AnimationCount : 1) ||
        (!loaded_native && strcmp(loaded_path, path ? path->string : "")))
        build();
}

unsigned CODOL_319PlayerAnim(unsigned server_anim)
{
    unsigned index = server_anim & ANIM_INDEX;
    ensure();
    return (server_anim & ANIM_TOGGLE) | (index < CODOL_ANIM_RECORD_COUNT ? (unsigned)map[index] : 0u);
}

unsigned CODOL_319PlayerAnimByName(const char *name)
{
    unsigned j;
    ensure();
    if (!name || !name[0]) return 0;
    for (j = 1; j < count319; ++j)
        if (!Q_stricmp(names319[j], name)) return j;
    return 0;
}
