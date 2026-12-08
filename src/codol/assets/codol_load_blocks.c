/* C1 Push/PopStreamPos 0x4cee10/0x4cee70, InsertPointer 0x4ceec0.
 * Block 0 rewinds on pop; block 2 loader branches zero-fill runtime memory. */
#include "codol_load_blocks.h"
#include <stdlib.h>
#include <string.h>

#define QA_ZONE(s) CODOL_QA_LAYOUT((s)->version)
#define R319_ZONE(s) CODOL_319_LAYOUT((s)->version)
#define WORLD_SHIFT(s) (R319_ZONE(s) ? 4u : 0u)
#define WORLD_LATE(s) (QA_ZONE(s) ? 980u + WORLD_SHIFT(s) : 0u)
#define QA_MENU_SHIFT(s) (QA_ZONE(s) ? 4u : 0u)

static uint32_t read32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}
static unsigned read16(const uint8_t *p) { return p[0] | ((unsigned)p[1] << 8); }
static uint32_t block_three_reference(const codol_load_blocks_t *s) {
    return 0x30000001u + (uint32_t)((s->position[3] + 3) & ~(size_t)3);
}

void CODOL_FreeLoadBlocks(codol_load_blocks_t *s) {
    unsigned i;
    if (!s) return;
    for (i = 0; i < 8; ++i) free(s->data[i]);
    free(s->asset_aliases);
    free(s->dynamic_records);
    free(s->sound_records);
    free(s->glass_records);
    memset(s, 0, sizeof(*s));
}

int CODOL_InitLoadBlocks(codol_load_blocks_t *out, const uint8_t *source, size_t size,
                         const uint32_t capacities[8], unsigned active) {
    codol_load_blocks_t s = {0};
    size_t total = 0;
    unsigned i;
    if (!out || !capacities || (!source && size) || size > CODOL_ASSET_LIMIT || active >= 8) return 0;
    for (i = 0; i < 8; ++i) {
        if (capacities[i] > 0x10000000u || capacities[i] > CODOL_ASSET_LIMIT - total) return 0;
        total += capacities[i];
    }
    for (i = 0; i < 8; ++i) {
        s.capacity[i] = capacities[i];
        if (capacities[i] && !(s.data[i] = calloc(capacities[i], 1))) { CODOL_FreeLoadBlocks(&s); return 0; }
    }
    s.source = source; s.source_size = size; s.active = active;
    *out = s;
    return 1;
}

int CODOL_PushLoadBlock(codol_load_blocks_t *s, unsigned block) {
    if (!s || block >= 8 || s->active >= 8 || s->depth >= CODOL_LOAD_STACK) return 0;
    s->stack[s->depth].block = s->active;
    s->stack[s->depth].entered = s->position[block];
    ++s->depth; s->active = block;
    return 1;
}

int CODOL_PopLoadBlock(codol_load_blocks_t *s) {
    if (!s || !s->depth || s->depth > CODOL_LOAD_STACK || s->active >= 8) return 0;
    --s->depth;
    if (!s->active) s->position[0] = s->stack[s->depth].entered;
    s->active = s->stack[s->depth].block;
    return 1;
}

static int reserve(codol_load_blocks_t *s, unsigned block, size_t length, unsigned alignment,
                   int read, int apply, uint32_t *reference) {
    size_t p;
    if (!s || !reference || block >= 8 || !alignment || alignment > 128 || (alignment & (alignment - 1))) return 0;
    if (s->position[block] > s->capacity[block] || s->capacity[block] > 0x10000000u) return 0;
    p = (s->position[block] + alignment - 1) & ~(size_t)(alignment - 1);
    if (p >= 0x10000000u || p > s->capacity[block] || length > s->capacity[block] - p ||
        (length && !s->data[block])) return 0;
    if (read && block != 2 && (s->source_position > s->source_size ||
        length > s->source_size - s->source_position || (length && !s->source))) return 0;
    if (length && apply) {
        if (read && block != 2) memcpy(s->data[block] + p, s->source + s->source_position, length);
        else memset(s->data[block] + p, 0, length);
    }
    if (read && block != 2) s->source_position += length;
    s->position[block] = p + length;
    if (s->written[block] < p + length) s->written[block] = p + length;
    *reference = ((uint32_t)block << 28) + (uint32_t)p + 1;
    return 1;
}

int CODOL_ReadLoadBlock(codol_load_blocks_t *s, size_t length, unsigned alignment, uint32_t *reference) {
    return s && reserve(s, s->active, length, alignment, 1, 1, reference);
}
int CODOL_InsertLoadPointer(codol_load_blocks_t *s, uint32_t *reference) {
    return reserve(s, 3, 4, 4, 0, 1, reference);
}
void CODOL_LoadBlockViews(const codol_load_blocks_t *s, codol_model_block_t views[8]) {
    unsigned i;
    if (!s || !views) return;
    for (i = 0; i < 8; ++i) views[i] = (codol_model_block_t){s->data[i], s->written[i]};
}

/* Sticky-error block/stream reader. Every operation no-ops once failed is set,
 * letting asset loaders read sequential fields without per-field error branches. */
typedef struct {
    codol_load_blocks_t *s;
    int apply;
    int failed;
} codol_block_reader_t;

typedef void (*br_loader_fn)(codol_block_reader_t *, uint32_t *);
typedef struct { br_loader_fn fn; int8_t alias_type; } br_loader_t;

enum {
    AT_PRESET = 0, AT_PHYS_MAP = 1, AT_ANIM = 2, AT_SURFACES = 3, AT_MODEL = 4, AT_MATERIAL = 5,
    AT_SHADER = 6, AT_DECL = 8, AT_TECHSET = 9, AT_IMAGE = 10, AT_SOUND_ALIAS = 11,
    AT_SOUND_CURVE = 12, AT_LOADED_SOUND = 13, AT_COLLISION = 14, AT_MAPENTS = 19,
    AT_MENU = 26, AT_WEAPON = 28, AT_EFFECT = 30, AT_TRACER = 40, AT_ADDON_ENTS = 42
};

static const br_loader_t ZONE_LOADERS[45];

static void br_require(codol_block_reader_t *r, int ok) { if (!ok) r->failed = 1; }
static void br_push(codol_block_reader_t *r, unsigned block) {
    if (!r->failed && !CODOL_PushLoadBlock(r->s, block)) r->failed = 1;
}
static void br_pop(codol_block_reader_t *r) {
    if (!r->failed && !CODOL_PopLoadBlock(r->s)) r->failed = 1;
}
static uint32_t br_reserve(codol_block_reader_t *r, unsigned block, size_t len, unsigned align, int read) {
    uint32_t ref = 0;
    if (!r->failed && !reserve(r->s, block, len, align, read, r->apply, &ref)) r->failed = 1;
    return ref;
}

static const uint8_t *br_enter(codol_block_reader_t *r, size_t header_size, uint32_t *reference) {
    size_t pos;
    uint32_t ref = 0;
    if (r->failed) return NULL;
    pos = r->s->source_position;
    if (!reserve(r->s, 0, header_size, 4, 1, r->apply, &ref) || !CODOL_PushLoadBlock(r->s, 3)) {
        r->failed = 1; return NULL;
    }
    *reference = ref;
    return r->s->source + pos;
}

static const uint8_t *br_bytes(codol_block_reader_t *r, uint32_t count, unsigned stride, unsigned align) {
    codol_load_blocks_t *s = r->s;
    size_t pos;
    uint32_t ignored;
    if (r->failed) return NULL;
    pos = s->source_position;
    if (pos > s->source_size || count > (s->source_size - pos) / stride ||
        !reserve(s, s->active, (size_t)count * stride, align, 1, r->apply, &ignored)) {
        r->failed = 1; return NULL;
    }
    return s->source + pos;
}

static const uint8_t *br_opt_bytes(codol_block_reader_t *r, uint32_t cond, uint32_t count,
                                   unsigned stride, unsigned align) {
    return cond ? br_bytes(r, count, stride, align) : NULL;
}
static const uint8_t *br_inline_bytes(codol_block_reader_t *r, uint32_t ref, uint32_t count,
                                      unsigned stride, unsigned align) {
    return ref == UINT32_MAX ? br_bytes(r, count, stride, align) : NULL;
}
static const uint8_t *br_opt_checked(codol_block_reader_t *r, uint32_t cond, uint32_t count,
                                     unsigned stride, unsigned align) {
    if (r->failed || !cond) return NULL;
    if (count > INT32_MAX) { r->failed = 1; return NULL; }
    return br_bytes(r, count, stride, align);
}

static void br_string(codol_block_reader_t *r) {
    codol_load_blocks_t *s = r->s;
    const uint8_t *end;
    uint32_t ignored;
    if (r->failed) return;
    if (s->source_position >= s->source_size ||
        !(end = memchr(s->source + s->source_position, 0, s->source_size - s->source_position)) ||
        !reserve(s, s->active, (size_t)(end - (s->source + s->source_position)) + 1, 1, 1, r->apply, &ignored))
        r->failed = 1;
}
static void br_opt_string(codol_block_reader_t *r, uint32_t ref) { if (ref == UINT32_MAX) br_string(r); }

static void br_zero(codol_block_reader_t *r, uint32_t ref, uint64_t count, unsigned stride, unsigned align) {
    uint32_t ignored;
    if (r->failed) return;
    br_push(r, 2);
    if (!r->failed && ref && (count > SIZE_MAX / stride ||
        !reserve(r->s, 2, (size_t)count * stride, align, 1, r->apply, &ignored)))
        r->failed = 1;
    br_pop(r);
}

static void br_append(codol_block_reader_t *r, void *buf, size_t *count, size_t cap,
                      const void *elem, size_t elem_size) {
    if (r->failed || !r->s->collect_asset_aliases) return;
    if (r->apply) {
        if (*count >= cap) { r->failed = 1; return; }
        memcpy((uint8_t *)buf + (*count) * elem_size, elem, elem_size);
    }
    ++(*count);
}

static void br_record_asset(codol_block_reader_t *r, unsigned type, uint32_t ref, size_t start) {
    codol_asset_alias_t rec = {ref, {type, r->s->source + start, r->s->source_position - start, r->s->version}};
    br_append(r, r->s->asset_aliases, &r->s->asset_alias_count, r->s->asset_alias_capacity, &rec, sizeof(rec));
}
/* Reconstructed loaded sounds live in the rewound scratch block; record the serialized span of
 * every alias array and sound file next to its block 3 address for archive-lifetime replay. */
static void br_record_sound_span(codol_block_reader_t *r, uint32_t ref, size_t start, uint32_t count) {
    codol_sound_span_t rec = {r->s->source + start, ref, (uint32_t)(r->s->source_position - start), count};
    br_append(r, r->s->sound_records, &r->s->sound_record_count, r->s->sound_record_capacity, &rec, sizeof(rec));
}
static void br_record_glass_span(codol_block_reader_t *r, codol_glass_span_t span) {
    br_append(r, r->s->glass_records, &r->s->glass_record_count, r->s->glass_record_capacity, &span, sizeof(span));
}
static void br_record_dynamic(codol_block_reader_t *r, codol_dynamic_records_t rec) {
    br_append(r, r->s->dynamic_records, &r->s->dynamic_record_count, r->s->dynamic_record_capacity, &rec, sizeof(rec));
}

/* field is the block 3 address of the word holding the reference, or 0 for temporary memory.
 * C1 only emits -2 for temporary holders; a block 3 holder is itself the target of later
 * deduplicated pointers (DB_ConvertOffsetToAlias), so inline (-1) assets catalogue at field. */
static void br_field_loader_ref(codol_block_reader_t *r, uint32_t ref, uint32_t field, br_loader_t loader) {
    uint32_t ignored, alias = (ref == UINT32_MAX) ? field : 0;
    size_t start;
    if (r->failed) return;
    start = r->s->source_position;
    br_push(r, 0);
    if (!r->failed && ref >= UINT32_MAX - 1) {
        if (ref == UINT32_MAX - 1) alias = br_reserve(r, 3, 4, 4, 0);
        loader.fn(r, &ignored);
        if (loader.alias_type >= 0) br_record_asset(r, (unsigned)loader.alias_type, alias, start);
    }
    br_pop(r);
}
static void br_field_asset_ref(codol_block_reader_t *r, uint32_t ref, uint32_t field, unsigned type) {
    br_field_loader_ref(r, ref, field, ZONE_LOADERS[type]);
}
static void br_asset_ref(codol_block_reader_t *r, uint32_t ref, unsigned type) {
    br_field_loader_ref(r, ref, 0, ZONE_LOADERS[type]);
}
static void br_slotted_asset_ref(codol_block_reader_t *r, uint32_t ref, uint32_t slot, unsigned type) {
    size_t start;
    if (r->failed) return;
    start = r->s->source_position;
    br_asset_ref(r, ref, type);
    if (ref >= UINT32_MAX - 1) br_record_asset(r, type, slot, start);
}

/* Shared array helpers: read an optional array of records and replay one field per element. */
static void br_array_strings(codol_block_reader_t *r, uint32_t cond, uint32_t count,
                             unsigned stride, unsigned str_off, int checked) {
    const uint8_t *recs = checked ? br_opt_checked(r, cond, count, stride, 4)
                                  : br_opt_bytes(r, cond, count, stride, 4);
    uint32_t i;
    if (!recs) return;
    for (i = 0; i < count && !r->failed; ++i) br_opt_string(r, read32(recs + (size_t)i * stride + str_off));
}
static void br_array_assets(codol_block_reader_t *r, uint32_t cond, uint32_t count,
                            unsigned stride, unsigned ptr_off, unsigned asset_type, int checked) {
    const uint8_t *recs = checked ? br_opt_checked(r, cond, count, stride, 4)
                                  : br_opt_bytes(r, cond, count, stride, 4);
    uint32_t i;
    if (!recs) return;
    for (i = 0; i < count && !r->failed; ++i)
        br_asset_ref(r, read32(recs + (size_t)i * stride + ptr_off), asset_type);
}
static void br_array_inline(codol_block_reader_t *r, uint32_t cond, uint32_t count,
                            unsigned stride, unsigned ptr_off, unsigned sub_stride, unsigned sub_align) {
    const uint8_t *recs = br_opt_bytes(r, cond, count, stride, 4);
    uint32_t i;
    if (!recs) return;
    for (i = 0; i < count && !r->failed; ++i)
        br_inline_bytes(r, read32(recs + (size_t)i * stride + ptr_off), 1, sub_stride, sub_align);
}

/* Two-pass atomic transaction runner: pass 0 validates without writing block memory; pass 1 applies. */
static int run_two_pass(codol_load_blocks_t *stream, unsigned expected_active, int check_depth,
                        br_loader_fn loader, uint32_t *reference) {
    codol_load_blocks_t plan;
    uint32_t result = 0;
    unsigned pass;
    if (!stream || !reference || stream->active != expected_active || !stream->source ||
        stream->source_position > stream->source_size || (check_depth && stream->depth >= CODOL_LOAD_STACK))
        return 0;
    for (pass = 0; pass < 2; ++pass) {
        codol_block_reader_t rd;
        plan = *stream;
        rd = (codol_block_reader_t){&plan, (int)pass, 0};
        loader(&rd, &result);
        if (rd.failed) return 0;
    }
    *stream = plan; *reference = result;
    return 1;
}

int CODOL_ReplayXModelSkeleton(codol_load_blocks_t *stream, codol_xmodel_skeleton_t *out) {
    static const unsigned alignments[6] = {2, 1, 2, 4, 1, 4};
    codol_load_blocks_t plan;
    codol_xmodel_skeleton_t model = {0};
    codol_asset_t asset;
    unsigned i, pass;
    uint32_t name_reference = 0, array_references[6] = {0};
    size_t name_length;
    if (!stream || !out || stream->active != 0 || !stream->source ||
        stream->source_position > stream->source_size || stream->depth >= CODOL_LOAD_STACK) return 0;
    asset = (codol_asset_t){4, stream->source + stream->source_position,
                            stream->source_size - stream->source_position, 0};
    if (!CODOL_ReadXModelSkeleton(&asset, &model)) return 0;
    name_length = model.name ? strlen(model.name) + 1 : 0;
    for (pass = 0; pass < 2; ++pass) {
        codol_block_reader_t rd;
        plan = *stream;
        rd = (codol_block_reader_t){&plan, (int)pass, 0};
        name_reference = model.name_reference;
        br_reserve(&rd, 0, 360, 4, 1);
        br_push(&rd, 3);
        if (model.name_reference == UINT32_MAX) name_reference = br_reserve(&rd, 3, name_length, 1, 1);
        for (i = 0; i < 6; ++i) {
            codol_model_array_t *a = model.arrays + i;
            array_references[i] = a->reference;
            if (a->reference == UINT32_MAX)
                array_references[i] = br_reserve(&rd, 3, (size_t)a->count * a->stride, alignments[i], 1);
        }
        if (rd.failed) { CODOL_FreeXModelSkeleton(&model); return 0; }
    }
    model.name_reference = name_reference;
    for (i = 0; i < 6; ++i) model.arrays[i].reference = array_references[i];
    *stream = plan; *out = model;
    return 1;
}

static void replay_physics(codol_block_reader_t *r, unsigned type, uint32_t *reference) {
    const uint8_t *h = br_enter(r, type ? 72 : 68, reference), *geoms;
    unsigned i, count;
    if (!h) return;
    br_opt_string(r, read32(h));
    if (!type) {
        br_opt_string(r, read32(h + 28));
    } else if (read32(h + 8)) {
        count = read32(h + 4);
        geoms = br_bytes(r, count, 68, 4);
        for (i = 0; geoms && i < count; ++i) {
            const uint8_t *brush = br_opt_bytes(r, read32(geoms + 68 * i), 1, 68, 4);
            unsigned n;
            if (!brush) continue;
            n = read16(brush + 24);
            br_array_inline(r, read32(brush + 28), n, 8, 0, 20, 4);
            br_opt_bytes(r, read32(brush + 32), read32(brush + 60), 1, 1);
            br_inline_bytes(r, read32(brush + 64), n, 20, 4);
        }
    }
    br_pop(r);
}
static void replay_preset_asset(codol_block_reader_t *r, uint32_t *ref) { replay_physics(r, 0, ref); }
static void replay_physics_map_asset(codol_block_reader_t *r, uint32_t *ref) { replay_physics(r, 1, ref); }
int CODOL_ReplayPhysicsAsset(codol_load_blocks_t *s, unsigned type, uint32_t *ref) {
    return type <= 1 && run_two_pass(s, 0, 1, type ? replay_physics_map_asset : replay_preset_asset, ref);
}

static void replay_surfaces(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 48, reference), *surfaces;
    unsigned i, count;
    if (!h) return;
    br_opt_string(r, read32(h));
    count = read16(h + 8);
    if ((surfaces = br_opt_bytes(r, read32(h + 4), count, 84, 4))) {
        for (i = 0; i < count; ++i) {
            const uint8_t *surf = surfaces + 84 * i, *rigid;
            unsigned j, n, blend = 0;
            if (read32(surf + 28) == UINT32_MAX) {
                for (j = 0; j < 4; ++j) {
                    n = read16(surf + 20 + 2 * j);
                    br_require(r, n <= 32767);
                    blend += n * (2 * j + 1);
                }
                br_bytes(r, blend, 2, 2);
            }
            br_push(r, 6);
            br_inline_bytes(r, read32(surf + 32), read16(surf + 4), 32, 16);
            br_pop(r);
            if ((rigid = br_inline_bytes(r, read32(surf + 44), read32(surf + 40), 12, 4))) {
                n = read32(surf + 40);
                for (j = 0; j < n; ++j) {
                    const uint8_t *tree = br_inline_bytes(r, read32(rigid + 12 * j + 8), 1, 40, 4);
                    if (!tree) continue;
                    br_opt_bytes(r, read32(tree + 28), read32(tree + 24), 16, 16);
                    br_opt_bytes(r, read32(tree + 36), read32(tree + 32), 2, 2);
                }
            }
            br_push(r, 7);
            br_inline_bytes(r, read32(surf + 16), read16(surf + 6), 6, 16);
            br_pop(r);
        }
    }
    br_pop(r);
}
int CODOL_ReplayModelSurfaces(codol_load_blocks_t *s, uint32_t *ref) { return run_two_pass(s, 0, 1, replay_surfaces, ref); }

/* Image 0x4b92d0/load-def 0x4b9250; water 0x4b95a0. QA sub_487CC0: 52 bytes, name at +48. */
static void replay_image(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, QA_ZONE(r->s) ? 52 : 36, reference), *def;
    if (!h) return;
    br_opt_string(r, read32(h + (QA_ZONE(r->s) ? 48 : 32)));
    if ((def = br_inline_bytes(r, read32(h), 1, 16, 4))) br_bytes(r, read32(def + 12), 1, 1);
    br_pop(r);
}
static void replay_water(codol_block_reader_t *r, uint32_t *reference) {
    size_t pos;
    const uint8_t *h;
    uint32_t m, n;
    uint64_t cells;
    if (r->failed) return;
    pos = r->s->source_position;
    *reference = br_reserve(r, 3, 68, 4, 1);
    if (r->failed) return;
    h = r->s->source + pos;
    m = read32(h + 12); n = read32(h + 16); cells = (uint64_t)m * n;
    br_require(r, m <= INT32_MAX && n <= INT32_MAX && cells <= UINT32_MAX);
    br_opt_bytes(r, read32(h + 4), (uint32_t)cells, 8, 4);
    br_opt_bytes(r, read32(h + 8), (uint32_t)cells, 4, 4);
    br_asset_ref(r, read32(h + 64), AT_IMAGE);
}
int CODOL_ReplayImage(codol_load_blocks_t *s, uint32_t *ref) { return run_two_pass(s, 0, 1, replay_image, ref); }
int CODOL_ReplayWater(codol_load_blocks_t *s, uint32_t *ref) { return run_two_pass(s, 3, 1, replay_water, ref); }

static void replay_shader(codol_block_reader_t *r, int declaration, uint32_t *reference) {
    const uint8_t *h = br_enter(r, declaration ? 100 : 16, reference);
    if (!h) return;
    br_opt_string(r, read32(h));
    if (!declaration) br_opt_bytes(r, read32(h + 8), read16(h + 12), 4, 4);
    br_pop(r);
}
static void replay_shader_asset(codol_block_reader_t *r, uint32_t *ref) { replay_shader(r, 0, ref); }
static void replay_declaration_asset(codol_block_reader_t *r, uint32_t *ref) { replay_shader(r, 1, ref); }

/* C1 0x4ba130/0x4ba0c0/0x4b9ef0: technique names follow passes. QA sub_488A80: 208B, +16.
 * 3.19 (461): 49 technique slots, 212 bytes (new technique at 46; private zone319.c techniques461). */
static void replay_technique_set(codol_block_reader_t *r, uint32_t *reference) {
    const unsigned techniques = QA_ZONE(r->s) ? 16 : 12, slots = R319_ZONE(r->s) ? 49 : 48;
    const uint8_t *h = br_enter(r, R319_ZONE(r->s) ? 212 : QA_ZONE(r->s) ? 208 : 204, reference);
    unsigned i, j, k;
    if (!h) return;
    br_opt_string(r, read32(h));
    for (i = 0; i < slots; ++i) {
        const uint8_t *tech = br_inline_bytes(r, read32(h + techniques + 4 * i), 1, 8, 4), *passes;
        unsigned count;
        if (!tech) continue;
        count = read16(tech + 6);
        passes = br_bytes(r, count, 20, 1);
        for (j = 0; passes && j < count; ++j) {
            const uint8_t *pass = passes + 20 * j, *args;
            unsigned n = pass[12] + pass[13] + pass[14];
            br_asset_ref(r, read32(pass), AT_DECL);
            br_asset_ref(r, read32(pass + 4), AT_SHADER);
            br_asset_ref(r, read32(pass + 8), AT_SHADER);
            if ((args = br_opt_bytes(r, read32(pass + 16), n, 8, 4))) {
                for (k = 0; k < n; ++k) {
                    unsigned t = read16(args + 8 * k);
                    if (t == 1 || t == 7) br_inline_bytes(r, read32(args + 8 * k + 4), 1, 16, 4);
                }
            }
        }
        br_opt_string(r, read32(tech));
    }
    br_pop(r);
}
int CODOL_ReplayTechniqueSet(codol_load_blocks_t *s, uint32_t *ref) { return run_two_pass(s, 0, 1, replay_technique_set, ref); }

/* QA sub_488BD0: 104B; name +16, techset +88, arrays +92/+96/+100, counts +80/+81/+82.
 * 3.19 (461): 49 state-bits entries shifts the three counts to +81. */
static void replay_material(codol_block_reader_t *r, uint32_t *reference) {
    const unsigned qa = QA_ZONE(r->s), name = qa ? 16 : 0, techset = qa ? 88 : 80,
                   arrays = qa ? 92 : 84, counts = R319_ZONE(r->s) ? 81 : qa ? 80 : 72;
    const uint8_t *h = br_enter(r, qa ? 104 : 96, reference), *textures;
    uint32_t ignored;
    unsigned i;
    if (!h) return;
    br_opt_string(r, read32(h + name));
    br_asset_ref(r, read32(h + techset), AT_TECHSET);
    if ((textures = br_inline_bytes(r, read32(h + arrays), h[counts], 12, 4))) {
        for (i = 0; i < h[counts]; ++i) {
            const uint8_t *tex = textures + 12 * i;
            uint32_t ref = read32(tex + 8);
            if (tex[7] == 11) { if (ref == UINT32_MAX) replay_water(r, &ignored); }
            else br_asset_ref(r, ref, AT_IMAGE);
        }
    }
    br_inline_bytes(r, read32(h + arrays + 4), h[counts + 1], 32, 16);
    br_inline_bytes(r, read32(h + arrays + 8), h[counts + 2], 8, 4);
    br_pop(r);
}
int CODOL_ReplayMaterial(codol_load_blocks_t *s, uint32_t *ref) { return run_two_pass(s, 0, 1, replay_material, ref); }

static void replay_model(codol_block_reader_t *r, uint32_t *reference) {
    static const unsigned strides[6] = {2, 1, 8, 12, 1, 32}, alignments[6] = {2, 1, 2, 4, 1, 4};
    const uint8_t *h = br_enter(r, 360, reference), *materials, *surfaces;
    unsigned i, count;
    if (!h) return;
    br_require(r, h[5] <= h[4]);
    br_opt_string(r, read32(h));
    for (i = 0; i < 6; ++i)
        br_inline_bytes(r, read32(h + 44 + 4 * i), (i >= 1 && i <= 3) ? (unsigned)(h[4] - h[5]) : h[4],
                        strides[i], alignments[i]);
    if (read32(h + 68)) {
        uint32_t slots = block_three_reference(r->s);
        materials = br_bytes(r, h[6], 4, 4);
        for (i = 0; materials && i < h[6]; ++i)
            br_slotted_asset_ref(r, read32(materials + 4 * i), slots + 4 * i, AT_MATERIAL);
    }
    for (i = 0; i < 4; ++i) {
        const uint8_t *lod = h + 72 + 56 * i;
        br_asset_ref(r, read32(lod + 8), AT_SURFACES);
        br_opt_string(r, read32(lod + 12));
    }
    count = read32(h + 0x130);
    if ((surfaces = br_opt_bytes(r, read32(h + 0x12c), count, 44, 4))) {
        for (i = 0; i < count; ++i) {
            /* QA sub_48A660 reads entries only for -1; any other nonzero value is a back-reference. */
            uint32_t entries = read32(surfaces + 44 * i);
            br_opt_bytes(r, QA_ZONE(r->s) ? (entries == UINT32_MAX) : (entries != 0),
                         read32(surfaces + 44 * i + 4), 48, 4);
        }
    }
    br_opt_bytes(r, read32(h + 0x138), h[4], 28, 4);
    br_asset_ref(r, read32(h + 0x160), AT_PRESET);
    br_asset_ref(r, read32(h + 0x164), AT_PHYS_MAP);
    br_pop(r);
}

int CODOL_ReplayXModel(codol_load_blocks_t *stream, uint32_t *reference) {
    codol_load_blocks_t plan;
    codol_asset_t asset;
    size_t extent = 0;
    uint32_t result = 0;
    unsigned pass;
    if (!stream || !reference || stream->active != 0 || !stream->source ||
        stream->source_position > stream->source_size || stream->depth >= CODOL_LOAD_STACK) return 0;
    asset = (codol_asset_t){4, stream->source + stream->source_position,
                            stream->source_size - stream->source_position, 0};
    if (!QA_ZONE(stream) && !CODOL_ReadXModelExtent(&asset, &extent)) return 0;
    for (pass = 0; pass < 2; ++pass) {
        codol_block_reader_t rd;
        plan = *stream;
        rd = (codol_block_reader_t){&plan, (int)pass, 0};
        replay_model(&rd, &result);
        if (rd.failed || (!QA_ZONE(stream) && plan.source_position - stream->source_position != extent)) return 0;
    }
    *stream = plan; *reference = result;
    return 1;
}

/* C1 XAnimParts 0x4b7a50, delta parts 0x4b7690 and track loaders. */
static void replay_animation(codol_block_reader_t *r, uint32_t *reference) {
    static const unsigned ptr_off[6] = {52, 56, 60, 64, 68, 72};
    static const unsigned cnt_off[6] = {4, 6, 8, 32, 10, 12};
    static const unsigned widths[6] = {1, 2, 4, 2, 1, 4};
    const uint8_t *h = br_enter(r, 88, reference), *delta;
    unsigned i, index_width;
    if (!h) return;
    br_opt_string(r, read32(h));
    br_opt_bytes(r, read32(h + 48), h[26], 2, 2);
    br_opt_bytes(r, read32(h + 80), h[27], 8, 4);
    index_width = read16(h + 14) < 256 ? 1 : 2;
    if ((delta = br_opt_bytes(r, read32(h + 84), 1, 12, 4))) {
        for (i = 0; i < 3; ++i) {
            const uint8_t *track = br_opt_bytes(r, read32(delta + 4 * i), 1, 4, 4), *frames;
            unsigned count;
            if (!track) continue;
            count = read16(track);
            if (!count) {
                br_bytes(r, 1, i == 0 ? 12 : i == 1 ? 4 : 8, 1);
            } else {
                frames = br_bytes(r, 1, i == 0 ? 28 : 4, 1);
                br_bytes(r, count + 1, index_width, 1);
                if (frames && read32(frames + (i == 0 ? 24 : 0)))
                    br_bytes(r, count + 1, i == 0 ? (track[2] ? 3 : 6) : i == 1 ? 4 : 8,
                             (i == 0 && track[2]) ? 1 : 4);
            }
        }
    }
    for (i = 0; i < 6; ++i)
        br_opt_bytes(r, read32(h + ptr_off[i]), i == 3 ? read32(h + cnt_off[i]) : read16(h + cnt_off[i]),
                     widths[i], widths[i]);
    br_opt_bytes(r, read32(h + 76), read32(h + 36), index_width, index_width);
    br_pop(r);
}
int CODOL_ReplayAnimation(codol_load_blocks_t *s, uint32_t *ref) { return run_two_pass(s, 0, 1, replay_animation, ref); }

/* C1 FxEffectDef 0x4bd5e0; element/visual/extension loaders 0x4bd2b0/0x4bd050/0x4bd230. */
static void replay_effect_visual(codol_block_reader_t *r, unsigned type, uint32_t ref, uint32_t slot) {
    if (type == 12 || type == 14) { br_opt_string(r, ref); return; }
    if (type == 10 || type == 11) return;
    br_slotted_asset_ref(r, ref, slot, type == 9 ? AT_MODEL : AT_MATERIAL);
}
static void replay_effect(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 32, reference), *elements, *visuals, *trail;
    uint64_t count = 0;
    unsigned i, j, type, n;
    uint32_t element_slots, visual_slots;
    if (!h) return;
    br_opt_string(r, read32(h));
    for (i = 16; i <= 24; i += 4) { uint32_t part = read32(h + i); br_require(r, part <= INT32_MAX); count += part; }
    br_require(r, count <= INT32_MAX);
    if (read32(h + 28)) {
        element_slots = block_three_reference(r->s);
        elements = br_bytes(r, (uint32_t)count, 260, 4);
        for (i = 0; elements && i < count; ++i) {
            const uint8_t *e = elements + 260 * (size_t)i;
            type = e[176]; n = e[177];
            br_opt_bytes(r, read32(e + 180), e[178] + 1, 96, 4);
            /* visual-state samples: 64 bytes each in QA (sub_48B6E0: (n+1) << 6), 48 in C1 */
            br_opt_bytes(r, read32(e + 184), e[179] + 1, QA_ZONE(r->s) ? 64 : 48, 4);
            if (type == 13) {
                if (read32(e + 188)) {
                    visual_slots = block_three_reference(r->s);
                    visuals = br_bytes(r, n, 8, 4);
                    for (j = 0; visuals && j < 2 * n; ++j)
                        replay_effect_visual(r, 0, read32(visuals + 4 * j), visual_slots + 4 * j);
                }
            } else if (n <= 1) {
                replay_effect_visual(r, type, read32(e + 188), element_slots + 260 * i + 188);
            } else if (read32(e + 188)) {
                visual_slots = block_three_reference(r->s);
                visuals = br_bytes(r, n, 4, 4);
                for (j = 0; visuals && j < n; ++j)
                    replay_effect_visual(r, type, read32(visuals + 4 * j), visual_slots + 4 * j);
            }
            for (j = 216; j <= 224; j += 4) br_opt_string(r, read32(e + j));
            if (read32(e + 244)) {
                if (type == 5) {
                    if ((trail = br_bytes(r, 1, 36, 4))) {
                        br_opt_bytes(r, read32(trail + 24), read32(trail + 20), 20, 4);
                        br_opt_bytes(r, read32(trail + 32), read32(trail + 28), 2, 2);
                    }
                } else br_bytes(r, 1, type == 8 ? 52 : 1, type == 8 ? 4 : 1);
            }
            br_opt_string(r, read32(e + 256));
        }
    }
    br_pop(r);
}
int CODOL_ReplayEffect(codol_load_blocks_t *s, uint32_t *ref) { return run_two_pass(s, 0, 1, replay_effect, ref); }

/* C1 LoadedSound 0x4b80b0 / sound data 0x4b7f30; SndCurve 0x4b82b0; snd_alias_list_t 0x4b8750. */
static void replay_loaded_sound(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 48, reference);
    uint32_t ref;
    if (!h) return;
    br_opt_string(r, read32(h));
    br_push(r, 0);
    ref = read32(h + 44);
    if (ref >= UINT32_MAX - 1) {
        if (ref == UINT32_MAX - 1) br_reserve(r, 3, 4, 4, 0);
        br_bytes(r, read32(h + 12), 1, 1);
    }
    br_pop(r); br_pop(r);
}
static void replay_sound_curve(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 136, reference);
    if (!h) return;
    br_opt_string(r, read32(h));
    br_pop(r);
}
static void replay_sound_alias(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 12, reference), *aliases, *file, *speakers;
    uint32_t count, i, j, array, record;
    size_t start, at;
    if (!h) return;
    br_opt_string(r, read32(h));
    count = read32(h + 8);
    br_require(r, count <= INT32_MAX);
    if (read32(h + 4) == UINT32_MAX) {
        array = block_three_reference(r->s); start = r->s->source_position;
        aliases = br_bytes(r, count, 108, 4);
        for (i = 0; aliases && i < count; ++i) {
            const uint8_t *a = aliases + (size_t)i * 108;
            for (j = 0; j <= 16; j += 4) br_opt_string(r, read32(a + j));
            if (read32(a + 20) == UINT32_MAX) {
                record = block_three_reference(r->s); at = r->s->source_position;
                if ((file = br_bytes(r, 1, 12, 4))) {
                    if (file[0] == 1) br_field_asset_ref(r, read32(file + 4), record + 4, AT_LOADED_SOUND);
                    else { br_opt_string(r, read32(file + 4)); br_opt_string(r, read32(file + 8)); }
                    br_record_sound_span(r, record, at, 0);
                }
            }
            br_field_asset_ref(r, read32(a + 88), array + i * 108 + 88, AT_SOUND_CURVE);
            if ((speakers = br_inline_bytes(r, read32(a + 104), 1, 408, 4))) br_opt_string(r, read32(speakers + 4));
        }
        br_record_sound_span(r, array, start, count);
    }
    br_pop(r);
}
int CODOL_ReplaySoundAsset(codol_load_blocks_t *stream, unsigned type, uint32_t *reference) {
    if (type < 11 || type > 13) return 0;
    return run_two_pass(stream, 0, 1, ZONE_LOADERS[type].fn, reference);
}

/* GfxWorld: C1 0x4c7fe0, QA 0x4993c0 (1608B, 48B cells), 3.19 (461) sub_498120 (1612B, +4 shift
 * from +52 onward). Leaves block 3 entered for draw-data stage. */
static void replay_world_visibility(codol_block_reader_t *r, uint32_t *reference) {
    const unsigned qa = QA_ZONE(r->s), cell_stride = qa ? 48 : 40, w = WORLD_SHIFT(r->s);
    const uint8_t *h = br_enter(r, qa ? 1608 + w : 628, reference);
    const uint8_t *skies, *counts, *trees, *nodes, *cells, *portals;
    uint32_t count, i, j;
    if (!h) return;
    br_opt_string(r, read32(h)); br_opt_string(r, read32(h + 4));
    count = read32(h + 20); br_require(r, count <= INT32_MAX);
    if ((skies = br_opt_bytes(r, read32(h + 24), count, 16, 4))) {
        for (i = 0; i < count; ++i) {
            const uint8_t *sky = skies + (size_t)i * 16;
            br_opt_bytes(r, read32(sky + 4), read32(sky), 4, 4);
            br_asset_ref(r, read32(sky + 8), AT_IMAGE);
        }
    }
    br_inline_bytes(r, read32(h + w + 56), read32(h + 8), 20, 4);
    br_opt_bytes(r, read32(h + w + 60), read32(h + 12), 2, 2);
    count = read32(h + w + 52); br_require(r, count <= INT32_MAX);
    br_zero(r, read32(h + w + 64), count, 2048, 4);
    counts = br_opt_bytes(r, read32(h + w + 68), count, 4, 4);
    if ((trees = br_opt_bytes(r, read32(h + w + 72), count, 4, 128))) {
        for (i = 0; i < count; ++i) {
            uint32_t n;
            if (!read32(trees + 4 * i)) continue;
            br_require(r, counts != NULL);
            if (r->failed) break;
            n = read32(counts + 4 * i);
            if ((nodes = br_opt_checked(r, 1, n, 44, 4)))
                for (j = 0; j < n; ++j)
                    br_inline_bytes(r, read32(nodes + (size_t)j * 44 + 36), read16(nodes + (size_t)j * 44 + 34), 2, 2);
        }
    }
    if ((cells = br_opt_bytes(r, read32(h + w + 76), count, cell_stride, 4))) {
        for (i = 0; i < count; ++i) {
            const uint8_t *cell = cells + (size_t)i * cell_stride;
            uint32_t n = read32(cell + 24);
            if ((portals = br_opt_checked(r, read32(cell + 28), n, 60, 4)))
                for (j = 0; j < n; ++j)
                    br_opt_bytes(r, read32(portals + (size_t)j * 60 + 28), portals[(size_t)j * 60 + 34], 12, 4);
            br_opt_bytes(r, read32(cell + 36), cell[32], 1, 1);
            if (qa) br_opt_bytes(r, read32(cell + 44), cell[40], 1, 1);
        }
    }
}

/* GfxWorldDraw: C1 0x4c7d20, QA 0x498fd0 (20B probe records + 12B/1B pair shifts lightmaps by +12). */
static void replay_world_draw_body(codol_block_reader_t *r, const uint8_t *d, int qa) {
    const uint8_t *probes, *lists;
    const unsigned shift = qa ? 12 : 0;
    uint32_t count, i, j, n;
    if (r->failed) return;
    count = read32(d); br_require(r, count <= INT32_MAX);
    br_array_assets(r, read32(d + 4), count, 4, 0, AT_IMAGE, 0);
    if (!qa) {
        br_opt_bytes(r, read32(d + 8), count, 12, 4);
    } else if ((probes = br_opt_bytes(r, read32(d + 8), count, 20, 4))) {
        for (i = 0; i < count; ++i) {
            const uint8_t *probe = probes + (size_t)i * 20;
            n = read32(probe + 16);
            if ((lists = br_opt_checked(r, read32(probe + 12), n, 8, 4)))
                for (j = 0; j < n; ++j)
                    br_opt_bytes(r, read32(lists + (size_t)j * 8), read32(lists + (size_t)j * 8 + 4), 2, 2);
        }
    }
    br_zero(r, read32(d + 12), count, 4, 4);
    if (qa) {
        br_opt_bytes(r, read32(d + 20), read32(d + 16), 12, 4);
        br_opt_bytes(r, read32(d + 24), read32(d + 16), 1, 1);
    }
    d += shift;
    count = read32(d + 16); br_require(r, count <= INT32_MAX);
    if (read32(d + 20)) {
        const uint8_t *images = br_bytes(r, count, 8, 4);
        for (i = 0; images && i < count; ++i) {
            br_asset_ref(r, read32(images + (size_t)i * 8), AT_IMAGE);
            br_asset_ref(r, read32(images + (size_t)i * 8 + 4), AT_IMAGE);
        }
    }
    br_zero(r, read32(d + 24), count, 4, 4);
    br_zero(r, read32(d + 28), count, 4, 4);
    br_asset_ref(r, read32(d + 32), AT_IMAGE);
    br_asset_ref(r, read32(d + 36), AT_IMAGE);
    br_opt_bytes(r, read32(d + 44), read32(d + 40), 44, 4);
    br_opt_bytes(r, read32(d + 56), read32(d + 52), 1, 1);
    br_opt_bytes(r, read32(d + 68), read32(d + 64), 2, 2);
}

/* C1 GfxLightGrid 0x4c6e60 (QA 0x497d50, same layout). */
static void replay_world_light_grid(codol_block_reader_t *r, const uint8_t *g) {
    if (r->failed) return;
    if (read32(g + 28)) {
        uint32_t axis = read32(g + 20);
        if (axis > 2) { r->failed = 1; return; }
        uint32_t lo = read16(g + 8 + 2 * axis), hi = read16(g + 14 + 2 * axis);
        br_require(r, hi >= lo);
        br_bytes(r, hi - lo + 1, 2, 2);
    }
    br_opt_bytes(r, read32(g + 36), read32(g + 32), 1, 1);
    br_opt_bytes(r, read32(g + 44), read32(g + 40), 4, 4);
    br_opt_bytes(r, read32(g + 52), read32(g + 48), 168, 4);
}

/* C1 0x4c81e3..0x4c86c8; QA 0x4993c0 moves models/materials by +12 and loads 4 sun materials. */
static void replay_world_scene(codol_block_reader_t *r, const uint8_t *h) {
    static const unsigned strides[8] = {4, 4, 6, 4, 32768, 4, 4, 1};
    const uint8_t *records, *hulls, *early;
    uint64_t counts[8], cells, words, non_sun = 0;
    uint32_t i, j, n, lights, sun, suns;
    if (r->failed) return;
    early = h + (QA_ZONE(r->s) ? 12 + WORLD_SHIFT(r->s) : 0);
    cells = read32(h + WORLD_SHIFT(r->s) + 52); words = (cells + 31) / 32;
    lights = read32(h + 32); sun = read32(h + 28); suns = QA_ZONE(r->s) ? 4 : 2;
    br_opt_bytes(r, read32(early + 212), read32(early + 208), 60, 4);
    br_array_assets(r, read32(early + 248), read32(early + 244), 8, 0, AT_MATERIAL, 1);
    for (i = 0; i < suns; ++i) br_asset_ref(r, read32(early + 256 + 4 * i), AT_MATERIAL);
    h += WORLD_LATE(r->s);
    br_asset_ref(r, read32(h + 412), AT_IMAGE);
    if (read32(h + 432) || read32(h + 436) || read32(h + 440)) {
        br_require(r, lights > sun);
        non_sun = (uint64_t)lights - sun - 1;
    }
    counts[0] = words * cells; counts[1] = words; counts[2] = read32(h + 572); counts[3] = read32(h + 576);
    counts[4] = non_sun; counts[5] = non_sun * counts[2]; counts[6] = non_sun * counts[3]; counts[7] = counts[2];
    for (i = 0; i < 8; ++i) br_zero(r, read32(h + 416 + 4 * i), counts[i], strides[i], i == 7 ? 1 : 4);
    br_require(r, lights <= INT32_MAX);
    if ((records = br_opt_bytes(r, read32(h + 448), lights, 12, 4))) {
        for (i = 0; i < lights; ++i) {
            const uint8_t *rec = records + (size_t)i * 12;
            br_opt_bytes(r, read32(rec + 4), read16(rec), 2, 2);
            br_opt_bytes(r, read32(rec + 8), read16(rec + 2), 2, 2);
        }
    }
    if ((records = br_opt_bytes(r, read32(h + 452), lights, 8, 4))) {
        for (i = 0; i < lights; ++i) {
            const uint8_t *rec = records + (size_t)i * 8;
            n = read32(rec);
            if ((hulls = br_opt_checked(r, read32(rec + 4), n, 80, 4)))
                for (j = 0; j < n; ++j)
                    br_opt_bytes(r, read32(hulls + (size_t)j * 80 + 76), read32(hulls + (size_t)j * 80 + 72), 20, 4);
        }
    }
}

/* Static/dynamic DPVS: C1 0x4c7630 / 0x4c7290. */
static void replay_world_dpvs(codol_block_reader_t *r, const uint8_t *h) {
    const uint8_t *p, *d, *records;
    uint32_t models, surfaces, i, j;
    uint64_t sorted;
    if (r->failed) return;
    p = h + WORLD_LATE(r->s) + 456; d = h + WORLD_LATE(r->s) + 564;
    models = read32(p); surfaces = read32(h + 16);
    sorted = (uint64_t)read32(p + 4) + read32(p + 8);
    br_require(r, models <= INT32_MAX && surfaces <= INT32_MAX && sorted <= UINT32_MAX);
    for (i = 0; i < 6; ++i) br_zero(r, read32(p + 52 + 4 * i), read32(p + (i < 3 ? 0 : 4)), 1, 1);
    br_opt_bytes(r, read32(p + 76), (uint32_t)sorted, 2, 2);
    br_opt_bytes(r, read32(p + 80), models, 36, 4);
    br_array_assets(r, read32(p + 84), surfaces, 24, 16, AT_MATERIAL, 0);
    br_opt_bytes(r, read32(p + 88), surfaces, 24, 4);
    if (read32(p + 92)) {
        uint32_t slots = block_three_reference(r->s);
        records = br_bytes(r, models, 76, 4);
        for (i = 0; records && i < models; ++i)
            br_slotted_asset_ref(r, read32(records + (size_t)i * 76 + 52), slots + 76 * i + 52, AT_MODEL);
    }
    br_zero(r, read32(p + 96), surfaces, QA_ZONE(r->s) ? 16 : 8, 8);
    br_zero(r, read32(p + 100), read32(p + 48), 4, 128);
    for (i = 0; i < 2; ++i)
        br_zero(r, read32(d + 16 + 4 * i), (uint64_t)read32(h + WORLD_SHIFT(r->s) + 52) * read32(d + 4 * i), 4, 4);
    /* The client interleaves both dynamic categories for each view. */
    for (i = 0; i < 3; ++i)
        for (j = 0; j < 2; ++j)
            br_zero(r, read32(d + 24 + 12 * j + 4 * i), read32(d + 4 * j), 32, 16);
}

static void replay_world(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h;
    const unsigned qa = QA_ZONE(r->s), late = WORLD_LATE(r->s);
    if (r->failed) return;
    h = r->s->source + r->s->source_position;
    replay_world_visibility(r, reference);
    replay_world_draw_body(r, h + (qa ? WORLD_SHIFT(r->s) : 0u) + 80, (int)qa);
    replay_world_light_grid(r, h + (qa ? 164 + WORLD_SHIFT(r->s) : 152));
    replay_world_scene(r, h);
    replay_world_dpvs(r, h);
    br_opt_bytes(r, read32(h + late + 620), read32(h + late + 616), 56, 4);
    br_pop(r);
}
static void replay_world_prefix_draw(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = r->s->source + r->s->source_position;
    replay_world_visibility(r, reference);
    replay_world_draw_body(r, h + 80, 0);
    replay_world_light_grid(r, h + 152);
}
static void replay_world_prefix_scene(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = r->s->source + r->s->source_position;
    replay_world_prefix_draw(r, reference);
    replay_world_scene(r, h);
}
int CODOL_ReplayWorld(codol_load_blocks_t *s, uint32_t *ref) { return run_two_pass(s, 0, 1, replay_world, ref); }
int CODOL_ReplayWorldVisibility(codol_load_blocks_t *s, uint32_t *ref) { return run_two_pass(s, 0, 1, replay_world_visibility, ref); }
int CODOL_ReplayWorldDraw(codol_load_blocks_t *s, uint32_t *ref) { return run_two_pass(s, 0, 1, replay_world_prefix_draw, ref); }
int CODOL_ReplayWorldScene(codol_load_blocks_t *s, uint32_t *ref) { return run_two_pass(s, 0, 1, replay_world_prefix_scene, ref); }

/* C1 FxWorld 0x4be220 and glass system 0x4bdb50. */
static void replay_effect_world(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 116, reference), *g, *defs, *initial;
    uint64_t sizes[9], pieces, words;
    uint32_t count, i;
    if (!h) return;
    br_opt_string(r, read32(h));
    g = h + 4; count = read32(g + 8); br_require(r, count <= INT32_MAX);
    if (read32(g + 48)) {
        uint32_t slots = block_three_reference(r->s);
        defs = br_bytes(r, count, 36, 4);
        for (i = 0; defs && i < count; ++i) {
            const uint8_t *d = defs + (size_t)i * 36;
            br_slotted_asset_ref(r, read32(d + 32), slots + 36 * i + 32, AT_PRESET);
            br_asset_ref(r, read32(d + 24), AT_MATERIAL);
            br_asset_ref(r, read32(d + 28), AT_MATERIAL);
        }
    }
    pieces = read32(g + 12); words = read32(g + 16);
    sizes[0] = pieces * 32; sizes[1] = pieces * 32; sizes[2] = pieces * 36;
    sizes[3] = (uint64_t)read32(g + 36) * 4; sizes[4] = words * 4; sizes[5] = words * read32(g + 24);
    br_require(r, sizes[5] <= UINT64_MAX / 4); sizes[5] *= 4;
    sizes[6] = (pieces + 15) & ~UINT64_C(15); sizes[7] = pieces * 12;
    sizes[8] = ((pieces + 3) & ~UINT64_C(3)) * 4;
    for (i = 0; i < 9; ++i) br_zero(r, read32(g + 52 + 4 * i), sizes[i], 1, (i == 6 || i == 8) ? 16 : 4);
    br_opt_bytes(r, read32(g + 88), read32(g + 20), 2, 2);
    initial = br_opt_bytes(r, read32(g + 92), read32(g + 20), 52, 4);
    br_record_glass_span(r, (codol_glass_span_t){.world = h, .group = UINT32_MAX - 1, .pieces = initial, .piece_count = read32(g + 20)});
    br_opt_bytes(r, read32(g + 96), read32(g + 44), 4, 4);
    br_pop(r);
}

/* C1 ComWorld 0x4bfec0 and GfxLightDef 0x4bab40. */
static void replay_common_world(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 16, reference);
    if (!h) return;
    br_opt_string(r, read32(h));
    br_require(r, read32(h + 8) <= INT32_MAX);
    br_array_strings(r, read32(h + 12), read32(h + 8), 68, 64, 0);
    br_pop(r);
}
static void replay_light_definition(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 16, reference);
    if (!h) return;
    br_opt_string(r, read32(h));
    br_asset_ref(r, read32(h + 4), AT_IMAGE);
    br_pop(r);
}

/* C1 vehicle-track segments 0x4bc520, sectors 0x4bc410 and branches 0x4bc480. */
static void replay_vehicle_segment(codol_block_reader_t *r, const uint8_t *rec, unsigned depth) {
    const uint8_t *sectors, *refs, *child;
    uint32_t n, i, j;
    if (r->failed) return;
    if (depth >= CODOL_LOAD_STACK) { r->failed = 1; return; }
    br_opt_string(r, read32(rec));
    n = read32(rec + 8);
    if ((sectors = br_opt_checked(r, read32(rec + 4), n, 60, 4)))
        for (i = 0; i < n; ++i)
            br_opt_bytes(r, read32(sectors + (size_t)i * 60 + 52), read32(sectors + (size_t)i * 60 + 56), 12, 4);
    for (j = 12; j <= 20; j += 8) {
        n = read32(rec + j + 4);
        if ((refs = br_opt_checked(r, read32(rec + j), n, 4, 4)))
            for (i = 0; i < n; ++i)
                if ((child = br_inline_bytes(r, read32(refs + 4 * i), 1, 44, 4)))
                    replay_vehicle_segment(r, child, depth + 1);
    }
}

/* C1 GameWorldMp 0x4bca00 and glass data 0x4bc800. */
static void replay_game_world_mp(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 84, reference), *records, *glass;
    uint32_t count, i;
    if (!h) return;
    br_opt_string(r, read32(h));
    if (r->apply) memset(r->s->data[0] + ((*reference - 1) & 0x0fffffffu) + 4, 0, 68);
    count = read32(h + 76);
    if ((records = br_opt_checked(r, read32(h + 72) == UINT32_MAX, count, 44, 4)))
        for (i = 0; i < count; ++i) replay_vehicle_segment(r, records + (size_t)i * 44, 0);
    if (!read32(h + 80)) {
        br_record_glass_span(r, (codol_glass_span_t){.world = h, .group = UINT32_MAX});
    } else if ((glass = br_bytes(r, 1, 128, 4))) {
        const uint8_t *pieces = br_opt_bytes(r, read32(glass), read32(glass + 4), 12, 4);
        br_record_glass_span(r, (codol_glass_span_t){.world = h, .glass = glass, .group = UINT32_MAX,
                                                     .pieces = pieces, .piece_count = read32(glass + 4)});
        count = read32(glass + 12);
        if ((records = br_opt_checked(r, read32(glass + 16), count, 12, 4))) {
            for (i = 0; i < count; ++i) {
                const uint8_t *rec = records + (size_t)i * 12;
                const char *name = read32(rec) == UINT32_MAX ? (const char *)(r->s->source + r->s->source_position) : NULL;
                const uint8_t *ids;
                br_opt_string(r, read32(rec));
                ids = br_opt_bytes(r, read32(rec + 8), read16(rec + 6), 2, 2);
                br_record_glass_span(r, (codol_glass_span_t){.world = h, .glass = glass, .ids = ids, .inline_name = name,
                    .group = i, .name_reference = read32(rec), .count = (uint16_t)read16(rec + 6)});
            }
        }
    }
    br_pop(r);
}

/* C1 MapEnts 0x4be8c0 / AddonMapEnts 0x4beae0. Measured addon header forms: 36B (2026-09-20)
 * vs 52B in 3.19 (measured 2026-12-02). */
static int mapents_inline_name_ok(const uint8_t *p, size_t available) {
    const uint8_t *nul;
    size_t length, i;
    if (!p || !available || !(nul = memchr(p, 0, available))) return 0;
    length = (size_t)(nul - p);
    if (length < 9 || length > 260) return 0;
    for (i = 0; i < length; ++i) if (p[i] < 0x20 || p[i] > 0x7e) return 0;
    return memcmp(nul - 8, ".mapents", 8) == 0;
}
static void replay_map_entities_body(codol_block_reader_t *r, uint32_t *reference, int addon) {
    static const unsigned strides[3] = {8, 32, 20};
    const uint8_t *h;
    size_t avail;
    unsigned i, header = 44;
    if (r->failed) return;
    avail = r->s->source_size > r->s->source_position ? r->s->source_size - r->s->source_position : 0;
    if (addon) {
        const uint8_t *peek = r->s->source + r->s->source_position;
        header = 36;
        if (avail >= 4 && read32(peek) == UINT32_MAX &&
            !(avail >= 36 && mapents_inline_name_ok(peek + 36, avail - 36)) &&
            (avail >= 52 && mapents_inline_name_ok(peek + 52, avail - 52)))
            header = 52;
    }
    if (!(h = br_enter(r, header, reference))) return;
    br_opt_string(r, read32(h));
    br_opt_bytes(r, read32(h + 4), read32(h + 8), 1, 1);
    for (i = 0; i < 3; ++i) br_opt_bytes(r, read32(h + 16 + 8 * i), read32(h + 12 + 8 * i), strides[i], 4);
    if (!addon && header >= 44) br_array_strings(r, read32(h + 36), h[40], 20, 0, 0);
    br_pop(r);
}
static void replay_map_entities(codol_block_reader_t *r, uint32_t *ref) { replay_map_entities_body(r, ref, 0); }
static void replay_addon_map_entities(codol_block_reader_t *r, uint32_t *ref) { replay_map_entities_body(r, ref, 1); }
int CODOL_ReplayMapEntities(codol_load_blocks_t *s, uint32_t *ref) { return run_two_pass(s, 0, 1, replay_map_entities, ref); }

static void br_replay_dynents(codol_block_reader_t *r, const uint8_t *h, unsigned base) {
    static const unsigned zero_strides[3] = {32, 12, 20};
    unsigned i, j;
    for (i = 0; i < 2; ++i) {
        uint32_t count = read16(h + base + 2 * i), slots;
        const uint8_t *records;
        if (!read32(h + base + 4 + 4 * i)) continue;
        slots = block_three_reference(r->s);
        if (!(records = br_bytes(r, count, 92, 4))) break;
        br_record_dynamic(r, (codol_dynamic_records_t){h, records, i, count, slots});
        for (j = 0; j < count; ++j) {
            const uint8_t *rec = records + (size_t)j * 92;
            br_slotted_asset_ref(r, read32(rec + 32), slots + 92 * j + 32, AT_MODEL);
            br_slotted_asset_ref(r, read32(rec + 40), slots + 92 * j + 40, AT_EFFECT);
            br_slotted_asset_ref(r, read32(rec + 44), slots + 92 * j + 44, AT_PRESET);
        }
    }
    for (i = 0; i < 3; ++i)
        for (j = 0; j < 2; ++j)
            br_zero(r, read32(h + base + 12 + 8 * i + 4 * j), read16(h + base + 2 * j), zero_strides[i], 4);
}

/* C1 clipMap_t 0x4bf410: leaf brushes before leaf-brush nodes, MapEnts after static nodes. */
static void replay_collision(codol_block_reader_t *r, uint32_t *reference) {
    static const unsigned fields[][5] = {
        {16,20,76,4,1},{24,28,12,4,2},{32,36,8,4,3},{40,44,1,1,0},
        {48,52,8,4,3},{56,60,40,4,0},{72,76,2,2,0},{64,68,20,4,4},
        {80,84,4,4,0},{88,92,12,4,0},{96,100,6,2,0},{96,104,4,1,5},
        {108,112,28,4,0},{116,120,12,4,6},{124,128,32,16,0},{132,136,68,4,0},
        {140,144,36,128,7},{140,148,24,128,0},{140,152,4,4,0},{160,164,28,4,0}
    };
    const uint8_t *h = br_enter(r, 256, reference), *records;
    uint32_t count, i, j, k;
    if (!h) return;
    br_opt_string(r, read32(h));
    br_inline_bytes(r, read32(h + 12), read32(h + 8), 20, 4);
    for (i = 0; i < sizeof(fields) / sizeof(fields[0]); ++i) {
        unsigned off = fields[i][0], kind = fields[i][4];
        if (!read32(h + fields[i][1])) continue;
        count = (off == 140 || off == 160) ? read16(h + off) : read32(h + off);
        if (kind == 5) count = (uint32_t)(((uint64_t)count * 3 + 31) / 32);
        if (!(records = br_bytes(r, count, fields[i][2], fields[i][3])) || kind == 0 || kind == 5) continue;
        for (j = 0; j < count; ++j) {
            const uint8_t *rec = records + (size_t)j * fields[i][2];
            switch (kind) {
            case 1: br_asset_ref(r, read32(rec), AT_MODEL); break;
            case 2: br_opt_string(r, read32(rec)); break;
            case 3: br_inline_bytes(r, read32(rec), 1, 20, 4); break;
            case 4: if ((int16_t)read16(rec + 2) > 0) br_inline_bytes(r, read32(rec + 8), read16(rec + 2), 2, 2); break;
            case 6: br_inline_bytes(r, read32(rec + 8), 1, 28, 4); break;
            case 7: {
                unsigned edges = 0;
                br_array_inline(r, read32(rec + 4) == UINT32_MAX, read16(rec), 8, 0, 20, 4);
                for (k = 30; k < 36; ++k) edges += rec[k];
                br_inline_bytes(r, read32(rec + 8), edges, 1, 1);
                break;
            }
            default: break;
            }
        }
    }
    br_asset_ref(r, read32(h + 156), AT_MAPENTS);
    br_replay_dynents(r, h, 168);
    br_pop(r);
}

/* QA 3.3.3.3 collision (qa3333 sub_48E560 -> sub_48DEA0): MW3 clipMap_t, 256 bytes. */
static void replay_qa_clip_info(codol_block_reader_t *r, const uint8_t *c) {
    const uint8_t *records;
    uint32_t i, count;
    if (r->failed) return;
    br_inline_bytes(r, read32(c + 4), read32(c), 20, 4);
    br_array_strings(r, read32(c + 12) == UINT32_MAX, read32(c + 8), 12, 0, 0);
    br_array_inline(r, read32(c + 20) == UINT32_MAX, read32(c + 16), 8, 0, 20, 4);
    br_inline_bytes(r, read32(c + 28), read32(c + 24), 1, 1);
    if ((records = br_inline_bytes(r, read32(c + 36), read32(c + 32), 20, 4))) {
        for (i = 0; i < read32(c + 32); ++i) {
            int16_t leaves = (int16_t)read16(records + 20 * i + 2);
            if (leaves > 0) br_inline_bytes(r, read32(records + 20 * i + 8), (uint32_t)leaves, 2, 2);
        }
    }
    br_inline_bytes(r, read32(c + 44), read32(c + 40), 2, 2);
    count = read16(c + 48);
    if ((records = br_inline_bytes(r, read32(c + 52), count, 36, 128))) {
        for (i = 0; i < count; ++i) {
            const uint8_t *rec = records + 36 * i, *side;
            if ((side = br_inline_bytes(r, read32(rec + 4), 1, 8, 4))) br_inline_bytes(r, read32(side), 1, 20, 4);
            br_inline_bytes(r, read32(rec + 8), 1, 1, 1);
        }
    }
    br_inline_bytes(r, read32(c + 56), count, 24, 128);
    br_inline_bytes(r, read32(c + 60), count, 4, 4);
}
static void replay_qa_clip_info_pointer(codol_block_reader_t *r, uint32_t pointer) {
    const uint8_t *info;
    if (r->failed) return;
    br_push(r, 0);
    if (pointer == UINT32_MAX - 1) br_reserve(r, 3, 4, 4, 0);
    if (pointer >= UINT32_MAX - 1 && (info = br_bytes(r, 1, 64, 4))) replay_qa_clip_info(r, info);
    br_pop(r);
}
static void replay_collision_qa(codol_block_reader_t *r, uint32_t *reference) {
    static const unsigned trig_strides[3] = {8, 32, 20};
    const uint8_t *h = br_enter(r, 256, reference), *records;
    uint32_t i;
    if (!h) return;
    br_opt_string(r, read32(h));
    replay_qa_clip_info(r, h + 8);
    replay_qa_clip_info_pointer(r, read32(h + 72));
    br_array_assets(r, read32(h + 80), read32(h + 76), 76, 0, AT_MODEL, 0);
    br_array_inline(r, read32(h + 88), read32(h + 84), 8, 0, 20, 4);
    br_opt_bytes(r, read32(h + 96), read32(h + 92), 40, 4);
    br_opt_bytes(r, read32(h + 104), read32(h + 100), 12, 4);
    br_opt_bytes(r, read32(h + 112), read32(h + 108), 6, 2);
    br_opt_bytes(r, read32(h + 116), ((3 * read32(h + 108) + 31) >> 3) & ~3u, 1, 1);
    br_opt_bytes(r, read32(h + 124), read32(h + 120), 28, 4);
    br_array_inline(r, read32(h + 132), read32(h + 128), 12, 8, 28, 4);
    br_opt_bytes(r, read32(h + 140), read32(h + 136), 32, 16);
    if ((records = br_opt_bytes(r, read32(h + 148), read32(h + 144), 72, 4)))
        for (i = 0; i < read32(h + 144); ++i) replay_qa_clip_info_pointer(r, read32(records + 72 * i + 28));
    br_opt_bytes(r, read32(h + 192), read16(h + 188), 28, 4);
    br_asset_ref(r, read32(h + 152), AT_ADDON_ENTS);
    br_array_strings(r, read32(h + 156), h[160], 20, 0, 0);
    for (i = 0; i < 3; ++i)
        br_inline_bytes(r, read32(h + 168 + 8 * i), read32(h + 164 + 8 * i), trig_strides[i], 4);
    br_replay_dynents(r, h, 196);
    br_pop(r);
}
int CODOL_ReplayCollision(codol_load_blocks_t *s, uint32_t *ref) { return run_two_pass(s, 0, 1, replay_collision, ref); }

/* C1 TracerDef 0x4c23d0; QA sub_4912F0: 116B, adds effect at +8. Sound-name indirection 0x4b7160. */
static void replay_tracer(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, QA_ZONE(r->s) ? 116 : 112, reference);
    if (!h) return;
    br_opt_string(r, read32(h));
    br_asset_ref(r, read32(h + 4), AT_MATERIAL);
    if (QA_ZONE(r->s)) br_asset_ref(r, read32(h + 8), AT_EFFECT);
    br_pop(r);
}
static void br_sound_name(codol_block_reader_t *r, uint32_t ref) {
    const uint8_t *name = br_inline_bytes(r, ref, 1, 4, 4);
    if (name) br_opt_string(r, read32(name));
}

/* Unified table-driven WeaponDef replay for C1 (0x4c2630), QA (sub_492D60), and 3.19 (sub_490170).
 * Values >= WF_ASSET_BASE encode (WF_ASSET_BASE + zone_asset_type) directly. */
enum {
    WF_STRING = 0, WF_SOUND, WF_SOUND_ARRAY, WF_POINTS0, WF_POINTS1, WF_ASSET_BASE = 8,
    WF_PRESET = WF_ASSET_BASE + AT_PRESET, WF_PHYSICS = WF_ASSET_BASE + AT_PHYS_MAP,
    WF_MODEL = WF_ASSET_BASE + AT_MODEL, WF_MATERIAL = WF_ASSET_BASE + AT_MATERIAL,
    WF_SOUND_LIST = WF_ASSET_BASE + AT_SOUND_ALIAS, WF_EFFECT = WF_ASSET_BASE + AT_EFFECT,
    WF_TRACER = WF_ASSET_BASE + AT_TRACER
};
typedef struct { uint16_t offset, count, kind; } weapon_field_t;

static void replay_weapon_table(codol_block_reader_t *r, size_t header_size,
                                const weapon_field_t *fields, size_t field_count,
                                uint16_t pts0_off, uint16_t pts1_off, uint32_t *reference) {
    const uint8_t *h = br_enter(r, header_size, reference), *names;
    size_t i;
    unsigned j, k;
    if (!h) return;
    for (i = 0; i < field_count; ++i) {
        for (j = 0; j < fields[i].count; ++j) {
            uint32_t ref = read32(h + fields[i].offset + 4 * j);
            unsigned kind = fields[i].kind;
            if (kind >= WF_ASSET_BASE) { br_asset_ref(r, ref, kind - WF_ASSET_BASE); continue; }
            switch (kind) {
            case WF_STRING: br_opt_string(r, ref); break;
            case WF_SOUND: br_sound_name(r, ref); break;
            case WF_SOUND_ARRAY:
                if ((names = br_inline_bytes(r, ref, 31, 4, 4)))
                    for (k = 0; k < 31; ++k) br_sound_name(r, read32(names + 4 * k));
                break;
            case WF_POINTS0: br_inline_bytes(r, ref, read16(h + pts0_off), 8, 4); break;
            case WF_POINTS1: br_inline_bytes(r, ref, read16(h + pts1_off), 8, 4); break;
            default: break;
            }
        }
    }
    br_pop(r);
}

static void replay_weapon(codol_block_reader_t *r, uint32_t *reference) {
    static const weapon_field_t fields_461[] = {
        {0,4,WF_STRING},{16,10,WF_MODEL},{124,62,WF_STRING},{372,62,WF_STRING},{620,62,WF_STRING},
        {1028,16,WF_EFFECT},{1124,16,WF_EFFECT},{1188,16,WF_EFFECT},{1316,16,WF_EFFECT},{1444,5,WF_EFFECT},
        {1464,1,WF_STRING},{1472,1,WF_STRING},{1476,53,WF_SOUND},{1688,5,WF_SOUND_LIST},{1708,2,WF_SOUND_ARRAY},
        {1716,4,WF_EFFECT},{1732,2,WF_MATERIAL},{1952,6,WF_MATERIAL},{1980,1,WF_MATERIAL},{1988,1,WF_MATERIAL},
        {2000,4,WF_MATERIAL},{2024,1,WF_STRING},{2032,1,WF_STRING},{2048,1,WF_STRING},{2332,4,WF_MATERIAL},
        {2544,1,WF_PHYSICS},{2548,1,WF_PRESET},{2656,1,WF_MODEL},{2664,2,WF_EFFECT},{2672,2,WF_SOUND},
        {2952,2,WF_EFFECT},{2984,1,WF_EFFECT},{2988,1,WF_SOUND},{2992,5,WF_EFFECT},
        {3196,1,WF_STRING},{3204,1,WF_POINTS0},{3200,1,WF_STRING},{3208,1,WF_POINTS1},
        {3292,2,WF_STRING},{3328,2,WF_STRING},{3488,2,WF_STRING},{3496,3,WF_TRACER},
        {3532,1,WF_SOUND},{3536,1,WF_EFFECT},{3540,1,WF_STRING},{3556,1,WF_SOUND},{3560,4,WF_SOUND},
        {3576,4,WF_SOUND},{3592,2,WF_SOUND},{3664,6,WF_SOUND},{3716,1,WF_STRING},{3732,2,WF_STRING},
        {3744,4,WF_MATERIAL},{3784,1,WF_POINTS0},{3788,1,WF_POINTS1},{3880,3,WF_STRING},{4000,1,WF_STRING},{4016,1,WF_STRING}
    };
    static const weapon_field_t fields_qa[] = {
        {0x000,4,WF_STRING},{0x010,10,WF_MODEL},{0x078,56,WF_STRING},{0x158,56,WF_STRING},{0x238,56,WF_STRING},
        {0x3b8,16,WF_EFFECT},{0x418,16,WF_EFFECT},{0x498,3,WF_EFFECT},{0x4a4,53,WF_SOUND},{0x578,2,WF_SOUND_ARRAY},
        {0x580,4,WF_EFFECT},{0x590,2,WF_MATERIAL},{0x66c,6,WF_MATERIAL},{0x688,1,WF_MATERIAL},{0x690,1,WF_MATERIAL},
        {0x69c,4,WF_MATERIAL},{0x6b4,1,WF_STRING},{0x6bc,1,WF_STRING},{0x6cc,1,WF_STRING},{0x7dc,4,WF_MATERIAL},
        {0x8b0,1,WF_PHYSICS},{0x8b4,1,WF_PRESET},{0x910,1,WF_MODEL},{0x918,2,WF_EFFECT},{0x920,2,WF_SOUND},
        {0xa38,2,WF_EFFECT},{0xa58,1,WF_EFFECT},{0xa5c,1,WF_SOUND},{0xa60,3,WF_EFFECT},{0xb24,1,WF_STRING},
        {0xb2c,1,WF_POINTS0},{0xb28,1,WF_STRING},{0xb30,1,WF_POINTS1},{0xb80,2,WF_STRING},{0xba4,2,WF_STRING},
        {0xc44,2,WF_STRING},{0xc4c,2,WF_TRACER},{0xc6c,1,WF_SOUND},{0xc70,1,WF_EFFECT},{0xc74,1,WF_STRING},
        {0xc84,9,WF_SOUND},{0xca8,2,WF_SOUND},{0xcf0,6,WF_SOUND},{0xd20,1,WF_STRING},{0xd30,2,WF_STRING},
        {0xd3c,3,WF_MATERIAL},{0xd60,1,WF_POINTS0},{0xd64,1,WF_POINTS1},{0xe08,1,WF_STRING},{0xe18,1,WF_STRING}
    };
    static const weapon_field_t fields_c1[] = {
        {0,4,WF_STRING},{0x10,11,WF_MODEL},{0x7c,144,WF_STRING},{0x35c,2,WF_EFFECT},{0x364,53,WF_SOUND},
        {0x438,2,WF_SOUND_ARRAY},{0x440,4,WF_EFFECT},{0x450,2,WF_MATERIAL},{0x52c,6,WF_MATERIAL},
        {0x548,1,WF_MATERIAL},{0x550,1,WF_MATERIAL},{0x564,1,WF_STRING},{0x56c,1,WF_STRING},{0x57c,1,WF_STRING},
        {0x684,4,WF_MATERIAL},{0x758,1,WF_PHYSICS},{0x7b0,1,WF_MODEL},{0x7b8,2,WF_EFFECT},{0x7c0,2,WF_SOUND},
        {0x8cc,2,WF_EFFECT},{0x8ec,1,WF_EFFECT},{0x8f0,1,WF_SOUND},{0x9a0,1,WF_STRING},{0x9a8,1,WF_POINTS0},
        {0x9a4,1,WF_STRING},{0x9ac,1,WF_POINTS1},{0x9fc,2,WF_STRING},{0xa20,2,WF_STRING},{0xaa0,2,WF_STRING},
        {0xaa8,1,WF_TRACER},{0xac4,1,WF_SOUND},{0xac8,1,WF_EFFECT},{0xacc,1,WF_STRING},{0xadc,9,WF_SOUND},
        {0xb00,2,WF_SOUND},{0xb48,6,WF_SOUND},{0xb78,1,WF_STRING},{0xb84,2,WF_STRING},{0xb90,3,WF_MATERIAL},
        {0xbb4,1,WF_POINTS0},{0xbb8,1,WF_POINTS1}
    };
    if (R319_ZONE(r->s)) replay_weapon_table(r, 4124, fields_461, sizeof(fields_461) / sizeof(fields_461[0]), 0xec4, 0xec6, reference);
    else if (QA_ZONE(r->s)) replay_weapon_table(r, 0xe28, fields_qa, sizeof(fields_qa) / sizeof(fields_qa[0]), 0xd5c, 0xd5e, reference);
    else replay_weapon_table(r, 0xbfc, fields_c1, sizeof(fields_c1) / sizeof(fields_c1[0]), 0xbb0, 0xbb2, reference);
}

/* C1 menu Statement 0x4c0260, event sets 0x4c0630, key handlers 0x4c0980, itemDef 0x4c0c90, menuDef 0x4c12b0. */
static void replay_menu_expression_depth(codol_block_reader_t *r, uint32_t *reference, unsigned depth) {
    size_t pos;
    const uint8_t *h, *entries;
    uint32_t count, i, child;
    if (r->failed) return;
    if (depth >= CODOL_LOAD_STACK) { r->failed = 1; return; }
    pos = r->s->source_position;
    *reference = br_reserve(r, 3, 20, 4, 1);
    if (r->failed) return;
    h = r->s->source + pos; count = read32(h);
    if ((entries = br_opt_checked(r, read32(h + 4), count, 12, 4))) {
        for (i = 0; i < count; ++i) {
            const uint8_t *rec = entries + 12 * i;
            if (!read32(rec) || read32(rec + 8) != UINT32_MAX) continue;
            if (read32(rec + 4) == 2) br_string(r);
            if (read32(rec + 4) == 3) replay_menu_expression_depth(r, &child, depth + 1);
        }
    }
}
static void replay_menu_expression_entry(codol_block_reader_t *r, uint32_t *ref) { replay_menu_expression_depth(r, ref, 0); }
int CODOL_ReplayMenuExpression(codol_load_blocks_t *s, uint32_t *ref) { return run_two_pass(s, 3, 0, replay_menu_expression_entry, ref); }

static void replay_menu_events_depth(codol_block_reader_t *r, uint32_t *reference, unsigned depth) {
    size_t pos;
    const uint8_t *h, *refs, *event, *payload;
    uint32_t count, i, child;
    if (r->failed) return;
    if (depth >= CODOL_LOAD_STACK) { r->failed = 1; return; }
    pos = r->s->source_position;
    *reference = br_reserve(r, 3, 8, 4, 1);
    if (r->failed) return;
    h = r->s->source + pos; count = read32(h);
    if (!(refs = br_opt_checked(r, read32(h + 4), count, 4, 4))) return;
    for (i = 0; i < count; ++i) {
        unsigned type;
        if (!read32(refs + 4 * i) || !(event = br_bytes(r, 1, 8, 4))) continue;
        type = event[4];
        if (type == 0) {
            br_opt_string(r, read32(event));
        } else if (read32(event)) {
            if (type == 2) replay_menu_events_depth(r, &child, depth + 1);
            else if ((type == 1 || (type >= 3 && type <= 6)) && (payload = br_bytes(r, 1, 8, 4))) {
                if (type != 1) br_opt_string(r, read32(payload));
                if (read32(payload + 4) == UINT32_MAX) replay_menu_expression_depth(r, &child, depth + 1);
                if (type == 1 && read32(payload)) replay_menu_events_depth(r, &child, depth + 1);
            }
        }
    }
}
static void replay_menu_events_entry(codol_block_reader_t *r, uint32_t *ref) { replay_menu_events_depth(r, ref, 0); }
int CODOL_ReplayMenuEvents(codol_load_blocks_t *s, uint32_t *ref) { return run_two_pass(s, 3, 0, replay_menu_events_entry, ref); }

static void replay_menu_keys(codol_block_reader_t *r) {
    const uint8_t *key;
    uint32_t child;
    unsigned depth;
    for (depth = 0; depth < CODOL_LOAD_STACK; ++depth) {
        if (!(key = br_bytes(r, 1, 12, 4))) return;
        if (read32(key + 4)) replay_menu_events_depth(r, &child, depth + 1);
        if (!read32(key + 8)) return;
    }
    r->failed = 1;
}
static void replay_menu_window(codol_block_reader_t *r, const uint8_t *h) {
    br_opt_string(r, read32(h));
    br_opt_string(r, read32(h + 44));
    br_asset_ref(r, read32(h + 160), AT_MATERIAL);
    if (QA_ZONE(r->s)) br_asset_ref(r, read32(h + 164), AT_IMAGE);
}
static void replay_menu_item(codol_block_reader_t *r) {
    const uint8_t *h = br_bytes(r, 1, QA_ZONE(r->s) ? 392 : 380, 4), *payload, *expressions;
    uint32_t child, count;
    unsigned i;
    if (!h) return;
    replay_menu_window(r, h);
    h += QA_MENU_SHIFT(r->s); /* QA fields follow windowDef 4 bytes later */
    br_opt_string(r, read32(h + 0xe4));
    for (i = 0xf0; i <= 0x10c; i += 4) if (read32(h + i)) replay_menu_events_depth(r, &child, 0);
    br_opt_string(r, read32(h + 0x110)); br_opt_string(r, read32(h + 0x114));
    if (read32(h + 0x118)) replay_menu_keys(r);
    br_opt_string(r, read32(h + 0x11c)); br_opt_string(r, read32(h + 0x120));
    br_asset_ref(r, read32(h + 0x128), AT_SOUND_ALIAS);
    if (read32(h + 0x134)) {
        switch (read32(h + 0xb8)) {
        case 6:
            if ((payload = br_bytes(r, 1, 324, 4))) {
                if (read32(payload + 288)) replay_menu_events_depth(r, &child, 0);
                br_asset_ref(r, read32(payload + 320), AT_MATERIAL);
            }
            break;
        case 0: case 4: case 9: case 10: case 11: case 14: case 16: case 17: case 18: case 22: case 23:
            br_bytes(r, 1, 32, 4); break;
        case 12:
            if ((payload = br_bytes(r, 1, 392, 4)))
                for (i = 0; i < 64; ++i) br_opt_string(r, read32(payload + 4 * i));
            break;
        case 13: br_opt_string(r, read32(h + 0x134)); break;
        case 20: br_bytes(r, 1, 28, 4); break;
        case 21: br_bytes(r, 1, 4, 4); break;
        default: break;
        }
    }
    count = read32(h + 0x13c);
    if ((expressions = br_opt_checked(r, read32(h + 0x140), count, 8, 4)))
        for (i = 0; i < count; ++i)
            if (read32(expressions + 8 * i + 4) == UINT32_MAX) replay_menu_expression_depth(r, &child, 0);
    for (i = 0x144; i <= (QA_ZONE(r->s) ? 0x158u : 0x150u); i += 4)
        if (read32(h + i) == UINT32_MAX) replay_menu_expression_depth(r, &child, 0);
}
static void replay_menu(codol_block_reader_t *r, uint32_t *reference) {
    static const unsigned events[4] = {0xd0, 0xd8, 0xd4, 0xdc};
    const uint8_t *h = br_enter(r, QA_ZONE(r->s) ? 404 : 400, reference), *items;
    uint32_t child, count;
    unsigned i;
    if (!h) return;
    replay_menu_window(r, h);
    h += QA_MENU_SHIFT(r->s);
    br_opt_string(r, read32(h + 0xa4));
    for (i = 0; i < 4; ++i) if (read32(h + events[i])) replay_menu_events_depth(r, &child, 0);
    if (read32(h + 0xe0)) replay_menu_keys(r);
    if (read32(h + 0xe4) == UINT32_MAX) replay_menu_expression_depth(r, &child, 0);
    br_opt_string(r, read32(h + 0xe8)); br_opt_string(r, read32(h + 0xec));
    for (i = 0x104; i <= 0x118; i += 4)
        if (read32(h + i) == UINT32_MAX) replay_menu_expression_depth(r, &child, 0);
    count = read32(h + 0xb0);
    if ((items = br_opt_checked(r, read32(h + 0x11c), count, 4, 4)))
        for (i = 0; i < count; ++i) if (read32(items + 4 * i)) replay_menu_item(r);
    br_pop(r);
}
static void replay_menu_list(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 12, reference);
    if (!h) return;
    br_opt_string(r, read32(h));
    br_array_assets(r, read32(h + 8), read32(h + 4), 4, 0, AT_MENU, 1);
    br_pop(r);
}

/* C1 StructuredDataDefSet 0x4c61c0, LeaderboardDef 0x4c64d0, Font_s 0x4c8c00. */
static void replay_structured_data(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 12, reference), *defs, *records;
    uint32_t count, n, i, j;
    unsigned kind;
    if (!h) return;
    br_opt_string(r, read32(h));
    count = read32(h + 4);
    if ((defs = br_opt_checked(r, read32(h + 8), count, 60, 4))) {
        for (i = 0; i < count; ++i) {
            const uint8_t *d = defs + 60 * i;
            for (kind = 0; kind < 2; ++kind) {
                n = read32(d + 8 + 8 * kind);
                if ((records = br_opt_checked(r, read32(d + 12 + 8 * kind), n, kind ? 20 : 12, 4)))
                    for (j = 0; j < n; ++j) {
                        const uint8_t *rec = records + j * (kind ? 20 : 12);
                        br_array_strings(r, read32(rec + (kind ? 4 : 8)), read32(rec), kind ? 24 : 8, 0, 1);
                    }
            }
            br_opt_bytes(r, read32(d + 28), read32(d + 24), 16, 4);
            br_opt_bytes(r, read32(d + 36), read32(d + 32), 16, 4);
            br_opt_bytes(r, read32(d + 56), read32(d + 52), 4, 4);
        }
    }
    br_pop(r);
}
static void replay_leaderboard(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 24, reference), *columns;
    uint32_t count, i;
    if (!h) return;
    br_opt_string(r, read32(h));
    count = read32(h + 8);
    if ((columns = br_opt_checked(r, read32(h + 20), count, 32, 4)))
        for (i = 0; i < count; ++i) {
            br_opt_string(r, read32(columns + 32 * i));
            br_opt_string(r, read32(columns + 32 * i + 16));
        }
    br_pop(r);
}
static void replay_font(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 24, reference);
    if (!h) return;
    br_opt_string(r, read32(h));
    br_asset_ref(r, read32(h + 12), AT_MATERIAL);
    br_asset_ref(r, read32(h + 16), AT_MATERIAL);
    br_inline_bytes(r, read32(h + 20), read32(h + 8), 24, 4);
    br_pop(r);
}

/* C1 WeaponAttach 0x4c3dd0; QA sub_492E30; 3.19 sub_491A80. */
static void replay_weapon_attachment(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 12, reference), *fields;
    uint32_t count, i;
    if (!h) return;
    br_opt_string(r, read32(h));
    count = read32(h + 4);
    if ((fields = br_opt_checked(r, read32(h + 8), count, 12, 4))) {
        for (i = 0; i < count; ++i) {
            int is_str;
            if (QA_ZONE(r->s)) {
                uint32_t t = fields[12 * i];
                int base = t < 16 && (t < 4 || t > 9);
                is_str = R319_ZONE(r->s) ? (base || t == 40 || t == 41 || t == 43 || t == 44)
                                         : (base || t == 39 || t == 42 || t == 43);
            } else {
                uint32_t t = read32(fields + 12 * i + 4);
                is_str = t < 16 || t > INT32_MAX || t == 39;
            }
            if (is_str) br_opt_string(r, read32(fields + 12 * i + 8));
        }
    }
    br_pop(r);
}

/* C1 VehicleDef 0x4c4ec0, FxImpactTable 0x4c2180, Localize 0x4c1ea0, NetConstStrings (QA), RawFile, StringTable. */
static void replay_vehicle(codol_block_reader_t *r, uint32_t *reference) {
    static const unsigned names[3] = {0, 8, 0xac};
    static const unsigned sounds[14] = {0x1e0,0x1e4,0x1e8,0x1ec,0x1f4,0x1fc,0x200,0x204,0x208,0x210,0x218,0x220,0x228,0x230};
    const uint8_t *h = br_enter(r, 0x314, reference);
    unsigned i;
    if (!h) return;
    for (i = 0; i < 3; ++i) br_opt_string(r, read32(h + names[i]));
    br_asset_ref(r, read32(h + 0xb0), AT_PRESET);
    br_opt_string(r, read32(h + 0xb4)); br_opt_string(r, read32(h + 0x190));
    br_asset_ref(r, read32(h + 0x194), AT_WEAPON);
    for (i = 0; i < 2; ++i) br_sound_name(r, read32(h + 0x1ac + 4 * i));
    for (i = 0; i < 2; ++i) br_asset_ref(r, read32(h + 0x1d0 + 4 * i), AT_MATERIAL);
    for (i = 0; i < 14; ++i) br_sound_name(r, read32(h + sounds[i]));
    br_opt_string(r, read32(h + 0x238));
    for (i = 0; i < 31; ++i) br_sound_name(r, read32(h + 0x23c + 4 * i));
    br_pop(r);
}
static void replay_impact_table(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 8, reference);
    const unsigned records = QA_ZONE(r->s) ? 19 : 16, per = R319_ZONE(r->s) ? 39 : 35;
    if (!h) return;
    br_opt_string(r, read32(h));
    br_array_assets(r, read32(h + 4), per * records, 4, 0, AT_EFFECT, 0);
    br_pop(r);
}
static void replay_localize(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 8, reference);
    if (!h) return;
    br_opt_string(r, read32(h)); br_opt_string(r, read32(h + 4));
    br_pop(r);
}
static void replay_net_const_strings(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 20, reference);
    if (!h) return;
    br_opt_string(r, read32(h));
    br_array_strings(r, read32(h + 16) == UINT32_MAX, read32(h + 12), 4, 0, 1);
    br_pop(r);
}
static void replay_rawfile(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 16, reference);
    uint32_t compressed, length;
    if (!h) return;
    br_opt_string(r, read32(h));
    compressed = read32(h + 4); length = read32(h + 8);
    br_require(r, compressed <= INT32_MAX && length <= INT32_MAX);
    br_opt_bytes(r, read32(h + 12), compressed ? compressed : length + 1, 1, 1);
    br_pop(r);
}
static void replay_string_table(codol_block_reader_t *r, uint32_t *reference) {
    const uint8_t *h = br_enter(r, 16, reference);
    uint32_t cols, rows;
    uint64_t count;
    if (!h) return;
    br_opt_string(r, read32(h));
    cols = read32(h + 4); rows = read32(h + 8); count = (uint64_t)cols * rows;
    br_require(r, cols <= INT32_MAX && rows <= INT32_MAX && count <= INT32_MAX);
    br_array_strings(r, read32(h + 12), (uint32_t)count, 8, 0, 0);
    br_pop(r);
}

static const br_loader_t ZONE_LOADERS[45] = {
    [0]  = {replay_preset_asset, 0},       [1]  = {replay_physics_map_asset, 1},  [2]  = {replay_animation, -1},
    [3]  = {replay_surfaces, 3},           [4]  = {replay_model, 4},              [5]  = {replay_material, 5},
    [6]  = {replay_shader_asset, -1},      [7]  = {replay_shader_asset, -1},      [8]  = {replay_declaration_asset, -1},
    [9]  = {replay_technique_set, -1},     [10] = {replay_image, -1},             [11] = {replay_sound_alias, 11},
    [12] = {replay_sound_curve, 12},       [13] = {replay_loaded_sound, 13},      [14] = {replay_collision, -1},
    [15] = {replay_collision, -1},         [16] = {replay_common_world, -1},      [18] = {replay_game_world_mp, -1},
    [19] = {replay_map_entities, -1},      [20] = {replay_effect_world, -1},      [21] = {replay_world, -1},
    [22] = {replay_light_definition, -1},  [24] = {replay_font, -1},              [25] = {replay_menu_list, -1},
    [26] = {replay_menu, -1},              [27] = {replay_localize, -1},          [28] = {replay_weapon, 28},
    [30] = {replay_effect, 30},            [31] = {replay_impact_table, -1},      [36] = {replay_rawfile, -1},
    [37] = {replay_string_table, -1},      [38] = {replay_leaderboard, -1},       [39] = {replay_structured_data, -1},
    [40] = {replay_tracer, 40},            [41] = {replay_vehicle, -1},           [42] = {replay_addon_map_entities, -1},
    [43] = {replay_weapon_attachment, -1}, [44] = {replay_net_const_strings, -1}
};

/* C1 DB_LoadXFile 0x4b5fc3..0x4b616b. */
int CODOL_BeginZoneReplay(const codol_zone_t *zone, codol_load_blocks_t *out) {
    codol_load_blocks_t s = {0};
    codol_block_reader_t rd;
    uint32_t capacities[8];
    unsigned i;
    if (!zone || !out || !zone->data || zone->size < 56 || zone->size > CODOL_ASSET_LIMIT ||
        zone->table_offset > zone->size || zone->asset_count > (zone->size - zone->table_offset) / 16) return 0;
    for (i = 0; i < 8; ++i) {
        if (zone->block_size[i] > 0x10000000u) return 0;
        capacities[i] = (zone->block_size[i] + 4095u) & ~4095u;
    }
    if (!CODOL_InitLoadBlocks(&s, zone->data, zone->size, capacities, 0)) return 0;
    s.version = zone->version; s.source_position = 56;
    rd = (codol_block_reader_t){&s, 1, 0};
    br_push(&rd, 3);
    if (read32(zone->data + 44)) br_array_strings(&rd, 1, zone->string_count, 4, 0, 0);
    else br_require(&rd, !zone->string_count);
    br_require(&rd, s.source_position == zone->table_offset);
    if (read32(zone->data + 52)) { s.directory_reference = block_three_reference(&s); br_bytes(&rd, zone->asset_count, 16, 4); }
    else br_require(&rd, !zone->asset_count);
    if (rd.failed) { CODOL_FreeLoadBlocks(&s); return 0; }
    *out = s;
    return 1;
}

static int compare_asset_alias(const void *a, const void *b) {
    uint32_t x = ((const codol_asset_alias_t *)a)->reference, y = ((const codol_asset_alias_t *)b)->reference;
    return (x > y) - (x < y);
}

int CODOL_ReplayZone(const codol_zone_t *zone, codol_load_blocks_t *out, unsigned *failed_asset) {
    codol_load_blocks_t pending = {0};
    unsigned i;
    if (failed_asset) *failed_asset = UINT32_MAX;
    if (!out || !CODOL_BeginZoneReplay(zone, &pending)) return 0;
    pending.collect_asset_aliases = 1;
    for (i = 0; i < zone->asset_count; ++i) {
        if (CODOL_ReplayZoneAsset(zone, i, &pending) != 1) {
            if (failed_asset) *failed_asset = i;
            CODOL_FreeLoadBlocks(&pending); return 0;
        }
    }
    if (pending.source_position != zone->size) {
        if (failed_asset) *failed_asset = zone->asset_count;
        CODOL_FreeLoadBlocks(&pending); return 0;
    }
    pending.collect_asset_aliases = 0;
    if (pending.asset_alias_count > 1)
        qsort(pending.asset_aliases, pending.asset_alias_count, sizeof(*pending.asset_aliases), compare_asset_alias);
    *out = pending;
    return 1;
}

static int grow_array(void **ptr, size_t *cap, size_t needed, size_t elem_size) {
    void *next;
    if (needed <= *cap) return 1;
    if (needed > CODOL_ASSET_LIMIT / elem_size || !(next = realloc(*ptr, needed * elem_size))) return 0;
    *ptr = next; *cap = needed;
    return 1;
}

int CODOL_ReplayZoneAsset(const codol_zone_t *zone, unsigned index, codol_load_blocks_t *stream) {
    /* C1 0x4c8ed0 no-ops (23, 29, 32..35); QA sub_49A320 no-ops (14, 17, 18). */
    static const uint64_t NOOP_MASK = (1ULL<<23)|(1ULL<<29)|(1ULL<<32)|(1ULL<<33)|(1ULL<<34)|(1ULL<<35);
    static const uint64_t QA_NOOP_MASK = (1ULL<<14)|(1ULL<<17)|(1ULL<<18);
    static const uint64_t DIR_ALIAS_MASK = (1ULL<<0)|(1ULL<<1)|(1ULL<<2)|(1ULL<<3)|(1ULL<<4)|(1ULL<<5)|
        (1ULL<<11)|(1ULL<<12)|(1ULL<<13)|(1ULL<<16)|(1ULL<<18)|(1ULL<<20)|(1ULL<<28)|(1ULL<<30)|
        (1ULL<<39)|(1ULL<<40)|(1ULL<<41)|(1ULL<<43);
    codol_load_blocks_t plan;
    const uint8_t *entry;
    uint32_t type, extent, ref;
    unsigned pass, qa;
    br_loader_t loader;
    if (!zone || !stream || !zone->data || index >= zone->asset_count ||
        stream->source != zone->data || stream->source_size != zone->size || stream->active != 3 ||
        zone->table_offset > zone->size || zone->asset_count > (zone->size - zone->table_offset) / 16) return -1;
    entry = zone->data + zone->table_offset + 16 * index;
    type = read32(entry); extent = read32(entry + 12); ref = read32(entry + 8);
    if ((size_t)read32(entry + 4) + 40 != stream->source_position ||
        stream->source_position > zone->size || extent > zone->size - stream->source_position) return -1;
    qa = CODOL_QA_LAYOUT(zone->version);
    if (type < 64 && (((qa ? QA_NOOP_MASK : 0ULL) | NOOP_MASK) & (1ULL << type))) return extent == 0 ? 1 : -1;
    /* 3.19 MarketplaceData (type 45): parsed out-of-band by v461_attach; consume top-level extent. */
    if (type == 45) {
        if (ref < UINT32_MAX - 1 || stream->source_position > stream->source_size ||
            extent > stream->source_size - stream->source_position) return -1;
        stream->source_position += extent;
        return 1;
    }
    if (type >= 45 || (type == 44 && !qa)) return 0;
    loader = ZONE_LOADERS[type];
    if (qa && type == 15) loader = (br_loader_t){replay_collision_qa, -1};
    else if (qa && type == 19) loader = ZONE_LOADERS[AT_ADDON_ENTS];
    if (!loader.fn) return 0;
    if (type == 4 && !qa) {
        codol_asset_t asset = {4, zone->data + stream->source_position, extent, 0};
        size_t consumed;
        if (!CODOL_ReadXModelExtent(&asset, &consumed) || consumed != extent) return -1;
    }
    if (ref < UINT32_MAX - 1) return (qa && extent == 0) ? 1 : -1;
    for (pass = 0; pass < 2; ++pass) {
        codol_block_reader_t rd;
        plan = *stream;
        plan.source_size = stream->source_position + extent;
        rd = (codol_block_reader_t){&plan, (int)pass, 0};
        br_field_loader_ref(&rd, ref, 0, loader);
        if (rd.failed || plan.source_position > stream->source_position + extent) return -1;
        /* Measured 2026-12-02: 3.19 top-level type-42 records carry an unmodeled trailer. */
        if (type == 42 && plan.source_position < stream->source_position + extent)
            br_bytes(&rd, (uint32_t)(stream->source_position + extent - plan.source_position), 1, 1);
        if (rd.failed || plan.source_position != stream->source_position + extent) return -1;
        if (type < 64 && ((DIR_ALIAS_MASK >> type) & 1ULL))
            br_record_asset(&rd, type, stream->directory_reference + 16 * index + 8, stream->source_position);
        if (rd.failed) return -1;
        if (!pass &&
            (!grow_array((void **)&stream->asset_aliases, &stream->asset_alias_capacity, plan.asset_alias_count, sizeof(*stream->asset_aliases)) ||
             !grow_array((void **)&stream->sound_records, &stream->sound_record_capacity, plan.sound_record_count, sizeof(*stream->sound_records)) ||
             !grow_array((void **)&stream->glass_records, &stream->glass_record_capacity, plan.glass_record_count, sizeof(*stream->glass_records)) ||
             !grow_array((void **)&stream->dynamic_records, &stream->dynamic_record_capacity, plan.dynamic_record_count, sizeof(*stream->dynamic_records))))
            return -1;
    }
    plan.source_size = stream->source_size; *stream = plan;
    return 1;
}

int CODOL_MeasureAssetStream(unsigned type, uint32_t version, const uint8_t *source, size_t size, size_t *position) {
    static uint8_t unused;
    codol_load_blocks_t s;
    codol_block_reader_t rd;
    uint32_t reference;
    unsigned i;
    if (!source || !position || *position > size || type > 5 || type == 2) return 0;
    memset(&s, 0, sizeof(s));
    for (i = 0; i < 8; ++i) { s.data[i] = &unused; s.capacity[i] = 0x0fffffff; }
    s.source = source; s.source_size = size; s.source_position = *position; s.version = version;
    rd = (codol_block_reader_t){&s, 0, 0};
    ZONE_LOADERS[type].fn(&rd, &reference);
    if (rd.failed || s.depth) return 0;
    *position = s.source_position;
    return 1;
}

static int resolve_asset_alias(const codol_load_blocks_t *s, unsigned type, uint32_t reference, codol_asset_t *out) {
    size_t lo = 0, hi;
    unsigned hops;
    /* Follow deduplicated holder words like DB_ConvertOffsetToAlias (bounded to 8 hops). */
    for (hops = 0;; ++hops) {
        size_t offset;
        uint32_t next;
        if (!s || !out || !reference || ((reference - 1) >> 28) != 3 || hops == 8) return 0;
        lo = 0; hi = s->asset_alias_count;
        while (lo < hi) {
            size_t mid = lo + (hi - lo) / 2;
            if (s->asset_aliases[mid].reference < reference) lo = mid + 1;
            else hi = mid;
        }
        if (lo < s->asset_alias_count && s->asset_aliases[lo].reference == reference) break;
        offset = (reference - 1) & 0xfffffff;
        if (!s->data[3] || offset > s->written[3] || s->written[3] - offset < 4) return 0;
        next = read32(s->data[3] + offset);
        if (!next || next >= UINT32_MAX - 1 || next == reference) return 0;
        reference = next;
    }
    if (s->asset_aliases[lo].asset.type != type) return 0;
    *out = s->asset_aliases[lo].asset;
    return 1;
}

const char *CODOL_LoadBlockString(const codol_load_blocks_t *s, uint32_t reference) {
    size_t offset;
    const uint8_t *p;
    if (!s || !reference || ((reference - 1) >> 28) != 3 || !s->data[3] || s->written[3] > s->capacity[3]) return NULL;
    offset = (reference - 1) & 0xfffffff;
    if (offset >= s->written[3]) return NULL;
    p = s->data[3] + offset;
    return memchr(p, 0, s->written[3] - offset) ? (const char *)p : NULL;
}

int CODOL_ResolveMaterialAlias(const codol_load_blocks_t *s, uint32_t ref, codol_asset_t *out) { return resolve_asset_alias(s, 5, ref, out); }
int CODOL_ResolveWeaponAlias(const codol_load_blocks_t *s, uint32_t ref, codol_asset_t *out) { return resolve_asset_alias(s, 28, ref, out); }
int CODOL_ResolveSurfaceAlias(const codol_load_blocks_t *s, uint32_t ref, codol_asset_t *out) { return resolve_asset_alias(s, 3, ref, out); }
int CODOL_ResolveModelAlias(const codol_load_blocks_t *s, uint32_t ref, codol_asset_t *out) { return resolve_asset_alias(s, 4, ref, out); }
int CODOL_ResolveEffectAlias(const codol_load_blocks_t *s, uint32_t ref, codol_asset_t *out) { return resolve_asset_alias(s, 30, ref, out); }
int CODOL_ResolvePhysicsAlias(const codol_load_blocks_t *s, unsigned type, uint32_t ref, codol_asset_t *out) { return type <= 1 && resolve_asset_alias(s, type, ref, out); }
int CODOL_ResolveSoundAlias(const codol_load_blocks_t *s, unsigned type, uint32_t ref, codol_asset_t *out) { return type >= 11 && type <= 13 && resolve_asset_alias(s, type, ref, out); }

int CODOL_ResolveSoundSpan(const codol_load_blocks_t *s, uint32_t ref, codol_asset_t *out, unsigned *count) {
    size_t i;
    if (!s || !out || !ref) return 0;
    for (i = 0; i < s->sound_record_count; ++i) {
        if (s->sound_records[i].reference == ref) {
            *out = (codol_asset_t){11, s->sound_records[i].source, s->sound_records[i].size, 0};
            if (count) *count = s->sound_records[i].count;
            return 1;
        }
    }
    return 0;
}

int CODOL_ResolveDynamicRecords(const codol_load_blocks_t *s, const codol_asset_t *collision,
                                unsigned category, codol_dynamic_records_t *out) {
    size_t i;
    if (!s || !collision || !out || category > 1 || (collision->type != 14 && collision->type != 15) || !collision->data) return 0;
    for (i = 0; i < s->dynamic_record_count; ++i) {
        const codol_dynamic_records_t *records = s->dynamic_records + i;
        if (records->collision == collision->data && records->category == category) {
            uintptr_t offset;
            if ((uintptr_t)records->records < (uintptr_t)collision->data) return 0;
            offset = (uintptr_t)records->records - (uintptr_t)collision->data;
            if (offset > collision->size || records->count > (collision->size - offset) / 92) return 0;
            *out = *records;
            return 1;
        }
    }
    return 0;
}
