/* QA 3.3.3.3 weapon damage-falloff curve. See codol_qa_damage_curve.h.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_qa_damage_curve.h"
#include <math.h>
#include <string.h>

static int32_t read_i32(const uint8_t *p)
{
    return (int32_t)((uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24);
}

static float read_f32(const uint8_t *p)
{
    uint32_t bits = (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
    float value;
    memcpy(&value, &bits, sizeof(value));
    return value;
}

int CODOL_QADamageCurveRead(const uint8_t *weapon, size_t size, codol_qa_damage_curve_t *out)
{
    codol_qa_damage_curve_t curve;
    unsigned i;
    int ordered = 1, constant = 1;
    if (!weapon || !out || size < CODOL_QA_DAMAGE_RANGE_OFFSET + 4 * CODOL_QA_DAMAGE_POINTS) return 0;
    memset(&curve, 0, sizeof(curve));
    for (i = 0; i < CODOL_QA_DAMAGE_POINTS; ++i) {
        int damage = read_i32(weapon + CODOL_QA_DAMAGE_OFFSET + 4 * i);
        float range = read_f32(weapon + CODOL_QA_DAMAGE_RANGE_OFFSET + 4 * i);
        if (damage < 0 || !isfinite(range) || range < 0.0f) return 0;
        if (damage == 0 && range == 0.0f) continue; /* unused point */
        if (curve.count && range < curve.range[curve.count - 1]) ordered = 0;
        if (curve.count && damage != curve.damage[0]) constant = 0;
        curve.damage[curve.count] = damage;
        curve.range[curve.count] = range;
        ++curve.count;
    }
    if (!curve.count) return 0;
    /* The riot shield ships 70 at 60 and 70 at 1: point order cannot matter for a flat curve. */
    if (!ordered) {
        if (!constant) return 0;
        curve.count = 1;
    }
    *out = curve;
    return 1;
}

int CODOL_QADamageForRange(const codol_qa_damage_curve_t *curve, float distance)
{
    unsigned i;
    if (!curve || !curve->count) return 0;
    if (!(distance > curve->range[0])) return curve->damage[0];
    for (i = 1; i < curve->count; ++i) {
        float lo = curve->range[i - 1], hi = curve->range[i];
        if (distance <= hi) {
            float frac = hi > lo ? (distance - lo) / (hi - lo) : 1.0f;
            float value = (float)curve->damage[i - 1] + (float)(curve->damage[i] - curve->damage[i - 1]) * frac;
            return (int)value;
        }
    }
    return curve->damage[curve->count - 1];
}
