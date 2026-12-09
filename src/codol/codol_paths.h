/* SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_PATHS_H
#define CODOL_PATHS_H

#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/* Returns the server root directory derived from the running executable path
 * (parent of bin/ when launched from <root>/bin/codoMP_319.exe and <root>/data
 * or <root>/scripts exists; otherwise the executable's own directory).
 * Never returns NULL (falls back to "."). */
const char *CODOL_ServerRoot(void);

/* Resolves the 3.19.26.22 retail client root directory in precedence order:
 *   1. explicit codol_319IipsPath cvar (if already set and non-empty)
 *   2. R1_GAME_DIR environment variable
 *   3. <server_root>/data/local.json ("GameDir")
 *   4. <server_root>/../r1xo.ini, <server_root>/../client/r1xo.ini,
 *      <server_root>/r1xo.ini (and legacy r1-mod.ini) game_dir / game_dir_319
 * Returns "" if no valid 3.19 client root is found. */
const char *CODOL_ResolveGameDir(void);

/* Path defaults for engine startup cvars when not explicitly passed on argv. */
const char *CODOL_DefaultBasePath(char *buf, size_t cap);
const char *CODOL_DefaultHomePath(char *buf, size_t cap);
const char *CODOL_DefaultIipsPath(void);
const char *CODOL_DefaultZonePath(char *buf, size_t cap);
const char *CODOL_DefaultUsermapsPath(char *buf, size_t cap);
const char *CODOL_DefaultClientExe(char *buf, size_t cap);
const char *CODOL_DefaultCachePath(char *buf, size_t cap);
const char *CODOL_DefaultModelCachePath(char *buf, size_t cap);
const char *CODOL_DefaultProfilePath(char *buf, size_t cap);
const char *CODOL_DefaultSecurityKeyPath(char *buf, size_t cap);
const char *CODOL_DefaultScriptSubdir(const char *rel, const char *fallback,
                                      char *buf, size_t cap);

#ifdef __cplusplus
}
#endif

#endif /* CODOL_PATHS_H */
