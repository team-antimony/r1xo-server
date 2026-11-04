/* Offline check of map collision: mount fastfiles with the server's archive registry, then decode the named map's
 * clipMap, world planes, map entities and dynamic entities as CODOL_InstallEngineClipMap does (no engine models),
 * and print what each stage produced.
 * Usage: codol_collision_probe <c1_keys.bin> <map> <zone.ff>... */
#include "codol_qa_weapon_native.h"
#include "codol_profile.h"
#include "codol_load_blocks.h"
#include "codol_collision.h"
#include "codol_dynents.h"
#include "codol_xmodel.h"
#include "codol_xmodel_native.h"
#include "codol_physics.h"
#include "codol_physics_native.h"
#include "codol_material_native.h"
#include "codol_asset_stream.h"
#include "codol_stream_model.h"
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

/* Every model resolves to a dummy, so static-model counts are reported without native XModels; each one also
 * runs the mounted geometry reader (bounds and collision surfaces). */
static XModel dummy_model;
static unsigned model_names, model_failures;
static void *any_model(void *context, const char *name)
{
    const codol_mounted_model_geometry_t *geometry;
    (void)context; ++model_names;
    if (CODOL_LoadMountedXModelGeometry(name, &geometry) != 1 && model_failures++ < 8)
        printf("  static model %s: geometry rejected\n", name);
    return &dummy_model;
}

/* Each reader of CODOL_ReadCollisionMapResolved on its own, against the zone of the last path, so a rejected map
 * names the stage that refused it. */
static void stages(const char *path, const char *keys, const char *name)
{
    codol_zone_t zone = {0};
    codol_asset_t collision, world;
    codol_collision_layout_t layout;
    codol_world_planes_t planes;
    codol_collision_map_t m = {0};
    int status;
    if (!CODOL_OpenFastFile(&zone, path, keys)) { printf("  stages: cannot open %s\n", path); return; }
    status = CODOL_FindZoneCollisionPair(&zone, name, &collision, &world);
    printf("  stages (%s, version %u): pair %d", path, zone.version, status);
    if (status != 1) {
        unsigned i;
        for (i = 0; i < zone.asset_count; ++i) {
            codol_asset_t a; const uint8_t *d;
            if (!CODOL_ZoneAsset(&zone, i, &a) || (a.type != 15 && a.type != 21 && a.type != 19) || a.size < 256) continue;
            d = a.data;
#define W(o) ((uint32_t)d[o] | (uint32_t)d[o+1] << 8 | (uint32_t)d[o+2] << 16 | (uint32_t)d[o+3] << 24)
            printf("\n    asset %u type %u size %zu: name %08x +4 %08x +8 %08x +12 %08x +0x38 %08x +72 %08x +152 %08x",
                   i, a.type, a.size, W(0), W(4), W(8), W(12), W(0x38), W(72), W(152));
#undef W
            if (a.type == 21) printf(" base %s planes %d", CODOL_WorldBaseName(&a) ? CODOL_WorldBaseName(&a) : "-",
                                     CODOL_ReadWorldPlanes(&a, &planes));
            if (a.type == 15) printf(" layout %d", CODOL_ReadCollisionLayout(&a, &layout));
        }
    }
    if (status == 1) {
        printf(" layout %d", CODOL_ReadCollisionLayout(&collision, &layout));
        printf(" planes %d", CODOL_ReadWorldPlanes(&world, &planes));
        printf(" static %d", CODOL_ReadCollisionStaticModels(&collision, NULL, NULL, &m.static_models));
        printf(" brushes %d", CODOL_ReadWorldBrushes(&collision, &world, &m.brushes));
        printf(" terrain %d", CODOL_ReadCollisionTerrain(&collision, &m.terrain));
        printf(" leaves %d", CODOL_ReadCollisionLeaves(&collision, &m.leaves));
        printf(" tree %d", CODOL_ReadCollisionBrushTree(&collision, &m.brush_tree));
        printf(" materials %d", CODOL_ReadCollisionMaterials(&collision, NULL, NULL, &m.materials));
        printf(" entities %d", layout.map_entities == SIZE_MAX ? 2 : CODOL_ReadCollisionMapEntities(&collision, &m.entities));
        CODOL_FreeCollisionMap(&m);
    }
    printf("\n");
    CODOL_CloseZone(&zone);
}

/* The mounted-model stages CODOL_LoadMountedCollisionXModel runs before it needs the engine. */
static void model_stages(const char *name)
{
    const codol_mounted_model_skeleton_t *skeleton = NULL;
    const codol_mounted_model_geometry_t *geometry = NULL;
    const codol_xmodel_materials_t *slots;
    codol_native_model_mesh_t mesh = {0};
    codol_mounted_model_material_t source;
    printf("  model %s: skeleton %d", name, CODOL_LoadMountedXModelSkeleton(name, &skeleton));
    if (skeleton) printf(" (%u bones)", skeleton->skeleton.bones);
    printf(" geometry %d", CODOL_LoadMountedXModelGeometry(name, &geometry));
    printf(" materials %d", CODOL_LoadMountedModelMaterials(name, &slots));
    printf(" mesh %d", CODOL_LoadNativeModelMesh(name, &mesh));
    /* each slot the mesh uses must build as an engine material */
    if (mesh.count) {
        unsigned i, built = 0, used = 0;
        for (i = 0; i < mesh.count; ++i) {
            codol_native_material_t native = {0};
            int found;
            ++used;
            memset(&source, 0, sizeof(source));
            found = CODOL_LoadMountedModelMaterialSource(name, mesh.material_indices[i], &source);
            if (found == 1 && CODOL_BuildNativeMaterial(&source, &native)) ++built;
            else {
                size_t extent = 0;
                int measured = source.asset.data ?
                    CODOL_AdvanceAssetStream(5, source.asset.version, source.asset.data, source.asset.size, &extent) : 0;
                printf(" [slot %u: source %d %s v%u measured %d extent %zu size %zu reference %08x inline %d]",
                       mesh.material_indices[i], found, source.name ? source.name : "?", source.asset.version, measured,
                       extent, source.asset.size, slots->materials[mesh.material_indices[i]].reference,
                       slots->materials[mesh.material_indices[i]].inline_asset.data != NULL);
            }
            CODOL_FreeNativeMaterial(&native);
        }
        printf(" mesh materials %u/%u", built, used);
    }
    printf(" material 0 %d", CODOL_LoadMountedModelMaterialSource(name, 0, &source));
    if (geometry && geometry->bounds.physics_preset_reference) {
        codol_mounted_model_physics_t preset = {0};
        codol_native_physics_preset_t native = {0};
        int status = CODOL_LoadMountedModelPhysics(name, 0, &preset);
        printf(" preset %d %s", status, status == 1 && preset.name ? preset.name : "-");
        if (status == 1) printf(" native %d", CODOL_BuildNativePhysicsPreset(&preset, &native));
        CODOL_FreeNativePhysicsPreset(&native);
    }
    if (geometry && geometry->bounds.physics_map_reference) {
        codol_mounted_model_physics_t physics = {0};
        const codol_physics_map_t *map;
        int status = CODOL_LoadMountedModelPhysics(name, 1, &physics);
        printf(" physics map %d %s", status, status == 1 && physics.name ? physics.name : "-");
        if (status == 1 && physics.name) {
            status = CODOL_LoadMountedPhysicsMap(physics.name, &map);
            printf(" read %d", status);
            if (status == 1) {
                codol_native_physics_map_t native = {0};
                printf(" native %d (%u geometries)", CODOL_BuildNativePhysicsMap(map, &native), map->count);
                CODOL_FreeNativePhysicsMap(&native);
            }
        }
    }
    printf("\n");
    CODOL_FreeNativeModelMesh(&mesh);
}

/* CODOL_PROBE_STREAMS=directory: streamed model surfaces (models/<name> in the game) are read from there */
static int probe_stream_model(void *context, const char *name, codol_stream_model_t *out)
{
    char path[1024];
    FILE *f;
    long size;
    uint8_t *data;
    int status;
    snprintf(path, sizeof(path), "%s/%s", (const char *)context, name);
    if (!(f = fopen(path, "rb"))) return 0;
    fseek(f, 0, SEEK_END); size = ftell(f); fseek(f, 0, SEEK_SET);
    if (size < 0 || !(data = malloc((size_t)size + 1)) || fread(data, 1, (size_t)size, f) != (size_t)size) {
        fclose(f); return -1;
    }
    fclose(f);
    status = CODOL_ReadStreamModel(data, (size_t)size, out) ? 1 : -1;
    free(data);
    return status;
}

int main(int argc, char **argv)
{
    if (getenv("CODOL_PROBE_STREAMS")) CODOL_SetStreamModelLoader(probe_stream_model, getenv("CODOL_PROBE_STREAMS"));
    codol_collision_map_t map = {0};
    codol_dynamic_entities_t dynamic = {0};
    size_t failed = 0; unsigned asset = 0; int status;
    if (argc < 4) { fprintf(stderr, "usage: %s <c1_keys.bin> <map> <zone.ff>...\n", argv[0]); return 2; }
    /* CODOL_PROBE_NAMES=type:header,...: the inline name after the header of every asset of those types, e.g.
     * 36:16 (QA rawfiles) or 5:104 (QA materials), without mounting */
    if (getenv("CODOL_PROBE_NAMES")) {
        int z;
        for (z = 3; z < argc; ++z) {
            codol_zone_t zone = {0};
            unsigned i;
            if (!CODOL_OpenFastFile(&zone, argv[z], argv[1])) { printf("  %s: cannot open\n", argv[z]); continue; }
            for (i = 0; i < zone.asset_count; ++i) {
                codol_asset_t a; const char *spec = getenv("CODOL_PROBE_NAMES");
                if (!CODOL_ZoneAsset(&zone, i, &a)) break;
                while (spec && *spec) {
                    unsigned type = (unsigned)strtoul(spec, (char **)&spec, 10), header = 0;
                    if (*spec == ':') header = (unsigned)strtoul(spec + 1, (char **)&spec, 10);
                    if (type == a.type && a.size > header && memchr(a.data + header, 0, a.size - header))
                        printf("  %s: asset %u type %u: %s\n", argv[z], i, a.type, (const char *)a.data + header);
                    if (*spec == ',') ++spec;
                }
            }
            CODOL_CloseZone(&zone);
        }
        return 0;
    }
    /* CODOL_PROBE_FIND=text: which zone and asset carry that text (an inline name), without mounting */
    if (getenv("CODOL_PROBE_FIND")) {
        const char *text = getenv("CODOL_PROBE_FIND");
        size_t length = strlen(text);
        int z;
        for (z = 3; z < argc; ++z) {
            codol_zone_t zone = {0};
            unsigned i;
            if (!CODOL_OpenFastFile(&zone, argv[z], argv[1])) { printf("  %s: cannot open\n", argv[z]); continue; }
            for (i = 0; i < zone.asset_count; ++i) {
                codol_asset_t a; size_t at;
                if (!CODOL_ZoneAsset(&zone, i, &a)) break;
                for (at = 0; at + length < a.size; ++at)
                    if (!memcmp(a.data + at, text, length) && !a.data[at + length]) {
                        size_t from = at;
                        while (from && a.data[from - 1] >= 0x20 && a.data[from - 1] < 0x7f) --from;
                        printf("  %s: asset %u type %u at +%zu: %s\n", argv[z], i, a.type, from,
                               (const char *)a.data + from);
                        break;
                    }
            }
            CODOL_CloseZone(&zone);
        }
        return 0;
    }
    /* CODOL_PROBE_ZTABLE=key: print the string table, without mounting, named by <map> or (its name being a
     * pooled reference) whose column 0 holds that key */
    if (getenv("CODOL_PROBE_ZTABLE")) {
        codol_zone_t zone = {0};
        const char *key = getenv("CODOL_PROBE_ZTABLE");
        unsigned i;
        if (!CODOL_OpenFastFile(&zone, argv[3], argv[1])) { printf("  cannot open\n"); return 1; }
        for (i = 0; i < zone.asset_count; ++i) {
            codol_asset_t a;
            codol_stringtable_t t;
            const char *name;
            size_t r, c;
            int match = 0;
            if (!CODOL_ZoneAsset(&zone, i, &a)) break;
            if (a.type != CODOL_ASSET_STRINGTABLE || a.size < 16) continue;
            name = CODOL_StringTableName(&a);
            if (name && strcasecmp(name, argv[2])) continue;
            memset(&t, 0, sizeof(t));
            if (!CODOL_ReadStringTable(&a, &t)) continue;
            match = name != NULL;
            for (r = 0; !match && r < t.rows; ++r)
                match = t.cells[r * t.columns].text && !strcmp(t.cells[r * t.columns].text, key);
            if (!match) { CODOL_FreeStringTable(&t); continue; }
            printf("  asset %u %s: %u rows x %u columns, %u unresolved\n", i, name ? name : "(pooled name)",
                   t.rows, t.columns, t.unresolved);
            for (r = 0; r < t.rows && r < 400; ++r) {
                printf("  %3u", (unsigned)r);
                for (c = 0; c < t.columns && c < 5; ++c) printf(" | %s", t.cells[r * t.columns + c].text ? t.cells[r * t.columns + c].text : "<ref>");
                printf("\n");
            }
            return 0;
        }
        printf("  %s: not found\n", argv[2]);
        return 1;
    }
    /* CODOL_PROBE_ASSET=index: print the printable strings of that asset of the first zone (no mount) */
    if (getenv("CODOL_PROBE_ASSET")) {
        codol_zone_t zone = {0};
        codol_asset_t a;
        unsigned want = (unsigned)strtoul(getenv("CODOL_PROBE_ASSET"), NULL, 0);
        size_t at, from = 0;
        if (!CODOL_OpenFastFile(&zone, argv[3], argv[1]) || !CODOL_ZoneAsset(&zone, want, &a)) { printf("  cannot read asset %u\n", want); return 1; }
        printf("  asset %u type %u size %zu\n", want, a.type, a.size);
        for (at = 0; at <= a.size; ++at) {
            int printable = at < a.size && a.data[at] >= 0x20 && a.data[at] < 0x7f;
            if (!printable) {
                if (at - from >= 3) printf("  +%zu %.*s\n", from, (int)(at - from), (const char *)a.data + from);
                from = at + 1;
            }
        }
        CODOL_CloseZone(&zone);
        return 0;
    }
    /* CODOL_PROBE_RAW=directory: write the rawfile named by <map> from the first zone that holds it inline, without
     * mounting (for zones the runtime mount cannot replay, such as QA's code_post_gfx_mp) */
    if (getenv("CODOL_PROBE_RAW")) {
        size_t length = strlen(argv[2]);
        int z;
        for (z = 3; z < argc; ++z) {
            codol_zone_t zone = {0};
            unsigned i;
            if (!CODOL_OpenFastFile(&zone, argv[z], argv[1])) { printf("  %s: cannot open\n", argv[z]); continue; }
            for (i = 0; i < zone.asset_count; ++i) {
                codol_asset_t a;
                uint8_t *bytes; size_t size;
                char path[1024]; const char *leaf = strrchr(argv[2], '/');
                FILE *f;
                if (!CODOL_ZoneAsset(&zone, i, &a)) break;
                if (a.type != CODOL_ASSET_RAWFILE || a.size < 16 + length ||
                    memcmp(CODOL_RawFileName(&a) ? CODOL_RawFileName(&a) : "", argv[2], length + 1)) continue;
                if (!CODOL_ReadRawFile(&a, &bytes, &size)) { printf("  %s: asset %u unreadable\n", argv[z], i); break; }
                snprintf(path, sizeof(path), "%s/%s", getenv("CODOL_PROBE_RAW"), leaf ? leaf + 1 : argv[2]);
                f = fopen(path, "wb");
                if (f) { fwrite(bytes, 1, size, f); fclose(f); }
                printf("  %s: asset %u, %zu bytes -> %s\n", argv[z], i, size, path);
                free(bytes); CODOL_CloseZone(&zone); return 0;
            }
            CODOL_CloseZone(&zone);
        }
        printf("  %s: not found\n", argv[2]);
        return 1;
    }
    /* The runtime mount replays and prepares each zone, as the server does. */
    if (!CODOL_MountRuntimeArchives((const char *const *)argv + 3, (size_t)(argc - 3), argv[1], &failed, &asset)) {
        fprintf(stderr, "mount failed at %s (asset %u)\n", argv[3 + failed], asset); return 1;
    }
    /* CODOL_PROBE_TABLE=version: print the string table named by <map> from the mounted zones
     * (version 0: the first archive that has it, as the server's lookup; else that zone version only) */
    if (getenv("CODOL_PROBE_TABLE")) {
        const codol_engine_table_t *t = NULL;
        uint32_t version = (uint32_t)strtoul(getenv("CODOL_PROBE_TABLE"), NULL, 0);
        int r, c;
        status = version ? CODOL_LoadEngineStringTableFromVersion(argv[2], version, &t)
                         : CODOL_LoadEngineStringTable(argv[2], &t);
        if (status != 1 || !t) { printf("  %s: not found (%d)\n", argv[2], status); CODOL_UnmountArchives(); return 1; }
        printf("  %s: %d rows x %d columns\n", argv[2], t->rowCount, t->columnCount);
        for (r = 0; r < t->rowCount; ++r) {
            printf("  %3d", r);
            for (c = 0; c < t->columnCount && c < 6; ++c) {
                const char *v = t->values[(size_t)r * t->columnCount + c];
                printf(" | %s", v ? v : "<null>");
            }
            printf("\n");
        }
        CODOL_UnmountArchives();
        return 0;
    }
    /* CODOL_PROBE_DUMP=directory: write the rawfile named by <map> (e.g. maps/mp/mp_dr_box_fx.gsc) there, by
     * its base name, and stop */
    if (getenv("CODOL_PROBE_DUMP")) {
        const codol_engine_rawfile_t *raw = NULL;
        const char *base = strrchr(argv[2], '/');
        char path[1024];
        FILE *f;
        status = CODOL_LoadEngineRawFile(argv[2], &raw);
        snprintf(path, sizeof(path), "%s/%s", getenv("CODOL_PROBE_DUMP"), base ? base + 1 : argv[2]);
        if (status != 1 || !raw || !raw->buffer || raw->len < 0 || !(f = fopen(path, "wb"))) {
            printf("  %s: not dumped (%d)\n", argv[2], status); CODOL_UnmountArchives(); return 1;
        }
        fwrite(raw->buffer, 1, (size_t)raw->len, f); fclose(f);
        printf("  %s: %d bytes -> %s\n", argv[2], raw->len, path);
        CODOL_UnmountArchives();
        return 0;
    }
    status = CODOL_LoadMountedCollisionModels(argv[2], any_model, NULL, &map);
    printf("%s: collision %d", argv[2], status);
    if (status == 1) {
        printf(" checksum %08x\n", map.checksum);
        printf("  planes %u sides %u edges %u brushes %u nodes %u\n", map.brushes.plane_count, map.brushes.side_count,
               map.brushes.edge_count, map.brushes.brush_count, map.brushes.node_count);
        printf("  leaves %u submodels %u leaf surfaces %u brush nodes %u leaf brushes %u\n", map.leaves.leaf_count,
               map.leaves.submodel_count, map.leaves.surface_count, map.brush_tree.node_count, map.brush_tree.index_count);
        printf("  terrain verts %u tris %u partitions %u aabbs %u borders %u\n", map.terrain.vertex_count,
               map.terrain.triangle_count, map.terrain.partition_count, map.terrain.aabb_count, map.terrain.border_count);
        printf("  materials %u (unresolved %u) static models %u (unresolved %u)\n", map.materials.count,
               map.materials.unresolved, map.static_models.count, map.static_models.unresolved);
        printf("  entities text %u bytes, trigger models %u\n", (unsigned)map.entities.text_size, map.entities.model_count);
        if (map.materials.count) printf("  first material %s\n", map.materials.materials[0].material);
        printf("  static model geometry: %u resolved, %u rejected\n", model_names, model_failures);
    } else printf("\n");
    status = CODOL_LoadMountedDynamicEntities(argv[2], &dynamic);
    printf("  dynamic entities %d: %u + %u\n", status, dynamic.count[0], dynamic.count[1]);
    if (status == 1) {
        unsigned category, i, types[8] = {0};
        for (category = 0; category < 2; ++category)
            for (i = 0; i < dynamic.count[category]; ++i) ++types[dynamic.entities[category][i].type < 7 ? dynamic.entities[category][i].type : 7];
        printf("  dynamic types:");
        for (i = 0; i < 8; ++i) if (types[i]) printf(" %u=%u", i, types[i]);
        printf("\n");
    }
    /* each dynamic entity's model (4), effect (30) and preset (0) dependency, as CODOL_BuildEngineClipMap asks */
    if (status == 1) {
        static const unsigned types[3] = {4, 30, 0};
        unsigned category, i, k, bad = 0;
        for (category = 0; category < 2; ++category)
            for (i = 0; i < dynamic.count[category]; ++i) {
                const codol_dynamic_entity_t *e = dynamic.entities[category] + i;
                uint32_t refs[3] = {e->model_reference, e->effect_reference, e->preset_reference};
                for (k = 0; k < 3; ++k) {
                    codol_dynamic_dependency_t dependency = {0};
                    int found;
                    if (!refs[k]) continue;
                    found = CODOL_LoadMountedDynamicDependency(argv[2], category, i, types[k], &dependency);
                    if (found != 1 && bad++ < 10)
                        printf("  dynamic %u/%u type %u reference %08x: %d %s\n", category, i, types[k], refs[k], found,
                               dependency.name ? dependency.name : "-");
                }
            }
        printf("  dynamic dependencies unresolved: %u\n", bad);
    }
    CODOL_FreeDynamicEntities(&dynamic);
    CODOL_FreeCollisionMap(&map);
    stages(argv[argc - 1], argv[1], argv[2]);
    /* CODOL_PROBE_MATERIALS=n: the MaterialInfo-like bytes of the first n material assets of the last zone */
    if (getenv("CODOL_PROBE_MATERIALS")) {
        codol_zone_t zone = {0}; unsigned i, shown = 0, limit = (unsigned)atoi(getenv("CODOL_PROBE_MATERIALS"));
        if (CODOL_OpenFastFile(&zone, argv[argc - 1], argv[1])) {
            for (i = 0; i < zone.asset_count && shown < limit; ++i) {
                codol_asset_t m; unsigned j;
                if (!CODOL_ZoneAsset(&zone, i, &m) || m.type != 5 || m.size < 40) continue;
                printf("  material %u:", i);
                for (j = 0; j < 40; ++j) printf("%s%02x", j % 4 ? "" : " ", m.data[j]);
                printf("\n"); ++shown;
            }
            CODOL_CloseZone(&zone);
        }
    }
    /* CODOL_PROBE_MODELS=a,b: the mounted-model stages for each named model */
    if (getenv("CODOL_PROBE_MODELS")) {
        char *models = strdup(getenv("CODOL_PROBE_MODELS")), *model;
        for (model = strtok(models, ","); model; model = strtok(NULL, ",")) model_stages(model);
        free(models);
    }
    CODOL_UnmountArchives();
    return 0;
}
