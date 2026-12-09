/* SPDX-License-Identifier: AGPL-3.0-or-later
 * Batch 1 GSC VM modding extensions (IW4x / Plutonium compatibility surface):
 *   - onPlayerSay( <callback> )
 *   - printConsole( <arg>, ... )
 *   - player getIP()
 *   - player setName( <name> ), player resetName()
 *   - player setClanTag( <tag> )
 *   - int64Op( <a>, <op>, <b> ), int64ToInt( <a> ), int64IsInt( <a> )
 *   - castFloat( <val> ), strtol( <str> [, <base>] ), getChar( <str>, <index> )
 */
#ifndef CODOL_SCRIPT_EXTENSIONS_H
#define CODOL_SCRIPT_EXTENSIONS_H

#include <stddef.h>
#include "scr_vm.h"

#ifdef __cplusplus
extern "C" {
#endif

struct gentity_s;

extern volatile int g_codol_capture_return_active;
void CODOL_ScrOnRemoveRefReturn(int type, int raw_int, unsigned int raw_str);

void CODOL_ScriptExtensionsClear(void);

/* Returns 1 to allow the chat line (possibly rewritten in textbuf), 0 to suppress it. */
int CODOL_ScriptOnPlayerSay(struct gentity_s *ent, int mode, char *textbuf, size_t textbuf_size);

void GScr_GetFunction(void);
void CODOL_ScriptFunctionsSnapshot(void);
void CODOL_ScriptFunctionsClear(void);

void GScr_OnPlayerSay(void);
void GScr_PrintConsole(void);

void PlayerCmd_GetIP(scr_entref_t ref);
void PlayerCmd_SetName(scr_entref_t ref);
void PlayerCmd_ResetName(scr_entref_t ref);
void PlayerCmd_SetClanTag(scr_entref_t ref);

void GScr_Int64Op(void);
void GScr_Int64ToInt(void);
void GScr_Int64IsInt(void);
void GScr_CastFloat(void);
void GScr_Strtol(void);
void GScr_GetChar(void);

#ifdef __cplusplus
}
#endif

#endif /* CODOL_SCRIPT_EXTENSIONS_H */
