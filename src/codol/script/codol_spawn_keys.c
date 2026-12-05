/* CoDOL map spawn keys the retained IW3 ent_fields table drops.
 *
 * G_ParseEntityField only knows the eleven IW3 ent_fields; every other map key
 * ("modelscale", "role", "script_noteworthy", ...) reaches
 * G_SetEntityScriptVariableInternal, which resolves the field through
 * Scr_FindField and stores a dynamic script variable. The server never loads
 * radiant/keys.txt, so without the field definitions registered by
 * CODOL_AddSpawnFieldDefinitions (cscr_variable.cpp) those keys were rejected.
 *
 * modelscale additionally feeds the entityState +0x54 draw scale; the key is
 * parsed before or after "model", so the table is read per snapshot and the
 * order does not matter.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_script_model_scale.h"
#include "q_shared.h"
#include "server.h"
#include <stdlib.h>

void CODOL_NoteSpawnKey(int entnum, const char *key, const char *value) {
  if (!key || !value)
    return;
  if (!Q_stricmp(key, "modelscale"))
    CODOL_EntityModelScaleSet(entnum, (float)atof(value));
}
