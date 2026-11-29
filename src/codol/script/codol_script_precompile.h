#ifndef CODOL_SCRIPT_PRECOMPILE_H
#define CODOL_SCRIPT_PRECOMPILE_H
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif
void CODOL_PrecompileScript(char *source, const char *filename);
/* how #insert reads a header: 1 with a malloc'd text (and its length), 0 not found, -1 unreadable */
void CODOL_SetScriptInsertReader(int (*reader)(const char *name, char **out, size_t *length));
#ifdef __cplusplus
}
#endif
#endif
