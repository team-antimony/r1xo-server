/* QA player animation numbering. See codol_qa_anims.h.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_qa_anims.h"
#include "codol_animation_tables.h"
#include "q_shared.h"
#include "qcommon_io.h"
#include "cvar.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define ANIM_TOGGLE 0x400u
#define ANIM_INDEX 0x3ffu

static short map[CODOL_ANIM_RECORD_COUNT];
static unsigned mapped_count;   /* CODOL_AnimationCount the map was built for; 0 = not built */
static char qa_names[1024][64];
static unsigned qa_count;

void CODOL_QAResetPlayerAnims(void) { mapped_count = 0; }

static void build(void)
{
    const cvar_t *path = Cvar_FindVar("codol_qaAnimsPath");
    char line[256];
    unsigned i, j, matched = 0;
    FILE *f;
    memset(map, 0, sizeof(map));
    memset(qa_names, 0, sizeof(qa_names));
    qa_count = 0;
    mapped_count = CODOL_AnimationCount ? CODOL_AnimationCount : 1;
    if (!path || !path->string[0] || !(f = fopen(path->string, "rb"))) {
        Com_PrintWarning(CON_CHANNEL_SERVER, "QA anims: no codol_qaAnimsPath; player animations unmapped\n");
        return;
    }
    while (fgets(line, sizeof(line), f)) {
        char *tab, *end;
        long index = strtol(line, &tab, 10);
        if (*tab != '\t' || index < 0 || index >= 1024) continue;
        end = strpbrk(tab + 1, "\r\n");
        if (end) *end = 0;
        Q_strncpyz(qa_names[index], tab + 1, sizeof(qa_names[index]));
        if ((unsigned)index + 1 > qa_count) qa_count = (unsigned)index + 1;
    }
    fclose(f);
    for (i = 1; i < CODOL_AnimationCount && i < CODOL_ANIM_RECORD_COUNT; ++i) {
        const char *name = (const char *)&CODOL_AnimationRecords[0x60 * i];
        if (!name[0] || !Q_stricmp(name, "unused")) continue;
        for (j = 1; j < qa_count; ++j)
            if (!Q_stricmp(qa_names[j], name)) { map[i] = (short)j; ++matched; break; }
    }
    Com_Printf(CON_CHANNEL_SERVER, "QA anims: %u of %u server animations mapped to %u QA entries\n",
               matched, CODOL_AnimationCount, qa_count);
    /* An unmapped animation reaches QA as 0 (no animation): list them once. */
    for (i = 1; i < CODOL_AnimationCount && i < CODOL_ANIM_RECORD_COUNT; ++i) {
        const char *name = (const char *)&CODOL_AnimationRecords[0x60 * i];
        if (!map[i] && name[0] && Q_stricmp(name, "unused"))
            Com_Printf(CON_CHANNEL_SERVER, "QA anims: unmapped %u %s\n", i, name);
    }
}

unsigned CODOL_QAPlayerAnim(unsigned server_anim)
{
    unsigned index = server_anim & ANIM_INDEX;
    if (mapped_count != (CODOL_AnimationCount ? CODOL_AnimationCount : 1)) build();
    return (server_anim & ANIM_TOGGLE) | (index < CODOL_ANIM_RECORD_COUNT ? (unsigned)map[index] : 0u);
}

unsigned CODOL_QAPlayerAnimByName(const char *name)
{
    unsigned j;
    if (mapped_count != (CODOL_AnimationCount ? CODOL_AnimationCount : 1)) build();
    if (!name || !name[0]) return 0;
    for (j = 1; j < qa_count; ++j)
        if (!Q_stricmp(qa_names[j], name)) return j;
    return 0;
}
