/* SPDX-License-Identifier: AGPL-3.0-or-later
 * Sandboxed GSC file I/O and key-value storage (IW4x / Plutonium surface):
 *   - fileRead( <path> ), fileWrite( <path>, <data> [, <append>] )
 *   - fileExists( <path> ), fileRemove( <path> )
 *   - storageSet( <key>, <value> ), storageGet( <key> ), storageHas( <key> )
 *   - storageRemove( <key> ), storageDump( [<name>] ), storageLoad( [<name>] )
 */
#ifndef CODOL_SCRIPT_STORAGE_H
#define CODOL_SCRIPT_STORAGE_H

#ifdef __cplusplus
extern "C" {
#endif

void CODOL_RegisterScriptStorageBuiltins(void);

#ifdef __cplusplus
}
#endif

#endif /* CODOL_SCRIPT_STORAGE_H */
