/* Server-side clipmap dynamic-entity runtime.
 *
 * The map loader already reproduces the 92-byte definitions and zero-filled
 * 32/12/20-byte runtime arrays. This module turns the model/brush definitions
 * into the small amount the dedicated server needs: a world-space AABB, a
 * health pool and an active flag.
 *
 * Retail 3.19 (cod319_1649370_unpacked.exe 0x46E780 -> 0x4BB670 -> 0x4BB340 ->
 * 0x4BE0C0) never traces category-0 DYNENT_DRAW_MODEL clutter on box/capsule
 * traces (PM_playerTrace / stance checks) and never synthesizes CONTENTS_SOLID
 * when def->contents == 0. Point traces (bullets/LOS) still test both
 * categories so destructible dynents take damage; box/capsule traces only test
 * category-1 brush dynents with matching def->contents. Cosmetic client state
 * (DObj, effects, pieces) remains the client's.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
// clang-format off
#include "q_math.h"
#include "q_shared.h"
#include "server.h"
#include "bg.h"
#include "game/surfaceflags.h"
#include "cm_local.h"
// clang-format on
#include "codol_dynent_runtime.h"
#include "codol_events.h"
#include "qcommon_io.h"
#include "xassets/fx.h"
#include "xassets/xmodel.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

extern int G_FindConfigstringIndex(const char *name,int first,int max,int create,
    const char *label);
extern gentity_t *G_TempEntity(const float *origin,int event);
extern void __cdecl CM_TransformedBoxTraceRotated(
    trace_t *results, const float *start, const float *end, const float *mins,
    const float *maxs, unsigned int model, int brushmask, const float *origin,
    const float (*matrix)[3]);

typedef struct {
  const DynEntityDef *def;
  vec3_t axis[3];
  float mins[3];
  float maxs[3];
  int health;
  int max_health;
  uint16_t submodel;
  qboolean has_submodel;
  qboolean active;
  qboolean damageable;
} dynent_runtime_entry_t;

static dynent_runtime_entry_t *runtime_entries[2];
static unsigned runtime_count[2];
static qboolean runtime_ready;

static qboolean finite3(const float *v) {
  return isfinite(v[0]) && isfinite(v[1]) && isfinite(v[2]);
}

static void free_runtime(void) {
  unsigned category;
  for (category = 0; category < 2; ++category) {
    free(runtime_entries[category]);
    runtime_entries[category] = NULL;
    runtime_count[category] = 0;
  }
  runtime_ready = qfalse;
}

void CODOL_DynEntRuntimeShutdown(void) { free_runtime(); }

/* A dyn_brushmodel record's brushModel is a submodel index: retail 3.19
 * DynEnt_ClipMoveTrace (0x4BE0C0) hands *(u16 *)(def + 36) to the brush-model
 * trace (0x6682E0 -> 0x667F00), which indexes cm.cmodels. Resolve against
 * cm.cmodels first (physicsBrushModel as the second candidate). cm.brushes is
 * kept only as a fallback for records that do not name a valid submodel. */
static qboolean dynent_brush_bounds(const DynEntityDef *def, float *mins,
                                    float *maxs, uint16_t *submodel_out,
                                    qboolean *has_submodel_out) {
  unsigned index;
  if (submodel_out)
    *submodel_out = 0;
  if (has_submodel_out)
    *has_submodel_out = qfalse;
  if (!def)
    return qfalse;
  if (cm.cmodels) {
    index = def->brushModel;
    if (index > 0 && index < cm.numSubModels) {
      VectorCopy(cm.cmodels[index].mins, mins);
      VectorCopy(cm.cmodels[index].maxs, maxs);
      if (submodel_out)
        *submodel_out = (uint16_t)index;
      if (has_submodel_out)
        *has_submodel_out = qtrue;
      return qtrue;
    }
    index = def->physicsBrushModel;
    if (index > 0 && index < cm.numSubModels) {
      VectorCopy(cm.cmodels[index].mins, mins);
      VectorCopy(cm.cmodels[index].maxs, maxs);
      if (submodel_out)
        *submodel_out = (uint16_t)index;
      if (has_submodel_out)
        *has_submodel_out = qtrue;
      return qtrue;
    }
  }
  if (cm.brushes) {
    index = def->brushModel;
    if (index < cm.numBrushes) {
      VectorCopy(cm.brushes[index].mins, mins);
      VectorCopy(cm.brushes[index].maxs, maxs);
      return qtrue;
    }
    index = def->physicsBrushModel;
    if (index < cm.numBrushes) {
      VectorCopy(cm.brushes[index].mins, mins);
      VectorCopy(cm.brushes[index].maxs, maxs);
      return qtrue;
    }
  }
  return qfalse;
}

static void rotated_local_aabb(const float *local_mins, const float *local_maxs,
                               const float *origin, const vec3_t axis[3],
                               float *out_mins, float *out_maxs) {
  int c, j;
  for (j = 0; j < 3; ++j) {
    out_mins[j] = 1e30f;
    out_maxs[j] = -1e30f;
  }
  for (c = 0; c < 8; ++c) {
    float lx = (c & 1) ? local_maxs[0] : local_mins[0];
    float ly = (c & 2) ? local_maxs[1] : local_mins[1];
    float lz = (c & 4) ? local_maxs[2] : local_mins[2];
    for (j = 0; j < 3; ++j) {
      float w = origin[j] + lx * axis[0][j] + ly * axis[1][j] + lz * axis[2][j];
      if (w < out_mins[j])
        out_mins[j] = w;
      if (w > out_maxs[j])
        out_maxs[j] = w;
    }
  }
}
int CODOL_DynEntRuntimeInit(void) {
  unsigned category, index;
  free_runtime();
  for (category = 0; category < 2; ++category) {
    runtime_count[category] = cm.dynEntCount[category];
    if (!runtime_count[category])
      continue;
    if (!cm.dynEntDefList[category] || runtime_count[category] > 0xffffu)
      return 0;
    runtime_entries[category] = (dynent_runtime_entry_t *)calloc(
        runtime_count[category], sizeof(*runtime_entries[category]));
    if (!runtime_entries[category]) {
      free_runtime();
      return 0;
    }
    for (index = 0; index < runtime_count[category]; ++index) {
      const DynEntityDef *def = cm.dynEntDefList[category] + index;
      dynent_runtime_entry_t *entry = runtime_entries[category] + index;
      vec3_t axis[3];
  (void)axis;
      float local_mins[3], local_maxs[3];
      int b;
      entry->def = def;
      entry->max_health = def->health;
      entry->health = def->health;
      /* Type 1 is movable clutter; 2 and 3 are destructible. */
      entry->damageable = (def->type == 2 || def->type == 3) && def->health > 0;
      QuatToAxis(def->quat, entry->axis);
      if (category == 0) {
        XModel *model = def->xModel;
        if (!model)
          continue;
        if (XModelGetStaticBounds(model, entry->axis, local_mins, local_maxs)) {
          /* XModelGetStaticBounds already applies the axis. */
        } else {
          VectorCopy(model->mins, local_mins);
          VectorCopy(model->maxs, local_maxs);
        }
        if (!finite3(local_mins) || !finite3(local_maxs))
          continue;
        for (b = 0; b < 3; ++b) {
          entry->mins[b] = local_mins[b] + def->origin[b];
          entry->maxs[b] = local_maxs[b] + def->origin[b];
          if (entry->mins[b] > entry->maxs[b]) {
            float t = entry->mins[b];
            entry->mins[b] = entry->maxs[b];
            entry->maxs[b] = t;
          }
        }
      } else {
        if (!dynent_brush_bounds(def, local_mins, local_maxs, &entry->submodel,
                                 &entry->has_submodel))
          continue;
        if (!finite3(local_mins) || !finite3(local_maxs))
          continue;
        /* Retail 3.19 (0x4BE030 / 0x4BE0C0 -> 0x6682E0) transforms brush
         * dynents by QuatToAxis(def->quat) around def->origin. Compute the
         * rotated world-space AABB for broadphase and radius-damage queries. */
        rotated_local_aabb(local_mins, local_maxs, def->origin, entry->axis,
                           entry->mins, entry->maxs);
      }
      entry->active = qtrue;
    }
  }
  runtime_ready = qtrue;
#ifdef CODOL_DEBUG_BUILD
  Com_Printf(CON_CHANNEL_SERVER,
             "CoDOL dynent runtime: %u model, %u brush entities\n",
             runtime_count[0], runtime_count[1]);
#endif
  return 1;
}

/* Swept point against an expanded AABB, the same Minkowski box the engine
 * uses for a moving player box. Returns the fraction and entry normal. */
#define DYNENT_SURFACE_CLIP_EPSILON 0.125f

static qboolean sweep_aabb(const float *start, const float *end,
                           const float *mins, const float *maxs,
                           const float *bmin, const float *bmax,
                           float *out_fraction, float *out_normal,
                           qboolean *out_startsolid) {
  float enter_raw = -1.0f, enter_backed = 0.0f, leave = 1.0f;
  int axis = -1, i;
  *out_fraction = 1.0f;
  *out_startsolid = qfalse;
  out_normal[0] = out_normal[1] = out_normal[2] = 0.0f;
  for (i = 0; i < 3; ++i) {
    float lo = bmin[i] - maxs[i];
    float hi = bmax[i] - mins[i];
    float s = start[i];
    float d = end[i] - s;
    if (fabsf(d) < 1e-6f) {
      if (s <= lo || s >= hi)
        return qfalse;
      continue;
    }
    if (s > lo && s < hi) {
      float t_leave = (d > 0.0f) ? (hi - s) / d : (lo - s) / d;
      if (t_leave < leave)
        leave = t_leave;
      if (enter_raw > leave)
        return qfalse;
      continue;
    }
    {
      float t_raw, t_backed, t_leave, n;
      if (s <= lo) {
        if (d <= 0.0f)
          return qfalse;
        t_raw = (lo - s) / d;
        t_backed = ((lo - s) - DYNENT_SURFACE_CLIP_EPSILON) / d;
        t_leave = (hi - s) / d;
        n = -1.0f;
      } else {
        if (d >= 0.0f)
          return qfalse;
        t_raw = (hi - s) / d;
        t_backed = ((s - hi) - DYNENT_SURFACE_CLIP_EPSILON) / (-d);
        t_leave = (lo - s) / d;
        n = 1.0f;
      }
      if (t_raw > enter_raw) {
        enter_raw = t_raw;
        enter_backed = t_backed;
        axis = i;
        out_normal[0] = out_normal[1] = out_normal[2] = 0.0f;
        out_normal[i] = n;
      }
      if (t_leave < leave)
        leave = t_leave;
      if (enter_raw > leave)
        return qfalse;
    }
  }
  if (axis < 0) {
    *out_startsolid = qtrue;
    *out_fraction = 0.0f;
    return qtrue;
  }
  if (enter_raw >= 1.0f)
    return qfalse;
  if (enter_backed < 0.0f)
    enter_backed = 0.0f;
  *out_fraction = enter_backed;
  return qtrue;
}

void CODOL_DynEntTrace(trace_t *trace, const float *start, const float *end,
                       const float *mins, const float *maxs, int contentmask) {
  unsigned category, index, first_category;
  qboolean is_box;
  if (!trace || !runtime_ready || trace->fraction <= 0.0f)
    return;
  is_box = (mins && maxs &&
            (fabsf(maxs[0] - mins[0]) + fabsf(maxs[1] - mins[1]) +
                 fabsf(maxs[2] - mins[2]) >
             0.0f))
               ? qtrue
               : qfalse;
  first_category = is_box ? 1u : 0u;
  for (category = first_category; category < 2u; ++category) {
    for (index = 0; index < runtime_count[category]; ++index) {
      dynent_runtime_entry_t *entry = runtime_entries[category] + index;
      float fraction, normal[3];
      qboolean startsolid;
      int contents;
      if (!entry->active)
        continue;
      if (category == 1u && entry->has_submodel) {
        float pad_mins[3], pad_maxs[3], prev_frac;
        unsigned char prev_startsolid;
        int b;
        if (is_box) {
          contents = entry->def->contents;
          if (!contents)
            continue;
          if (contentmask && !(contents & contentmask))
            continue;
        }
        for (b = 0; b < 3; ++b) {
          pad_mins[b] = entry->mins[b] - 1.0f;
          pad_maxs[b] = entry->maxs[b] + 1.0f;
        }
        if (!sweep_aabb(start, end, mins ? mins : vec3_origin,
                        maxs ? maxs : vec3_origin, pad_mins, pad_maxs,
                        &fraction, normal, &startsolid))
          continue;
        if (!startsolid && fraction > trace->fraction)
          continue;
        prev_frac = trace->fraction;
        prev_startsolid = trace->startsolid;
        CM_TransformedBoxTraceRotated(
            trace, start, end, mins ? mins : vec3_origin,
            maxs ? maxs : vec3_origin, (unsigned int)entry->submodel,
            contentmask, entry->def->origin, (const float (*)[3])entry->axis);
        if (trace->fraction < prev_frac ||
            (!prev_startsolid && trace->startsolid)) {
          trace->hitType = TRACE_HITTYPE_DYNENT_BRUSH;
          trace->hitId = (uint16_t)index;
          if (trace->fraction <= 0.0f)
            return;
        }
        continue;
      }
      contents = entry->def->contents;
      if (!contents)
        continue;
      if (contentmask && !(contents & contentmask))
        continue;
      if (!sweep_aabb(start, end, mins ? mins : vec3_origin,
                      maxs ? maxs : vec3_origin, entry->mins, entry->maxs,
                      &fraction, normal, &startsolid))
        continue;
      if (fraction > trace->fraction ||
          (fraction == trace->fraction && !startsolid))
        continue;
      trace->fraction = fraction;
      trace->normal[0] = normal[0];
      trace->normal[1] = normal[1];
      trace->normal[2] = normal[2];
      trace->hitType = category == 0 ? TRACE_HITTYPE_DYNENT_MODEL
                                     : TRACE_HITTYPE_DYNENT_BRUSH;
      trace->hitId = (uint16_t)index;
      trace->startsolid = startsolid ? 1 : 0;
      trace->allsolid = startsolid ? 1 : 0;
      if (fraction <= 0.0f)
        return;
    }
  }
}

static dynent_runtime_entry_t *entry_for_trace(const trace_t *trace,
                                               unsigned *category_out) {
  unsigned category, index;
  if (!runtime_ready || !trace || trace->fraction >= 1.0f)
    return NULL;
  if (trace->hitType == TRACE_HITTYPE_DYNENT_MODEL)
    category = 0;
  else if (trace->hitType == TRACE_HITTYPE_DYNENT_BRUSH)
    category = 1;
  else
    return NULL;
  index = trace->hitId;
  if (index >= runtime_count[category])
    return NULL;
  if (category_out)
    *category_out = category;
  return runtime_entries[category] + index;
}

/* Resolve a map effect name to the client's configstring effect slot without
 * creating a new asset at runtime. Effects loaded with the clipmap are already
 * in the low bank or the extra server pool. */
static int dynent_effect_index(const char *name) {
  int index;
  if (!name || !*name)
    return 0;
  index = G_FindConfigstringIndex(name, 0x63e, 100, 0, NULL);
  if (index > 0)
    return index;
  return CODOL_RegisterExtraServerEffect(name, 0);
}

/* EV_PLAY_FX is the client-visible half of destruction. The model/piece state
 * itself lives in the client's copy of the clipmap; this only broadcasts the
 * authored destroy effect at the entity origin and orientation. */
static void dynent_notify_destroy(const dynent_runtime_entry_t *entry) {
  FxEffectDef *fx;
  gentity_t *event;
  vec3_t axis[3], angles;
  int effect;
  if (!entry || !entry->def || !(fx = entry->def->destroyFx) || !fx->name)
    return;
  effect = dynent_effect_index(fx->name);
  if (effect <= 0)
    return;
  event = G_TempEntity(entry->def->origin, EV_PLAY_FX);
  if (!event)
    return;
  event->s.eventParm = effect;
  QuatToAxis(entry->def->quat, axis);
  AxisToAngles(axis, angles);
  VectorCopy(angles, event->s.lerp.apos.trBase);
}

/* Explosion visibility uses the static world only (dynamic entities are not
 * recursively traced here), the same role CanDamage's world trace plays. */
static qboolean dynent_visible(const float *origin, const float *target) {
  trace_t trace;
  vec3_t zero = {0.0f, 0.0f, 0.0f};
  CM_BoxTrace(&trace, origin, target, zero, zero, 0,
              CONTENTS_SOLID | CONTENTS_CLIPSHOT);
  return trace.fraction >= 1.0f || trace.startsolid;
}

static int apply_damage(dynent_runtime_entry_t *entry, int damage) {
  if (!entry || !entry->active || !entry->damageable || damage <= 0)
    return 0;
  entry->health -= damage;
  if (entry->health <= 0) {
    entry->health = 0;
    entry->active = qfalse;
    dynent_notify_destroy(entry);
    Com_DPrintf(CON_CHANNEL_SERVER,
                "CoDOL dynent destroyed: type %d at (%.1f %.1f %.1f)\n",
                entry->def->type, entry->def->origin[0], entry->def->origin[1],
                entry->def->origin[2]);
  }
  return 1;
}

int CODOL_DynEntBulletDamage(const trace_t *trace, int damage) {
  dynent_runtime_entry_t *entry = entry_for_trace(trace, NULL);
  return apply_damage(entry, damage);
}

static float box_distance_squared(const float *point, const float *mins,
                                  const float *maxs) {
  float d2 = 0.0f;
  int i;
  for (i = 0; i < 3; ++i) {
    float d = 0.0f;
    if (point[i] < mins[i])
      d = mins[i] - point[i];
    else if (point[i] > maxs[i])
      d = point[i] - maxs[i];
    d2 += d * d;
  }
  return d2;
}

int CODOL_DynEntRadiusDamage(const float *origin, void *attacker,
                             float maxDamage, float minDamage, float radius,
                             void *ignore, int mod) {
  unsigned category, index;
  int hits = 0;
  (void)attacker;
  (void)ignore;
  (void)mod;
  if (!runtime_ready || !origin || !(radius > 0.0f))
    return 0;
  for (category = 0; category < 2; ++category) {
    for (index = 0; index < runtime_count[category]; ++index) {
      dynent_runtime_entry_t *entry = runtime_entries[category] + index;
      float center[3], distance, falloff, damage;
      if (!entry->active || !entry->damageable)
        continue;
      distance = sqrtf(box_distance_squared(origin, entry->mins, entry->maxs));
      if (distance > radius)
        continue;
      center[0] = (entry->mins[0] + entry->maxs[0]) * 0.5f;
      center[1] = (entry->mins[1] + entry->maxs[1]) * 0.5f;
      center[2] = (entry->mins[2] + entry->maxs[2]) * 0.5f;
      if (distance > 0.01f && !dynent_visible(origin, center))
        continue;
      falloff = 1.0f - distance / radius;
      damage = minDamage + falloff * (maxDamage - minDamage);
      if (damage <= 0.0f)
        continue;
      if (apply_damage(entry, (int)damage))
        ++hits;
    }
  }
  if (hits > 0 && isfinite(radius) && radius > 0.0f && isfinite(maxDamage) &&
      maxDamage > 0.0f) {
    gentity_t *ev = G_TempEntity(origin, CODOL_EV_RADIUSDAMAGE);
    if (ev) {
      int dmin = (isfinite(minDamage) && minDamage > 0.0f) ? (int)minDamage : 0;
      int dmax = (int)maxDamage;
      if (dmax < dmin)
        dmax = dmin;
      ev->s.lerp.u.radiusDamage.range = radius;
      ev->s.lerp.u.radiusDamage.damageMin = dmin;
      ev->s.lerp.u.radiusDamage.damageMax = dmax;
    }
  }
  return hits;
}
