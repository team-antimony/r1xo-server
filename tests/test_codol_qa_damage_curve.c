/* Tests for the QA damage-falloff curve, using curves from shipped QA weapons (common_mp.ff). */
#include "codol_qa_damage_curve.h"
#include <stdio.h>
#include <string.h>

static int failures;
#define CHECK(cond) do { if (!(cond)) { ++failures; printf("FAIL %s:%d %s\n", __FILE__, __LINE__, #cond); } } while (0)

static void put(uint8_t *w, const int damage[6], const float range[6])
{
    unsigned i;
    for (i = 0; i < 6; ++i) {
        uint32_t d = (uint32_t)damage[i], r;
        memcpy(&r, &range[i], 4);
        memcpy(w + CODOL_QA_DAMAGE_OFFSET + 4 * i, &d, 4);
        memcpy(w + CODOL_QA_DAMAGE_RANGE_OFFSET + 4 * i, &r, 4);
    }
}

int main(void)
{
    static uint8_t weapon[0xE28];
    codol_qa_damage_curve_t curve, untouched;
    static const int aa12_d[6] = {25, 20, 15, 10, 6, 6};
    static const float aa12_r[6] = {150, 151, 300, 351, 500, 600};
    static const int m4_d[6] = {33, 33, 33, 0, 0, 24};
    static const float m4_r[6] = {500, 501, 1600, 0, 0, 1601};
    static const int as50_d[6] = {99, 0, 0, 0, 0, 99};
    static const float as50_r[6] = {4000, 0, 0, 0, 0, 5000};
    static const int bad_d[6] = {30, 20, 0, 0, 0, 0};
    static const float bad_r[6] = {500, 400, 0, 0, 0, 0};

    put(weapon, aa12_d, aa12_r);
    CHECK(CODOL_QADamageCurveRead(weapon, sizeof(weapon), &curve) == 1);
    CHECK(curve.count == 6);
    CHECK(CODOL_QADamageForRange(&curve, 0.0f) == 25);
    CHECK(CODOL_QADamageForRange(&curve, 150.0f) == 25);
    CHECK(CODOL_QADamageForRange(&curve, 150.5f) == 22);  /* 25 -> 20 across the 150/151 step */
    CHECK(CODOL_QADamageForRange(&curve, 151.0f) == 20);
    CHECK(CODOL_QADamageForRange(&curve, 225.5f) == 17);  /* 20 -> 15 over 151..300 */
    CHECK(CODOL_QADamageForRange(&curve, 400.0f) == 8);   /* 10 -> 6 over 351..500 */
    CHECK(CODOL_QADamageForRange(&curve, 10000.0f) == 6);

    put(weapon, m4_d, m4_r);
    CHECK(CODOL_QADamageCurveRead(weapon, sizeof(weapon), &curve) == 1);
    CHECK(curve.count == 4);                               /* the two unused middle points are skipped */
    CHECK(CODOL_QADamageForRange(&curve, 1000.0f) == 33);
    CHECK(CODOL_QADamageForRange(&curve, 1600.5f) == 28);
    CHECK(CODOL_QADamageForRange(&curve, 3000.0f) == 24);

    put(weapon, as50_d, as50_r);
    CHECK(CODOL_QADamageCurveRead(weapon, sizeof(weapon), &curve) == 1);
    CHECK(curve.count == 2);
    CHECK(CODOL_QADamageForRange(&curve, 4500.0f) == 99);
    CHECK(CODOL_QADamageForRange(&curve, 9000.0f) == 99);

    {   /* riot shield: out-of-order ranges with constant damage are accepted as a flat curve */
        static const int shield_d[6] = {70, 0, 0, 0, 0, 70};
        static const float shield_r[6] = {60, 0, 0, 0, 0, 1};
        put(weapon, shield_d, shield_r);
        CHECK(CODOL_QADamageCurveRead(weapon, sizeof(weapon), &curve) == 1);
        CHECK(curve.count == 1);
        CHECK(CODOL_QADamageForRange(&curve, 30.0f) == 70);
        CHECK(CODOL_QADamageForRange(&curve, 500.0f) == 70);
    }

    memset(&untouched, 0x5a, sizeof(untouched));
    curve = untouched;
    put(weapon, bad_d, bad_r);                              /* decreasing range */
    CHECK(CODOL_QADamageCurveRead(weapon, sizeof(weapon), &curve) == 0);
    CHECK(!memcmp(&curve, &untouched, sizeof(curve)));
    memset(weapon, 0, sizeof(weapon));                      /* no used point */
    CHECK(CODOL_QADamageCurveRead(weapon, sizeof(weapon), &curve) == 0);
    CHECK(CODOL_QADamageCurveRead(weapon, 0xBCC, &curve) == 0); /* truncated asset */
    CHECK(CODOL_QADamageForRange(NULL, 10.0f) == 0);

    printf("%s (%d failure%s)\n", failures ? "FAILED" : "OK", failures, failures == 1 ? "" : "s");
    return failures != 0;
}
