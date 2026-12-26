#include "codol_collision.h"
#include <limits.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>

static unsigned cm_u16(const uint8_t *p) { return (unsigned)p[0] | ((unsigned)p[1] << 8); }
static uint32_t cm_u32(const uint8_t *p) { return (uint32_t)cm_u16(p) | ((uint32_t)cm_u16(p + 2) << 16); }
static int cm_i16(const uint8_t *p) { unsigned v = cm_u16(p); return v < 32768 ? (int)v : (int)v - 65536; }
static float cm_f32(const uint8_t *p) { uint32_t bits = cm_u32(p); float v; memcpy(&v, &bits, 4); return v; }
static int cm_take(size_t *pos, size_t size, uint64_t count, unsigned stride)
{
    if (*pos > size || count > (size - *pos) / stride) return 0;
    *pos += (size_t)count * stride;
    return 1;
}
static int cm_bounds(const uint8_t *p, float *mins, float *maxs)
{
    unsigned i;
    for (i = 0; i < 3; ++i) {
        float mid = cm_f32(p + 4 * i), half = cm_f32(p + 12 + 4 * i);
        if (!isfinite(mid) || !isfinite(half) || half < 0) return 0;
        mins[i] = mid - half; maxs[i] = mid + half;
        if (!isfinite(mins[i]) || !isfinite(maxs[i])) return 0;
    }
    return 1;
}
static int cm_ref(uint32_t ref, uint32_t offset, uint32_t *base, int *seen)
{
    if (!ref || ref >= UINT32_MAX - 1 || ref < offset) return 0;
    if (!*seen) { *base = ref - offset; *seen = 1; }
    return (uint64_t)*base + offset == ref;
}

int CODOL_MergeAddonSubmodels(codol_collision_map_t *map,
                              const codol_map_entities_t *addon)
{
    const uint8_t *b, *c;
    size_t size, pos = 0, planes_off = 0, mats_off = 0, sides_off = 0, edges_off = 0;
    size_t lbn_off = 0, lb_off = 0, br_off = 0, bnd_off = 0, cnt_off = 0, cm_off = 0;
    uint32_t nplanes, nmats, nsides, nedges, nlbn, nlb, nbrushes, nsub;
    uint32_t old_mats, old_planes, old_sides, old_edges, old_brushes, old_lbn, old_idx, old_sub;
    uint32_t extra_idx = 0, pool_idx = 0, total_idx, clipinfo_ref = 0, planes_base = 0;
    uint32_t i, j, side_cur = 0, edge_cur = 0, side_base = 0, edge_base = 0, used_pool = 0, used_extra = 0, lb_base = 0;
    int have_side = 0, have_edge = 0, have_lb = 0;
    codol_collision_material_t *new_mats = NULL;
    uint32_t *new_mat_refs = NULL;
    codol_collision_plane_t *new_planes = NULL;
    codol_collision_side_t *new_sides = NULL;
    uint8_t *new_edges = NULL;
    void *new_brush_storage = NULL;
    codol_collision_brush_t *new_brushes = NULL;
    codol_collision_brush_node_t *new_lbn = NULL;
    uint16_t *new_indices = NULL;
    codol_collision_submodel_t *new_submodels = NULL;

    if (!map || !addon) return 0;
    if (!addon->addon_clip_raw || !addon->addon_submodel_count ||
        addon->addon_submodel_count <= map->leaves.submodel_count)
        return 1;
    b = addon->addon_clip_raw;
    size = addon->addon_clip_size;
    nsub = addon->addon_submodel_count;
    old_sub = map->leaves.submodel_count;
    if (nsub > 4095 || !cm_take(&pos, size, 1, 64)) return 0;
    c = b;
    nplanes = cm_u32(c);
    nmats = cm_u32(c + 8);
    nsides = cm_u32(c + 16);
    nedges = cm_u32(c + 24);
    nlbn = cm_u32(c + 32);
    nlb = cm_u32(c + 40);
    nbrushes = cm_u16(c + 48);

    old_mats = map->materials.count;
    old_planes = map->brushes.plane_count;
    old_sides = map->brushes.side_count;
    old_edges = map->brushes.edge_count;
    old_brushes = map->brushes.brush_count;
    old_lbn = map->brush_tree.node_count;
    old_idx = map->brush_tree.index_count;

    if ((uint64_t)old_mats + nmats > 32767 ||
        (uint64_t)old_brushes + nbrushes > UINT16_MAX ||
        (uint64_t)old_lbn + nlbn >= INT_MAX ||
        (uint64_t)old_planes + nplanes > CODOL_ASSET_LIMIT / sizeof(*new_planes) ||
        (uint64_t)old_sides + nsides > CODOL_ASSET_LIMIT / sizeof(*new_sides) ||
        (uint64_t)old_edges + nedges > CODOL_ASSET_LIMIT)
        return 0;

    /* Walk inline ClipInfo in retail 3.19 sub_48C4E0 order. */
    planes_off = pos;
    if (cm_u32(c + 4) == UINT32_MAX && !cm_take(&pos, size, nplanes, 20)) return 0;
    else if (nplanes && cm_u32(c + 4) != UINT32_MAX) return 0;

    mats_off = pos;
    if (cm_u32(c + 12) == UINT32_MAX) {
        if (!cm_take(&pos, size, nmats, 12)) return 0;
        for (i = 0; i < nmats; ++i) {
            if (cm_u32(b + mats_off + 12 * i) != UINT32_MAX) return 0;
            const uint8_t *end = memchr(b + pos, 0, size - pos);
            if (!end) return 0;
            pos = (size_t)(end - b) + 1;
        }
    } else if (nmats) return 0;

    sides_off = pos;
    if (cm_u32(c + 20) == UINT32_MAX) {
        if (!cm_take(&pos, size, nsides, 8)) return 0;
        for (i = 0; i < nsides; ++i)
            if (cm_u32(b + sides_off + 8 * i) == UINT32_MAX && !cm_take(&pos, size, 1, 20)) return 0;
    } else if (nsides) return 0;

    edges_off = pos;
    if (cm_u32(c + 28) == UINT32_MAX && !cm_take(&pos, size, nedges, 1)) return 0;
    else if (nedges && cm_u32(c + 28) != UINT32_MAX) return 0;

    lbn_off = pos;
    if (cm_u32(c + 36) == UINT32_MAX) {
        if (!cm_take(&pos, size, nlbn, 20)) return 0;
        for (i = 0; i < nlbn; ++i) {
            int cnt = cm_i16(b + lbn_off + 20 * i + 2);
            if (cnt > 0 && cm_u32(b + lbn_off + 20 * i + 8) == UINT32_MAX) {
                if (!cm_take(&pos, size, (uint32_t)cnt, 2)) return 0;
                extra_idx += (uint32_t)cnt;
            }
        }
    } else if (nlbn) return 0;

    lb_off = pos;
    if (cm_u32(c + 44) == UINT32_MAX) {
        if (!cm_take(&pos, size, nlb, 2)) return 0;
        pool_idx = nlb;
    }

    br_off = pos;
    if (cm_u32(c + 52) == UINT32_MAX) {
        if (!cm_take(&pos, size, nbrushes, 36)) return 0;
        for (i = 0; i < nbrushes; ++i) {
            const uint8_t *r = b + br_off + 36 * i;
            if (cm_u32(r + 4) == UINT32_MAX) {
                size_t s = pos;
                if (!cm_take(&pos, size, 1, 8) ||
                    (cm_u32(b + s) == UINT32_MAX && !cm_take(&pos, size, 1, 20)))
                    return 0;
            }
            if (cm_u32(r + 8) == UINT32_MAX && !cm_take(&pos, size, 1, 1)) return 0;
        }
    } else if (nbrushes) return 0;

    bnd_off = pos;
    if (cm_u32(c + 56) == UINT32_MAX && !cm_take(&pos, size, nbrushes, 24)) return 0;
    else if (nbrushes && cm_u32(c + 56) != UINT32_MAX) return 0;

    cnt_off = pos;
    if (cm_u32(c + 60) == UINT32_MAX && !cm_take(&pos, size, nbrushes, 4)) return 0;
    else if (nbrushes && cm_u32(c + 60) != UINT32_MAX) return 0;

    cm_off = pos;
    if (!cm_take(&pos, size, nsub, 72)) return 0;

    /* Locate ClipInfo's block-3 base from the extra cmodels (+28 pClipInfo). */
    for (i = old_sub; i < nsub; ++i) {
        uint32_t ref = cm_u32(b + cm_off + 72 * i + 28);
        if (ref && ref < UINT32_MAX - 1) {
            if (!clipinfo_ref) clipinfo_ref = ref;
            else if (clipinfo_ref != ref) return 0;
        }
    }
    if (nsides && (!clipinfo_ref || clipinfo_ref > UINT32_MAX - 64)) return 0;
    planes_base = clipinfo_ref + 64;

    if ((uint64_t)old_idx + pool_idx + extra_idx > CODOL_ASSET_LIMIT / 2) return 0;
    total_idx = old_idx + pool_idx + extra_idx;

    new_mats = calloc((size_t)(old_mats + nmats) ? (size_t)(old_mats + nmats) : 1, sizeof(*new_mats));
    new_mat_refs = calloc((size_t)(old_mats + nmats) ? (size_t)(old_mats + nmats) : 1, sizeof(*new_mat_refs));
    new_planes = calloc((size_t)(old_planes + nplanes) ? (size_t)(old_planes + nplanes) : 1, sizeof(*new_planes));
    new_sides = calloc((size_t)(old_sides + nsides) ? (size_t)(old_sides + nsides) : 1, sizeof(*new_sides));
    new_edges = calloc((size_t)(old_edges + nedges) ? (size_t)(old_edges + nedges) : 1, 1);
    new_brush_storage = calloc(1, (size_t)(old_brushes + nbrushes) * sizeof(*new_brushes) + 15);
    new_lbn = calloc((size_t)(old_lbn + nlbn) ? (size_t)(old_lbn + nlbn) : 1, sizeof(*new_lbn));
    new_indices = calloc(total_idx ? total_idx : 1, sizeof(*new_indices));
    new_submodels = calloc(nsub, sizeof(*new_submodels));
    if (!new_mats || !new_mat_refs || !new_planes || !new_sides || !new_edges ||
        !new_brush_storage || !new_lbn || !new_indices || !new_submodels)
        goto fail;
    new_brushes = (codol_collision_brush_t *)(((uintptr_t)new_brush_storage + 15) & ~(uintptr_t)15);

    /* Copy existing arrays and rebase internal pointers. */
    if (old_mats) {
        memcpy(new_mats, map->materials.materials, (size_t)old_mats * sizeof(*new_mats));
        if (map->materials.name_references)
            memcpy(new_mat_refs, map->materials.name_references, (size_t)old_mats * sizeof(*new_mat_refs));
    }
    if (old_planes) memcpy(new_planes, map->brushes.planes, (size_t)old_planes * sizeof(*new_planes));
    if (old_sides) {
        memcpy(new_sides, map->brushes.sides, (size_t)old_sides * sizeof(*new_sides));
        for (i = 0; i < old_sides; ++i)
            new_sides[i].plane = new_planes + (map->brushes.sides[i].plane - map->brushes.planes);
    }
    if (old_edges) memcpy(new_edges, map->brushes.edges, old_edges);
    if (old_brushes) {
        memcpy(new_brushes, map->brushes.brushes, (size_t)old_brushes * sizeof(*new_brushes));
        for (i = 0; i < old_brushes; ++i) {
            if (new_brushes[i].numsides)
                new_brushes[i].sides = new_sides + (map->brushes.brushes[i].sides - map->brushes.sides);
            if (new_brushes[i].baseAdjacentSide)
                new_brushes[i].baseAdjacentSide = new_edges + (map->brushes.brushes[i].baseAdjacentSide - map->brushes.edges);
        }
    }
    if (old_idx) memcpy(new_indices, map->brush_tree.indices, (size_t)old_idx * sizeof(*new_indices));
    if (old_lbn) {
        memcpy(new_lbn, map->brush_tree.nodes, (size_t)old_lbn * sizeof(*new_lbn));
        for (i = 0; i < old_lbn; ++i)
            if (new_lbn[i].leafBrushCount > 0)
                new_lbn[i].data.leaf.brushes = new_indices + (map->brush_tree.nodes[i].data.leaf.brushes - map->brush_tree.indices);
    }
    if (old_sub) memcpy(new_submodels, map->leaves.submodels, (size_t)old_sub * sizeof(*new_submodels));

    /* Decode addon materials. */
    {
        size_t str_pos = mats_off + (size_t)nmats * 12;
        for (i = 0; i < nmats; ++i) {
            const uint8_t *rec = b + mats_off + 12 * i;
            const char *name = (const char *)(b + str_pos);
            size_t len = strlen(name);
            codol_collision_material_t *dst = new_mats + old_mats + i;
            if (!len || len >= sizeof(dst->material)) goto fail;
            memcpy(dst->material, name, len + 1);
            { uint32_t sf = cm_u32(rec + 4), cf = cm_u32(rec + 8);
              memcpy(&dst->surfaceFlags, &sf, 4); memcpy(&dst->contentFlags, &cf, 4); }
            str_pos += len + 1;
        }
    }

    /* Decode addon planes. */
    for (i = 0; i < nplanes; ++i) {
        codol_collision_plane_t *pl = new_planes + old_planes + i;
        float len = 0;
        pl->type = 3;
        for (j = 0; j < 3; ++j) {
            float n = cm_f32(b + planes_off + 20 * i + 4 * j);
            if (!isfinite(n)) goto fail;
            pl->normal[j] = n; len += n * n;
            if (n < 0) pl->signbits |= (uint8_t)(1u << j);
        }
        for (j = 0; j < 3; ++j)
            if (pl->normal[j] == 1 && pl->normal[(j + 1) % 3] == 0 && pl->normal[(j + 2) % 3] == 0)
                pl->type = (uint8_t)j;
        pl->dist = cm_f32(b + planes_off + 20 * i + 12);
        if (!isfinite(pl->dist) || fabsf(len - 1.0f) > 0.001f) goto fail;
    }

    /* Decode addon brush sides. */
    for (i = 0; i < nsides; ++i) {
        const uint8_t *sp = b + sides_off + 8 * i;
        uint32_t pref = cm_u32(sp);
        unsigned mat = cm_u16(sp + 4);
        codol_collision_side_t *dst = new_sides + old_sides + i;
        if (pref < planes_base || (pref - planes_base) % 20 || (pref - planes_base) / 20 >= nplanes) goto fail;
        if (mat >= nmats) goto fail;
        dst->plane = new_planes + old_planes + (pref - planes_base) / 20;
        dst->materialNum = old_mats + mat;
        dst->firstAdjacentSideOffset = sp[6];
        dst->edgeCount = sp[7];
    }
    if (nedges) memcpy(new_edges + old_edges, b + edges_off, nedges);

    /* Decode addon brushes. */
    for (i = 0; i < nbrushes; ++i) {
        const uint8_t *raw = b + br_off + 36 * i;
        const uint8_t *bnd = b + bnd_off + 24 * i;
        codol_collision_brush_t *dst = new_brushes + old_brushes + i;
        uint32_t edges = 0, contents = cm_u32(b + cnt_off + 4 * i);
        dst->numsides = cm_u16(raw);
#ifdef CODOL_SERVER
        dst->glassPieceIndex = (uint16_t)cm_u16(raw + 2);
        if (dst->glassPieceIndex > 1024) goto fail;
#endif
        if (dst->numsides > nsides - side_cur) goto fail;
        if (dst->numsides) {
            if (!cm_ref(cm_u32(raw + 4), side_cur * 8, &side_base, &have_side)) goto fail;
            dst->sides = new_sides + old_sides + side_cur;
        }
        for (j = 0; j < 6; ++j) {
            unsigned mat = cm_u16(raw + 12 + 2 * j);
            if (mat >= nmats) goto fail;
            dst->axialMaterialNum[j / 3][j % 3] = (int16_t)(old_mats + mat);
            dst->firstAdjacentSideOffsets[j / 3][j % 3] = raw[24 + j];
            dst->edgeCount[j / 3][j % 3] = raw[30 + j];
            edges += raw[30 + j];
        }
        for (j = 0; j < dst->numsides; ++j) edges += dst->sides[j].edgeCount;
        if (edges > nedges - edge_cur) goto fail;
        if (edges) {
            if (!cm_ref(cm_u32(raw + 8), edge_cur, &edge_base, &have_edge)) goto fail;
            dst->baseAdjacentSide = new_edges + old_edges + edge_cur;
        }
        if (!cm_bounds(bnd, dst->mins, dst->maxs)) goto fail;
        memcpy(&dst->contents, &contents, 4);
        side_cur += dst->numsides;
        edge_cur += edges;
    }

    /* Decode addon leafBrushNodes + brush indices (biased by old_brushes). */
    for (i = 0; i < pool_idx; ++i) {
        unsigned idx = cm_u16(b + lb_off + 2 * i);
        if (idx >= nbrushes) goto fail;
        new_indices[old_idx + i] = (uint16_t)(old_brushes + idx);
    }
    {
        size_t inline_pos = lbn_off + (size_t)nlbn * 20;
        for (i = 0; i < nlbn; ++i) {
            const uint8_t *p = b + lbn_off + 20 * i;
            codol_collision_brush_node_t *dst = new_lbn + old_lbn + i;
            uint32_t flags = cm_u32(p + 4);
            int cnt = cm_i16(p + 2);
            dst->axis = p[0];
            dst->leafBrushCount = (int16_t)cnt;
            memcpy(&dst->contents, &flags, 4);
            if (cnt > 0) {
                uint32_t ref = cm_u32(p + 8);
                if (ref == UINT32_MAX) {
                    dst->data.leaf.brushes = new_indices + old_idx + pool_idx + used_extra;
                    for (j = 0; j < (uint32_t)cnt; ++j) {
                        unsigned idx = cm_u16(b + inline_pos + 2 * j);
                        if (idx >= nbrushes) goto fail;
                        new_indices[old_idx + pool_idx + used_extra + j] = (uint16_t)(old_brushes + idx);
                    }
                    inline_pos += 2 * (size_t)cnt;
                    used_extra += (uint32_t)cnt;
                } else {
                    if ((uint32_t)cnt > pool_idx - used_pool ||
                        !cm_ref(ref, used_pool * 2, &lb_base, &have_lb))
                        goto fail;
                    dst->data.leaf.brushes = new_indices + old_idx + used_pool;
                    used_pool += (uint32_t)cnt;
                }
            } else {
                static const uint8_t zero[20] = {0};
                if (i == 0 && !memcmp(p, zero, 20)) continue;
                if (cnt < -1 || dst->axis > 2 || (cnt < 0 && i + 1 >= nlbn)) goto fail;
                dst->data.children.dist = cm_f32(p + 8);
                dst->data.children.range = cm_f32(p + 12);
                if (!isfinite(dst->data.children.dist) || !isfinite(dst->data.children.range) ||
                    dst->data.children.range < 0)
                    goto fail;
                for (j = 0; j < 2; ++j) {
                    unsigned off = cm_u16(p + 16 + 2 * j);
                    if (!off || off >= nlbn - i) goto fail;
                    dst->data.children.childOffset[j] = (uint16_t)off;
                }
            }
        }
    }

    /* Decode extra cmodels[old_sub..nsub-1]. */
    for (i = old_sub; i < nsub; ++i) {
        const uint8_t *p = b + cm_off + 72 * i;
        const uint8_t *lp = p + 32;
        codol_collision_submodel_t *m = new_submodels + i;
        uint32_t node = cm_u32(lp + 36), bc = cm_u32(lp + 4), tc = cm_u32(lp + 8);
        m->radius = cm_f32(p + 24);
        if (!isfinite(m->radius) || m->radius < 0 || !cm_bounds(p, m->mins, m->maxs) ||
            !cm_bounds(lp + 12, m->leaf.mins, m->leaf.maxs))
            goto fail;
        if (nlbn ? node >= nlbn : node != 0) goto fail;
        m->leaf.firstCollAabbIndex = 0;
        m->leaf.collAabbCount = 0;
        memcpy(&m->leaf.brushContents, &bc, 4);
        memcpy(&m->leaf.terrainContents, &tc, 4);
        m->leaf.leafBrushNode = (int)(old_lbn + node);
        m->leaf.cluster = -1;
    }

    /* Rebase BSP world node plane pointers before committing. */
    for (i = 0; i < map->brushes.node_count; ++i)
        map->brushes.nodes[i].plane = new_planes + (map->brushes.nodes[i].plane - map->brushes.planes);

    free(map->materials.materials); free(map->materials.name_references);
    map->materials.materials = new_mats; map->materials.name_references = new_mat_refs;
    map->materials.count = old_mats + nmats;

    free(map->brushes.planes); free(map->brushes.sides); free(map->brushes.edges); free(map->brushes.brush_storage);
    map->brushes.planes = new_planes; map->brushes.plane_count = old_planes + nplanes;
    map->brushes.sides = new_sides; map->brushes.side_count = old_sides + nsides;
    map->brushes.edges = new_edges; map->brushes.edge_count = old_edges + nedges;
    map->brushes.brush_storage = new_brush_storage; map->brushes.brushes = new_brushes;
    map->brushes.brush_count = old_brushes + nbrushes;

    free(map->brush_tree.nodes); free(map->brush_tree.indices);
    map->brush_tree.nodes = new_lbn; map->brush_tree.node_count = old_lbn + nlbn;
    map->brush_tree.indices = new_indices; map->brush_tree.index_count = total_idx;

    free(map->leaves.submodels);
    map->leaves.submodels = new_submodels; map->leaves.submodel_count = nsub;
    return 1;

fail:
    free(new_mats); free(new_mat_refs); free(new_planes); free(new_sides);
    free(new_edges); free(new_brush_storage); free(new_lbn); free(new_indices);
    free(new_submodels);
    return 0;
}

void CODOL_FreeCollisionMap(codol_collision_map_t *map)
{
    if (!map) return;
    CODOL_FreeCollisionMaterials(&map->materials);
    CODOL_FreeCollisionBrushes(&map->brushes);
    CODOL_FreeCollisionTerrain(&map->terrain);
    CODOL_FreeCollisionLeaves(&map->leaves);
    CODOL_FreeCollisionBrushTree(&map->brush_tree);
    CODOL_FreeMapEntities(&map->entities);
    CODOL_FreeCollisionStaticModels(&map->static_models);
    memset(map,0,sizeof(*map));
}
int CODOL_ReadCollisionMap(const codol_asset_t *collision,const codol_asset_t *world,
                           codol_collision_name_resolver_t resolver,void *context,
                           codol_collision_map_t *out)
{
    return CODOL_ReadCollisionMapResolved(collision,world,resolver,NULL,context,out);
}
int CODOL_ReadCollisionMapResolved(const codol_asset_t *collision,const codol_asset_t *world,
                           codol_collision_name_resolver_t resolver,
                           codol_collision_model_resolver_t model_resolver,void *context,
                           codol_collision_map_t *out)
{
    codol_collision_map_t map={0};
    codol_collision_layout_t layout;
    if (!out || !CODOL_ReadCollisionLayout(collision,&layout)) return 0;
    /* C1's loader matches the IW4 clipMap layout through dynEntCollList.
     * The following uint32 at 0xcc is checksum in IW4x's declaration (QA, the
     * MW3 form: 0xe8). Preserve the archive value; do not substitute the
     * configstring CRC. */
    {
        const uint8_t *c=collision->data+layout.checksum_offset;
        map.checksum=(uint32_t)c[0]|(uint32_t)c[1]<<8|(uint32_t)c[2]<<16|(uint32_t)c[3]<<24;
    }
    map.static_model_count=layout.sections[CODOL_COLL_STATIC_MODELS].count;
    if (!CODOL_ReadCollisionStaticModels(collision,model_resolver,context,&map.static_models) ||
        !CODOL_ReadWorldBrushes(collision,world,&map.brushes) ||
        !CODOL_ReadCollisionTerrain(collision,&map.terrain) ||
        !CODOL_ReadCollisionLeaves(collision,&map.leaves) ||
        !CODOL_ReadCollisionBrushTree(collision,&map.brush_tree) ||
        !CODOL_ReadCollisionMaterials(collision,resolver,context,&map.materials) ||
        /* A QA map_ents asset referenced from the clipMap is read by the zone-level caller. */
        (layout.map_entities!=SIZE_MAX && !CODOL_ReadCollisionMapEntities(collision,&map.entities))) {
        CODOL_FreeCollisionMap(&map); return 0;
    }
    CODOL_FreeCollisionMap(out); *out=map; return 1;
}
