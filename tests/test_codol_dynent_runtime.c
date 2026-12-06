/* Unit test for the server-side clipmap dynamic-entity runtime.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
// clang-format off
#include "q_math.h"
#include "q_shared.h"
#include "server.h"
#include "cm_local.h"
// clang-format on
#include "codol_dynent_runtime.h"
#include "game/surfaceflags.h"
#include "qcommon_io.h"
#include "xassets/fx.h"
#include "xassets/xmodel.h"
#include <stdio.h>
#include <string.h>

clipMap_t cm;
static int test_effect_index;
static gentity_t test_event;
static int test_event_count;

/* The runtime only needs oriented bounds from these engine entry points. */
int __cdecl XModelGetStaticBounds(XModel *model, float (*axis)[3], float *mins,
                                  float *maxs) {
  (void)axis;
  VectorCopy(model->mins, mins);
  VectorCopy(model->maxs, maxs);
  return 1;
}

void __cdecl QuatToAxis(const float *quat, vec3_t axis[3]) {
  (void)quat;
  VectorClear(axis[0]);
  VectorClear(axis[1]);
  VectorClear(axis[2]);
  axis[0][0] = 1.0f;
  axis[1][1] = 1.0f;
  axis[2][2] = 1.0f;
}

void __cdecl AxisToAngles(vec3_t axis[3], vec3_t angles) {
  (void)axis;
  VectorClear(angles);
}

void QDECL Com_DPrintf(conChannel_t channel, const char *fmt, ...) {
  (void)channel;
  (void)fmt;
}

/* Static-world visibility is provided by CM_BoxTrace in the server. */
static int test_los_blocked;
void CM_BoxTrace(trace_t *results, const vec3_t start, const vec3_t end,
                 const vec3_t mins, const vec3_t maxs, clipHandle_t model,
                 int brushmask) {
  (void)start;
  (void)end;
  (void)mins;
  (void)maxs;
  (void)model;
  (void)brushmask;
  memset(results, 0, sizeof(*results));
  results->fraction = test_los_blocked ? 0.5f : 1.0f;
}
int G_FindConfigstringIndex(const char *name, int first, int max, int create,
                            const char *label) {
  (void)name;
  (void)first;
  (void)max;
  (void)create;
  (void)label;
  return test_effect_index;
}
int CODOL_RegisterExtraServerEffect(const char *name, int create) {
  (void)name;
  (void)create;
  return 0;
}
gentity_t *G_TempEntity(const float *origin, int event) {
  (void)origin;
  (void)event;
  memset(&test_event, 0, sizeof(test_event));
  ++test_event_count;
  return &test_event;
}

static int failures;
static void check(int condition, const char *what) {
  if (!condition) {
    fprintf(stderr, "FAIL: %s\n", what);
    ++failures;
  }
}

static XModel test_model;
static FxEffectDef test_effect;
static int test_effect_index;
static gentity_t test_event;
static int test_event_count;

static void reset_world(int type, int health) {
  static DynEntityDef def;
  memset(&cm, 0, sizeof(cm));
  memset(&def, 0, sizeof(def));
  memset(&test_model, 0, sizeof(test_model));
  memset(&test_effect, 0, sizeof(test_effect));
  test_effect.name = "test/fx";
  test_model.mins[0] = -10.0f;
  test_model.mins[1] = -10.0f;
  test_model.mins[2] = 0.0f;
  test_model.maxs[0] = 10.0f;
  test_model.maxs[1] = 10.0f;
  test_model.maxs[2] = 20.0f;
  def.xModel = &test_model;
  def.type = type;
  def.health = health;
  def.contents = CONTENTS_SOLID;
  def.destroyFx = &test_effect;
  def.quat[3] = 1.0f;
  cm.dynEntCount[0] = 1;
  cm.dynEntDefList[0] = &def;
  check(CODOL_DynEntRuntimeInit() == 1, "runtime init");
}

static void reset_brush_world(void) {
  static DynEntityDef def;
  static cbrush_t brushes[2];
  memset(&cm, 0, sizeof(cm));
  memset(&def, 0, sizeof(def));
  memset(brushes, 0, sizeof(brushes));
  brushes[1].mins[0] = -10.0f;
  brushes[1].mins[1] = -10.0f;
  brushes[1].mins[2] = 0.0f;
  brushes[1].maxs[0] = 10.0f;
  brushes[1].maxs[1] = 10.0f;
  brushes[1].maxs[2] = 20.0f;
  def.type = 1;
  def.brushModel = 1;
  def.physicsBrushModel = 0;
  def.contents = CONTENTS_SOLID;
  def.quat[3] = 1.0f;
  cm.brushes = brushes;
  cm.numBrushes = 2;
  cm.dynEntCount[1] = 1;
  cm.dynEntDefList[1] = &def;
  check(CODOL_DynEntRuntimeInit() == 1, "brush runtime init");
}

static void check_trace_hit(float expected_fraction, int expected_type) {
  trace_t trace;
  const float start[3] = {-100.0f, 0.0f, 10.0f};
  const float end[3] = {100.0f, 0.0f, 10.0f};
  const float zero[3] = {0.0f, 0.0f, 0.0f};
  memset(&trace, 0, sizeof(trace));
  trace.fraction = 1.0f;
  CODOL_DynEntTrace(&trace, start, end, zero, zero, CONTENTS_SOLID);
  check(trace.fraction > expected_fraction - 0.001f &&
            trace.fraction < expected_fraction + 0.001f,
        "trace fraction");
  check(trace.hitType == expected_type, "trace hit type");
  check(trace.normal[0] == -1.0f && trace.normal[1] == 0.0f,
        "trace entry normal");
}

int main(void) {
  trace_t trace;
  const float zero[3] = {0.0f, 0.0f, 0.0f};
  const float start[3] = {-100.0f, 0.0f, 10.0f};
  const float end[3] = {100.0f, 0.0f, 10.0f};
  const float blast[3] = {0.0f, 0.0f, 10.0f};
  const float far_blast[3] = {0.0f, 0.0f, 100.0f};
  const float side_blast[3] = {0.0f, 0.0f, 60.0f};

  reset_world(2, 20);
  check_trace_hit(0.45f, TRACE_HITTYPE_DYNENT_MODEL);

  reset_brush_world();
  check_trace_hit(0.45f, TRACE_HITTYPE_DYNENT_BRUSH);

  reset_world(2, 20);
  test_effect_index = 42;
  test_event_count = 0;
  memset(&trace, 0, sizeof(trace));
  trace.fraction = 0.45f;
  trace.hitType = TRACE_HITTYPE_DYNENT_MODEL;
  trace.hitId = 0;
  check(CODOL_DynEntBulletDamage(&trace, 15) == 1, "bullet applies damage");
  check(CODOL_DynEntBulletDamage(&trace, 15) == 1, "bullet destroys");
  check(test_event_count == 1 && test_event.s.eventParm == 42,
        "destroy broadcasts the authored effect");
  memset(&trace, 0, sizeof(trace));
  trace.fraction = 1.0f;
  CODOL_DynEntTrace(&trace, start, end, zero, zero, CONTENTS_SOLID);
  check(trace.fraction == 1.0f, "destroyed entity stops colliding");

  reset_world(1, 100);
  memset(&trace, 0, sizeof(trace));
  trace.fraction = 0.45f;
  trace.hitType = TRACE_HITTYPE_DYNENT_MODEL;
  trace.hitId = 0;
  check(CODOL_DynEntBulletDamage(&trace, 10) == 0,
        "movable clutter is not destructible");

  reset_world(2, 20);
  check(CODOL_DynEntRadiusDamage(blast, NULL, 40.0f, 10.0f, 30.0f, NULL, 0) ==
            1,
        "splash damages dynent");
  memset(&trace, 0, sizeof(trace));
  trace.fraction = 1.0f;
  CODOL_DynEntTrace(&trace, start, end, zero, zero, CONTENTS_SOLID);
  check(trace.fraction == 1.0f, "splash destroy removes collision");

  reset_world(2, 20);
  check(CODOL_DynEntRadiusDamage(far_blast, NULL, 40.0f, 10.0f, 30.0f, NULL,
                                 0) == 0,
        "splash respects radius");
  reset_world(2, 20);
  test_los_blocked = 1;
  check(CODOL_DynEntRadiusDamage(side_blast, NULL, 40.0f, 10.0f, 60.0f, NULL,
                                 0) == 0,
        "splash requires static-world line of sight");
  test_los_blocked = 0;
  check(CODOL_DynEntRadiusDamage(side_blast, NULL, 40.0f, 10.0f, 60.0f, NULL,
                                 0) == 1,
        "splash damages through visible space");

  /* Regression checks for retail 3.19 dynent trace semantics:
   * 1. Box/capsule traces (e.g. PM_UpdateStance) ignore category-0 models. */
  {
    const float pmin[3] = {-15.0f, -15.0f, 0.0f};
    const float pmax[3] = {15.0f, 15.0f, 70.0f};
    const float pos[3] = {0.0f, 0.0f, 5.0f};
    reset_world(1, 0);
    memset(&trace, 0, sizeof(trace));
    trace.fraction = 1.0f;
    CODOL_DynEntTrace(&trace, pos, pos, pmin, pmax, CONTENTS_SOLID);
    check(trace.fraction == 1.0f && !trace.startsolid,
          "box trace ignores category-0 dynent models");
  }

  /* 2. def->contents == 0 is non-solid (never synthesized as CONTENTS_SOLID). */
  {
    reset_world(2, 20);
    cm.dynEntDefList[0][0].contents = 0;
    memset(&trace, 0, sizeof(trace));
    trace.fraction = 1.0f;
    CODOL_DynEntTrace(&trace, start, end, zero, zero, CONTENTS_SOLID);
    check(trace.fraction == 1.0f, "zero-contents dynent does not collide");
  }

  /* 3. Negative-direction sweep onto brush top returns +Z normal and 0.125
   * backoff, and a zero-length stance check flush on top is not startsolid. */
  {
    const float pmin[3] = {-15.0f, -15.0f, 0.0f};
    const float pmax[3] = {15.0f, 15.0f, 70.0f};
    const float hi_start[3] = {0.0f, 0.0f, 40.0f};
    const float hi_end[3] = {0.0f, 0.0f, 0.0f};
    const float flush[3] = {0.0f, 0.0f, 20.0f};
    float landed_z;
    reset_brush_world();
    memset(&trace, 0, sizeof(trace));
    trace.fraction = 1.0f;
    CODOL_DynEntTrace(&trace, hi_start, hi_end, pmin, pmax, CONTENTS_SOLID);
    check(trace.hitType == TRACE_HITTYPE_DYNENT_BRUSH && !trace.startsolid,
          "downward box sweep hits brush dynent");
    check(trace.normal[0] == 0.0f && trace.normal[1] == 0.0f &&
              trace.normal[2] == 1.0f,
          "downward sweep entry normal points +Z");
    landed_z = hi_start[2] + (hi_end[2] - hi_start[2]) * trace.fraction;
    check(landed_z > 20.12f && landed_z < 20.13f,
          "downward sweep backs off by 0.125");
    memset(&trace, 0, sizeof(trace));
    trace.fraction = 1.0f;
    CODOL_DynEntTrace(&trace, flush, flush, pmin, pmax, CONTENTS_SOLID);
    check(trace.fraction == 1.0f && !trace.startsolid,
          "flush zero-length stance check on brush top is not startsolid");
  }

  CODOL_DynEntRuntimeShutdown();
  return failures ? 1 : 0;
}
