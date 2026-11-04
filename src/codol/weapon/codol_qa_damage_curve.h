/* QA 3.3.3.3 weapon damage-falloff curve.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_QA_DAMAGE_CURVE_H
#define CODOL_QA_DAMAGE_CURVE_H
#include <stddef.h>
#include <stdint.h>
#pragma pack(push, 8)
/* A QA weapon asset (0xE28-byte struct, qa3333.exe loader sub_4915B0) carries six damage values (int32 at +0xBB4)
 * and six ranges (float at +0xBCC); 1.1.1.13 has a two-point damage/minDamage + max/min range model instead.
 * Shipped data: aa12 25/20/15/10/6/6 at 150/151/300/351/500/600; m4 33/33/33/0/0/24 at 500/501/1600/0/0/1601;
 * as50 99/0/0/0/0/99 at 4000/0/0/0/0/5000. A point whose range and damage are both 0 is unused, and points come
 * in x/x+1 pairs, which only matters if the curve is interpolated: between consecutive used points damage is
 * linear in distance (a pair makes a step), before the first point it is the first value, after the last the
 * last. The QA client never evaluates the curve (damage is server-side), so this interpolation is inferred
 * from the data, not traced from first-party server code. */
#define CODOL_QA_DAMAGE_POINTS 6u
#define CODOL_QA_DAMAGE_OFFSET 0xBB4u
#define CODOL_QA_DAMAGE_RANGE_OFFSET 0xBCCu
typedef struct {
    int damage[CODOL_QA_DAMAGE_POINTS];
    float range[CODOL_QA_DAMAGE_POINTS];
    unsigned count; /* used points, in order */
} codol_qa_damage_curve_t;
/* Read the curve from a QA weapon asset struct. 1 read, 0 malformed (no used point, negative or non-finite
 * values, ranges decreasing while damage varies); out is unchanged on failure. Out-of-order ranges with one
 * damage value (riot shield: 70 at 60, 70 at 1) read as a single flat point, since order cannot matter there. */
int CODOL_QADamageCurveRead(const uint8_t *weapon, size_t size, codol_qa_damage_curve_t *out);
/* Damage at a distance; truncates like the engine's cvttss2si. A curve with no points yields 0. */
int CODOL_QADamageForRange(const codol_qa_damage_curve_t *curve, float distance);
#pragma pack(pop)
#endif
