/* SPDX-License-Identifier: AGPL-3.0-or-later */
/* Export xanims from mounted zones into an r1-mod bundle (R1XA v1) that the r1-mod client builds into XAnimParts.
 * Usage: codol_xanim_export <C1.exe or c1_keys.bin> <names.txt or name[,name...]> <out.bin> <zone.ff>...
 * Per clip: u16 name length + name; u32 size + the asset's serialized bytes as the zone holds them (88-byte header,
 * then name, bone indices, notifies, delta part, six data streams, indices: the order CODOL_LoadMountedXAnim walks);
 * u16 string count + (u16 length + text) for each bone name, then each notify name. Absent names are skipped. */
#include "codol_qa_weapon_native.h"
#include "codol_profile.h"
#include "codol_load_blocks.h"
#include "qcommon.h"
#include "zlib/zlib.h"
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
cvar_t *com_developer;
void QDECL Com_DPrintf(conChannel_t channel, const char *fmt, ...) { (void)channel; (void)fmt; }
void QDECL Com_PrintWarning(conChannel_t channel, const char *fmt, ...)
{ va_list ap; (void)channel; va_start(ap, fmt); vfprintf(stderr, fmt, ap); va_end(ap); }
int CODOL_EngineStringHandleIs(unsigned handle, const char *name) { (void)handle; (void)name; return 0; }
void CODOL_ReleaseEngineWeaponHideTags(codol_weapon_hide_tag_handles_t *owned) { if (owned) memset(owned, 0, sizeof(*owned)); }
int CODOL_RegisteredWeaponName(const codol_weapon_registry_t *r, unsigned i, const char **out) { (void)r; (void)i; (void)out; return 0; }
int CODOL_LoadEngineWeaponCore(const char *name, codol_native_weapon_core_t *out) { (void)name; (void)out; return -1; }
int CODOL_ProfileRecord(const uint8_t *p, size_t n, const codol_structured_schema_t *s, const codol_structured_definition_t **d,
    const uint8_t **r, size_t *c) { (void)p; (void)n; (void)s; (void)d; (void)r; (void)c; return 0; }
const uint8_t *CODOL_ClientStats(unsigned client) { (void)client; return NULL; }
const uint8_t *CODOL_ClientSecureProfile(unsigned client, uint64_t *uid) { (void)client; (void)uid; return NULL; }
int CODOL_LoadEnginePhysicsXModel(const char *name, const XModel **out) { (void)name; (void)out; return -1; }
int CODOL_LoadEngineWeaponCoreFromImage(const codol_weapon_source_image_t *i, codol_weapon_hide_tag_handles_t *t,
    codol_weapon_sound_bindings_t *s, codol_native_weapon_core_t *o) { (void)i; (void)t; (void)s; (void)o; return -1; }
int CODOL_RegisterWeaponKeys(codol_weapon_registry_t *r, unsigned w, const char *n, const char *a, const char *c,
    unsigned d, unsigned nc, int b) { (void)r; (void)w; (void)n; (void)a; (void)c; (void)d; (void)nc; (void)b; return 0; }
voidpf zcalloc(voidpf unused, unsigned n, unsigned size)
{ (void)unused; return size && n > SIZE_MAX / size ? NULL : calloc(n, size); }
void zcfree(voidpf unused, voidpf p) { (void)unused; free(p); }

static void put16(FILE *f, unsigned v) { fputc(v & 255, f); fputc(v >> 8 & 255, f); }
static void put32(FILE *f, unsigned v) { put16(f, v & 0xFFFF); put16(f, v >> 16); }
static void putstr(FILE *f, const char *s) { size_t n = s ? strlen(s) : 0; put16(f, (unsigned)n); if (n) fwrite(s, 1, n, f); }

static const char *sl(const codol_mounted_xanim_t *x, unsigned idx)
{
    return idx < x->script_string_count && x->script_strings[idx].text ? x->script_strings[idx].text : NULL;
}

static int export_one(FILE *f, const char *name)
{
    codol_mounted_xanim_t x;
    unsigned i, frames;
    int st = CODOL_LoadMountedXAnim(name, &x);
    if (st != 1) { fprintf(stderr, "%s: %s\n", name, st ? "invalid" : "absent"); return 0; }
    for (i = 0; i < x.bone_count; ++i)
        if (!sl(&x, (unsigned)(x.bone_indices[2 * i] | x.bone_indices[2 * i + 1] << 8))) { fprintf(stderr, "%s: bone %u unnamed\n", name, i); return 0; }
    for (i = 0; i < x.notify_count; ++i)
        if (!sl(&x, (unsigned)(x.notifies[8 * i] | x.notifies[8 * i + 1] << 8))) { fprintf(stderr, "%s: notify %u unnamed\n", name, i); return 0; }
    putstr(f, name);
    put32(f, (unsigned)x.asset.size);
    fwrite(x.asset.data, 1, x.asset.size, f);
    put16(f, x.bone_count + x.notify_count);
    for (i = 0; i < x.bone_count; ++i) putstr(f, sl(&x, (unsigned)(x.bone_indices[2 * i] | x.bone_indices[2 * i + 1] << 8)));
    for (i = 0; i < x.notify_count; ++i) putstr(f, sl(&x, (unsigned)(x.notifies[8 * i] | x.notifies[8 * i + 1] << 8)));
    frames = x.asset.data[14] | x.asset.data[15] << 8;
    printf("%s: %u bytes, %u frames, %u bones, %u notifies, delta %s\n", name, (unsigned)x.asset.size, frames,
           x.bone_count, x.notify_count, (x.tracks[0].header || x.tracks[1].header || x.tracks[2].header) ? "yes" : "no");
    return 1;
}

int main(int argc, char **argv)
{
    size_t failed = 0; unsigned asset = 0, count = 0; char *list = NULL, *name; FILE *f, *in; long count_at;
    char line[256];
    if (argc < 5) { fprintf(stderr, "usage: %s <keys> <names.txt|a,b> <out.bin> <zone.ff>...\n", argv[0]); return 2; }
    if (!CODOL_MountRuntimeArchives((const char *const *)argv + 4, (size_t)(argc - 4), argv[1], &failed, &asset)) {
        fprintf(stderr, "mount failed at %s (asset %u)\n", argv[4 + failed], asset); return 1;
    }
    f = fopen(argv[3], "wb");
    if (!f) { perror(argv[3]); return 1; }
    fwrite("R1XA", 1, 4, f); put32(f, 1); count_at = ftell(f); put32(f, 0);
    if ((in = fopen(argv[2], "r")) != NULL) {
        while (fgets(line, sizeof line, in)) {
            line[strcspn(line, "\r\n\t ")] = 0;
            if (line[0] && line[0] != '#') count += (unsigned)export_one(f, line);
        }
        fclose(in);
    } else {
        list = strdup(argv[2]);
        for (name = strtok(list, ","); name; name = strtok(NULL, ",")) count += (unsigned)export_one(f, name);
        free(list);
    }
    fseek(f, count_at, SEEK_SET); put32(f, count); fclose(f);
    printf("%u clip(s) written to %s\n", count, argv[3]);
    CODOL_UnmountArchives();
    return 0;
}
