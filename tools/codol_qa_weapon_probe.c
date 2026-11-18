/* Offline check of the QA weapon path: mount QA fastfiles with the server's archive registry, then for each named
 * weapon run the QA mounted-weapon walker, the role-keyed views and the native core build (no engine models or
 * tags) and print what each engine slot receives.
 * Usage: codol_qa_weapon_probe <c1_keys.bin> <weapon[,weapon...]> <zone.ff>... */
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

/* No engine here, as in tests/test_codol_assets.c: the registry's engine hooks are stubbed. */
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

static const char *s(const char *v) { return v ? v : "-"; }

static int probe(const char *name)
{
    static codol_qa_mounted_weapon_t qa;
    static codol_qa_weapon_views_t views;
    static codol_native_weapon_core_t core;
    const XModel *models[11] = {0};
    codol_weapon_hide_tag_handles_t tags = {{0}};
    const struct WeaponDef *d = &core.definition;
    int status = CODOL_LoadMountedQAWeapon(name, &qa);
    unsigned i;
    if (status != 1) {
        printf("%s: walker %s at +%#x\n", name, status ? "rejected" : "absent", CODOL_MountedQAWeaponFailureOffset());
        return 0;
    }
    if (!CODOL_QAWeaponViews(&qa, &views)) { printf("%s: views rejected\n", name); return 0; }
    memset(&core, 0, sizeof(core));
    if (!CODOL_BuildNativeQAWeaponCore(&views, models, &tags, &core)) {
        printf("%s: core rejected (line %d, QA +%#x)\n", name, CODOL_NativeWeaponCoreFailureLine(),
               CODOL_QANativeWeaponFailureOffset());
        return 0;
    }
    printf("== %s  display %s  dependencies %u\n", name, s(d->szDisplayName), qa.count);
    printf("  models:");
    for (i = 1; i < 11; ++i) if (views.models[i].name) printf(" [%u]%s", i, views.models[i].name);
    printf("\n  anims (engine slot):");
    for (i = 0; i < 33; ++i) if (d->szXAnims[i] && *d->szXAnims[i]) printf(" %u=%s", i, d->szXAnims[i]);
    printf("\n  flash %s / %s  brass %s %s %s %s\n", s(views.effects.names[0]), s(views.effects.names[1]),
           s(views.visuals.entries[0].name), s(views.visuals.entries[1].name), s(views.visuals.entries[2].name),
           s(views.visuals.entries[3].name));
    printf("  ammo %s clip %s  alt %s  partner %s  hints %s / %s  scriptmods %s\n", s(d->szAmmoName),
           s(d->szClipName), s(d->szAltWeaponName), s(core.partner_weapon_name), s(d->szUseHintString),
           s(d->dropHintString), s(core.script_mods));
    printf("  sounds:");
    for (i = 0; i < 12; ++i) printf(" %u=%s", i, s(views.sounds.names[i]));
    printf("\n  accuracy graphs %s (%d) / %s (%d)  hide tags %s %s\n", s(d->accuracyGraphName[0]),
           d->accuracyGraphKnotCount[0], s(d->accuracyGraphName[1]), d->accuracyGraphKnotCount[1],
           s(views.hide_tags.names[0]), s(views.hide_tags.names[1]));
    printf("  clip %d max %d shots %d fireTime %d curve %u pts %d@%g .. %d@%g\n", d->iClipSize, d->iMaxAmmo,
           d->shotCount, d->iFireTime, core.qa_damage_curve.count, core.qa_damage_curve.damage[0],
           core.qa_damage_curve.range[0], core.qa_damage_curve.damage[core.qa_damage_curve.count - 1],
           core.qa_damage_curve.range[core.qa_damage_curve.count - 1]);
    CODOL_FreeNativeWeaponCore(&core);
    return 1;
}

int main(int argc, char **argv)
{
    size_t failed = 0; unsigned asset = 0; char *list, *name; int bad = 0;
    if (argc < 4) { fprintf(stderr, "usage: %s <c1_keys.bin> <weapon[,weapon...]> <zone.ff>...\n", argv[0]); return 2; }
    /* The runtime mount replays and prepares each zone, as the server does. */
    if (!CODOL_MountRuntimeArchives((const char *const *)argv + 3, (size_t)(argc - 3), argv[1], &failed, &asset)) {
        codol_zone_t z; codol_asset_t a; unsigned k, types[64] = {0};
        fprintf(stderr, "mount failed at %s (asset %u)\n", argv[3 + failed], asset);
        memset(&z, 0, sizeof(z));
        if (CODOL_OpenFastFile(&z, argv[3 + failed], argv[1])) {
            if (CODOL_ZoneAsset(&z, asset, &a)) fprintf(stderr, "  asset %u: type %u, %u bytes\n", asset, a.type, (unsigned)a.size);
            for (k = 0; k < asset && k < z.asset_count; ++k) if (CODOL_ZoneAsset(&z, k, &a) && a.type < 64) types[a.type]++;
            fprintf(stderr, "  replayed before it:");
            for (k = 0; k < 64; ++k) if (types[k]) fprintf(stderr, " %u:%u", k, types[k]);
            fprintf(stderr, "\n");
        }
        return 1;
    }
    list = strdup(argv[2]);
    for (name = strtok(list, ","); name; name = strtok(NULL, ",")) if (!probe(name)) ++bad;
    free(list);
    CODOL_UnmountArchives();
    return bad != 0;
}
