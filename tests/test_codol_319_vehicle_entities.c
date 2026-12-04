/* Standalone 32-bit unit test for 3.19 vehicle (eType 15), helicopter (eType 13),
 * and plane (eType 14, hint==2 trailing fields) full & delta snapshot serialization.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_319_entities.h"
#include "codol_delta.h"
#include <assert.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>

static uint32_t f2u(float f)
{
    uint32_t u;
    memcpy(&u, &f, 4);
    return u;
}

static void set_field(codol_319_entity_t *e, unsigned offset, uint32_t val)
{
    int idx = CODOL_319EntityFieldAt(e->etype, offset);
    assert(idx >= 0);
    e->field[idx] = val;
}

static unsigned read_gap(codol_msg_t *r)
{
    unsigned d = 1;
    if (CODOL_ReadBits(r, 1))
        return 1;
    for (;;) {
        unsigned run = CODOL_ReadBits(r, 3);
        d += run;
        if (run < 7)
            return d;
    }
}

static uint32_t read_float_code0(codol_msg_t *r, uint32_t old)
{
    unsigned b0 = CODOL_ReadBits(r, 1);
    unsigned b1 = CODOL_ReadBits(r, 1);
    if (!b0 && !b1) return 0;
    if (!b0 && b1) return 0x80000000u;
    return CODOL_ReadLong(r) ^ old;
}

static uint32_t read_uint_bits(codol_msg_t *r, unsigned n, uint32_t old)
{
    uint32_t mask = (n == 32) ? 0xFFFFFFFFu : ((1u << n) - 1u);
    uint32_t x = 0;
    unsigned low = n & 7u, shift;
    if (!CODOL_ReadBits(r, 1))
        return 0;
    if (low)
        x |= CODOL_ReadBits(r, low);
    for (shift = low; shift < n; shift += 8)
        x |= CODOL_ReadByte(r) << shift;
    return (x ^ (old & mask)) & mask;
}

/* Verify full + delta round-trip of eType 13 (helicopter), eType 14 (plane w/ hint==2),
 * and eType 15 (vehicle: RC-XD / disposal_robot_mp). */
int main(void)
{
    static uint8_t buf[8192];
    const float center[3] = { 12.65f, 460.6f, -14.0f };
    codol_319_entity_t list0[3], list1[3];
    codol_msg_t msg;
    unsigned counts[4] = {0, 0, 0, 0};

    memset(list0, 0, sizeof(list0));

    /* 0: eType 13 (ET_HELICOPTER: cobra_mp / pavelow_mp) */
    list0[0].number = 40;
    list0[0].etype = 13;
    list0[0].server_time = 10000;
    set_field(&list0[0], 24, f2u(512.0f));
    set_field(&list0[0], 28, f2u(-128.0f));
    set_field(&list0[0], 32, f2u(900.0f));
    set_field(&list0[0], 88, (3u << 4) | 1u);     /* vid=3 (cobra_mp), instance=1 */
    set_field(&list0[0], 232, 412u);              /* visual model id */
    set_field(&list0[0], 216, 85u);               /* turret weapon */
    set_field(&list0[0], 96, f2u(5.0f));          /* bodyPitch */
    set_field(&list0[0], 100, f2u(-3.0f));        /* bodyRoll */

    /* 1: eType 14 (ET_PLANE: UAV / Harrier / AC-130 with hint==2 rows 1..11) */
    list0[1].number = 41;
    list0[1].etype = 14;
    list0[1].server_time = 10000;
    set_field(&list0[1], 24, f2u(1200.0f));       /* hint 2, code -64 -> 0 */
    set_field(&list0[1], 28, f2u(-640.0f));       /* hint 2, code -63 -> 0 */
    set_field(&list0[1], 32, f2u(2200.0f));       /* hint 2, code -62 -> 0 */
    set_field(&list0[1], 156, 305u);              /* hint 2, 10-bit model */
    set_field(&list0[1], 12, 1u);                 /* hint 2, trType=1 */
    set_field(&list0[1], 88, 2u);                 /* hint 2, owner=2 */
    set_field(&list0[1], 92, 3u);                 /* non-hint-2 field past row 11 */

    /* 2: eType 15 (ET_VEHICLE: disposal_robot_mp / rc_car_medium_mp) */
    list0[2].number = 42;
    list0[2].etype = 15;
    list0[2].server_time = 10000;
    set_field(&list0[2], 24, f2u(120.0f));
    set_field(&list0[2], 28, f2u(340.0f));
    set_field(&list0[2], 32, f2u(16.0f));
    set_field(&list0[2], 88, (4u << 4) | 0u);     /* vid=4 (disposal_robot_mp), instance=0 */
    set_field(&list0[2], 232, 518u);              /* visual model id */
    set_field(&list0[2], 152, 2u);                /* vehicles animtree */
    set_field(&list0[2], 128, 12000u);            /* suspension travel*1000 */

    /* Full write must succeed with 0 skipped entities */
    CODOL_MsgWriteInit(&msg, buf, sizeof(buf));
    assert(CODOL_Write319Entities(&msg, center, list0, 3) == 1);
    assert(CODOL_319EntitiesSkipped() == 0);
    assert(msg.size > 0);

    /* Delta write: move helicopter, plane, and disposal robot */
    memcpy(list1, list0, sizeof(list0));
    list1[0].server_time = 10050;
    set_field(&list1[0], 24, f2u(540.0f));
    list1[1].server_time = 10050;
    set_field(&list1[1], 24, f2u(1250.0f));
    set_field(&list1[1], 92, 4u);
    list1[2].server_time = 10050;
    set_field(&list1[2], 24, f2u(145.0f));
    set_field(&list1[2], 28, f2u(355.0f));

    CODOL_MsgWriteInit(&msg, buf, sizeof(buf));
    assert(CODOL_Write319EntitiesDelta(&msg, center, list1, 3, list0, 3, counts) == 1);
    assert(counts[0] == 0 && counts[1] == 3 && counts[2] == 0 && counts[3] == 0);

    /* Standalone bit-level verification of ET_PLANE (eType 14) hint==2 ordering:
     * Build a single-entity full message with last=4 (row 4 is model=305, hint==2).
     * Gap pass must write row 0 (eType=14) and row 4 (model=305), then trailing
     * hint==2 pass must write rows 1, 2, 3 (origin x, y, z) unconditionally. */
    {
        codol_319_entity_t plane;
        codol_msg_t r;
        unsigned idx, last, prev = 0, step;
        uint32_t etype, model, ox, oy, oz;
        memset(&plane, 0, sizeof(plane));
        plane.number = 5;
        plane.etype = 14;
        plane.server_time = 5000;
        set_field(&plane, 24, f2u(100.0f));   /* row 1, hint 2 */
        set_field(&plane, 28, f2u(-200.0f));  /* row 2, hint 2 */
        set_field(&plane, 32, f2u(1500.0f));  /* row 3, hint 2 */
        set_field(&plane, 156, 305u);         /* row 4, hint 2 (this is `last`) */

        CODOL_MsgWriteInit(&msg, buf, sizeof(buf));
        assert(CODOL_Write319Entities(&msg, center, &plane, 1) == 1);
        assert(CODOL_319EntitiesSkipped() == 0);

        CODOL_MsgReadInit(&r, buf, msg.size);
        /* entity_index: number=5 (prev=-1) -> 0, 1, 11-bit 5 */
        assert(CODOL_ReadBits(&r, 1) == 0);
        assert(CODOL_ReadBits(&r, 1) == 1);
        idx = CODOL_ReadBits(&r, 11);
        assert(idx == 5);
        assert(CODOL_ReadBits(&r, 1) == 0);  /* not removed */
        assert(CODOL_ReadBits(&r, 1) == 1);  /* changed */
        assert(CODOL_ReadBits(&r, 1) == 0);  /* from zero */
        last = CODOL_ReadBits(&r, 6);
        assert(last == 4);

        /* Gap pass: row 0 (gap=1), then row 4 (gap=4) */
        step = read_gap(&r);
        assert(step == 1);
        etype = CODOL_ReadByte(&r);
        assert(etype == 14);
        prev = 0;

        step = read_gap(&r);
        assert(prev + step == 4);
        model = read_uint_bits(&r, 10, 0);
        assert(model == 305u);

        /* Trailing hint==2 pass: rows 1, 2, 3 in ascending order */
        ox = read_float_code0(&r, 0);
        oy = read_float_code0(&r, 0);
        oz = read_float_code0(&r, 0);
        assert(ox == f2u(100.0f));
        assert(oy == f2u(-200.0f));
        assert(oz == f2u(1500.0f));
        assert(!r.failed);
    }

    puts("test_codol_319_vehicle_entities: ALL PASS");
    return 0;
}
