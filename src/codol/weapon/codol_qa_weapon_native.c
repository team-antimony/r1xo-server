/* QA 3.3.3.3 weapon scalars by field meaning. See codol_qa_weapon_native.h and docs/qa_weapon_server_fields.tsv.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#include "codol_qa_weapon_native.h"
#include <limits.h>
#include <math.h>
#include <stddef.h>
#include <string.h>

static unsigned qa_fail_offset;
unsigned CODOL_QANativeWeaponFailureOffset(void) { return qa_fail_offset; }
static int qa_fail(unsigned offset) { qa_fail_offset = offset; return 0; }

static uint32_t qa_word(const uint8_t *p)
{ return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24; }

/* Field kinds, validated the way the 1.1.1.13 builder validates the same native field. */
enum { QA_COUNT, QA_BITS, QA_FLOAT, QA_FLOAT_NN, QA_FLAG };
typedef struct { unsigned qa; size_t target; unsigned char kind; } qa_field_t;
#define F(qa, field, kind) { qa, offsetof(struct WeaponDef, field), kind }
static const qa_field_t qa_fields[] = {
    /* Timings: client timing dump and QA fire/reload/ADS readers (sub_4253E0, sub_4230A0, sub_4224E0). */
    F(0xd10, iFireTime, QA_COUNT), F(0x6f0, iFireDelay, QA_COUNT), F(0x6fc, iDetonateDelay, QA_COUNT),
    F(0x70c, iHoldFireTime, QA_COUNT), F(0x710, iDetonateTime, QA_COUNT),
    F(0xad0, iAdsTransInTime, QA_COUNT), F(0xad4, iAdsTransOutTime, QA_COUNT),
    F(0xb38, iPositionReloadTransTime, QA_COUNT),
    F(0x700, iRechamberTime, QA_COUNT), F(0x708, iRechamberBoltTime, QA_COUNT),
    F(0x71c, iReloadTime, QA_COUNT), F(0x728, iReloadEmptyTime, QA_COUNT), F(0x730, iReloadAddTime, QA_COUNT),
    F(0x740, iReloadStartTime, QA_COUNT), F(0x744, iReloadStartAddTime, QA_COUNT),
    F(0x748, iReloadEndTime, QA_COUNT), F(0x74c, iDropTime, QA_COUNT), F(0x750, iRaiseTime, QA_COUNT),
    F(0x754, iAltDropTime, QA_COUNT), F(0xd28, iAltRaiseTime, QA_COUNT),
    F(0x758, quickDropTime, QA_COUNT), F(0x75c, quickRaiseTime, QA_COUNT), F(0xd4c, iFirstRaiseTime, QA_COUNT),
    F(0x764, iEmptyRaiseTime, QA_COUNT), F(0x768, iEmptyDropTime, QA_COUNT),
    F(0x76c, sprintInTime, QA_COUNT), F(0x774, sprintOutTime, QA_COUNT),
    /* Melee (sub_426DE0/sub_427000 and the timing dump). */
    F(0x6e0, iMeleeDamage, QA_COUNT), F(0x6f4, iMeleeDelay, QA_COUNT), F(0x6f8, meleeChargeDelay, QA_COUNT),
    F(0x714, iMeleeTime, QA_COUNT), F(0x718, meleeChargeTime, QA_COUNT),
    /* Ammo. Start/max ammo are handled below: QA may count them in magazines. */
    F(0xd08, iClipSize, QA_COUNT), F(0x6c8, shotCount, QA_COUNT), F(0x8c0, iReloadAmmoAdd, QA_COUNT),
    F(0x8c4, iReloadStartAdd, QA_COUNT), F(0x6d4, iSharedAmmoCap, QA_COUNT),
    F(0xd7b, bClipOnly, QA_FLAG), F(0xd86, bSegmentedReload, QA_FLAG), F(0xd85, bNoPartialReload, QA_FLAG),
    /* Fuse and projectile (value runs over the shared grenades and launchers). */
    F(0x7ac, fuseTime, QA_COUNT), F(0xd91, timedDetonation, QA_FLAG), F(0xd7a, bCookOffHold, QA_FLAG),
    F(0x8f4, iProjectileSpeed, QA_BITS), F(0x8f8, iProjectileSpeedUp, QA_BITS),
    F(0x8fc, iProjectileSpeedForward, QA_BITS), F(0x8d8, iExplosionRadius, QA_BITS),
    F(0x8dc, iExplosionRadiusMin, QA_COUNT), F(0x8e0, iExplosionInnerDamage, QA_BITS),
    F(0x8e4, iExplosionOuterDamage, QA_BITS), F(0x8e8, damageConeAngle, QA_FLOAT),
    F(0x904, projLifetime, QA_FLOAT), F(0x908, timeToAccelerate, QA_FLOAT),
    F(0xd8b, projExplosionEffectForceNormalUp, QA_FLAG), F(0xd8c, bProjImpactExplode, QA_FLAG),
    /* QA keeps the 1.1.1.13 words the native builder reads as player damage (C1 +58c/+a34). */
    F(0x6d8, playerDamage, QA_COUNT), F(0x6dc, minPlayerDamage, QA_COUNT),
    /* Fire mode, lock, ADS (sub_4224E0: rates, gate, rechamber-while-ADS; sub_4253E0: ADS-only fire). */
    F(0xd74, bBoltAction, QA_FLAG), F(0xd6c, requireLockonToFire, QA_FLAG),
    F(0xbac, fOOPosAnimLength[0], QA_FLOAT_NN), F(0xbb0, fOOPosAnimLength[1], QA_FLOAT_NN),
    F(0xd76, aimDownSight, QA_FLAG), F(0xd77, bRechamberWhileAds, QA_FLAG), F(0xd7d, adsFireOnly, QA_FLAG),
    /* Movement (QA PM_CmdScale sub_41A300) and spread (QA bullet fire sub_55DDE0). */
    F(0x7c8, moveSpeedScale, QA_FLOAT_NN), F(0x7cc, adsMoveSpeedScale, QA_FLOAT_NN),
    F(0x7d0, sprintDurationScale, QA_FLOAT_NN),
    F(0x810, fHipSpreadStandMin, QA_FLOAT_NN), F(0x814, fHipSpreadDuckedMin, QA_FLOAT_NN),
    F(0x818, fHipSpreadProneMin, QA_FLOAT_NN), F(0x81c, hipSpreadStandMax, QA_FLOAT_NN),
    F(0x820, hipSpreadDuckedMax, QA_FLOAT_NN), F(0x824, hipSpreadProneMax, QA_FLOAT_NN),
    F(0x828, fHipSpreadDecayRate, QA_FLOAT_NN), F(0x82c, fHipSpreadFireAdd, QA_FLOAT_NN),
    F(0x830, fHipSpreadTurnAdd, QA_FLOAT_NN), F(0x834, fHipSpreadMoveAdd, QA_FLOAT_NN),
    F(0x838, fHipSpreadDuckedDecay, QA_FLOAT_NN), F(0x83c, fHipSpreadProneDecay, QA_FLOAT_NN),
    F(0xac0, fAdsSpread, QA_FLOAT_NN),
    /* Recoil: reduced-kick counts select ADS (+a7c) or hip (+ad8) in sub_4253E0; 13 floats follow each. */
    F(0xa7c, adsGunKickReducedKickBullets, QA_COUNT), F(0xa80, adsGunKickReducedKickPercent, QA_FLOAT_NN),
    F(0xa84, fAdsGunKickPitchMin, QA_FLOAT), F(0xa88, fAdsGunKickPitchMax, QA_FLOAT),
    F(0xa8c, fAdsGunKickYawMin, QA_FLOAT), F(0xa90, fAdsGunKickYawMax, QA_FLOAT),
    F(0xa94, fAdsGunKickAccel, QA_FLOAT_NN), F(0xa98, fAdsGunKickSpeedMax, QA_FLOAT_NN),
    F(0xa9c, fAdsGunKickSpeedDecay, QA_FLOAT_NN), F(0xaa0, fAdsGunKickStaticDecay, QA_FLOAT_NN),
    F(0xaa4, fAdsViewKickPitchMin, QA_FLOAT), F(0xaa8, fAdsViewKickPitchMax, QA_FLOAT),
    F(0xaac, fAdsViewKickYawMin, QA_FLOAT), F(0xab0, fAdsViewKickYawMax, QA_FLOAT),
    F(0xad8, hipGunKickReducedKickBullets, QA_COUNT), F(0xadc, hipGunKickReducedKickPercent, QA_FLOAT_NN),
    F(0xae0, fHipGunKickPitchMin, QA_FLOAT), F(0xae4, fHipGunKickPitchMax, QA_FLOAT),
    F(0xae8, fHipGunKickYawMin, QA_FLOAT), F(0xaec, fHipGunKickYawMax, QA_FLOAT),
    F(0xaf0, fHipGunKickAccel, QA_FLOAT_NN), F(0xaf4, fHipGunKickSpeedMax, QA_FLOAT_NN),
    F(0xaf8, fHipGunKickSpeedDecay, QA_FLOAT_NN), F(0xafc, fHipGunKickStaticDecay, QA_FLOAT_NN),
    F(0xb00, fHipViewKickPitchMin, QA_FLOAT), F(0xb04, fHipViewKickPitchMax, QA_FLOAT),
    F(0xb08, fHipViewKickYawMin, QA_FLOAT), F(0xb0c, fHipViewKickYawMax, QA_FLOAT),
    F(0xd72, bRifleBullet, QA_FLAG),
    /* Turret: QA/3.19 has an extra 4-byte field at +0xb3c after iPositionReloadTransTime (+0xb38),
     * shifting leftArc..maxRange by +4 relative to 1.1.1.13 (measured on 3.19 sentry_minigun_mp:
     * +0xb68=60.0 maxTurnSpeed[1], +0xb6c=0.5 pitchConvergenceTime, +0xb74=3.0 suppressTime). */
    F(0xb40, leftArc, QA_FLOAT), F(0xb44, rightArc, QA_FLOAT), F(0xb48, topArc, QA_FLOAT),
    F(0xb4c, bottomArc, QA_FLOAT), F(0xb6c, pitchConvergenceTime, QA_FLOAT), F(0xb70, yawConvergenceTime, QA_FLOAT),
    F(0xb78, maxRange, QA_FLOAT), F(0xb54, aiSpread, QA_FLOAT), F(0xb58, playerSpread, QA_FLOAT),
    F(0xb5c, minTurnSpeed[0], QA_FLOAT), F(0xb60, minTurnSpeed[1], QA_FLOAT),
    F(0xb64, maxTurnSpeed[0], QA_FLOAT), F(0xb68, maxTurnSpeed[1], QA_FLOAT), F(0xb74, suppressTime, QA_FLOAT),
    F(0xc5c, turretOverheatUpRate, QA_FLOAT), F(0xc60, turretOverheatDownRate, QA_FLOAT),
    F(0xc64, turretOverheatPenalty, QA_FLOAT), F(0xc7c, turretBarrelSpinUpTime, QA_FLOAT),
    F(0xc80, turretBarrelSpinDownTime, QA_FLOAT), F(0xd97, turretBarrelSpinEnabled, QA_FLAG),
    F(0xb98, turretSweepRate, QA_FLOAT_NN), F(0xb9c, turretSweepAccel, QA_FLOAT_NN),
    F(0xba0, turretSweepDelay, QA_BITS),
};
#undef F

static int qa_check(const uint8_t *qa, const qa_field_t *f)
{
    if (f->kind == QA_FLAG) return qa[f->qa] <= 1;
    {
        uint32_t bits = qa_word(qa + f->qa); float value;
        memcpy(&value, &bits, sizeof(value));
        switch (f->kind) {
        case QA_COUNT: return bits <= INT_MAX;
        case QA_FLOAT: return isfinite(value);
        case QA_FLOAT_NN: return isfinite(value) && value >= 0.0f;
        default: return 1;
        }
    }
}

static void qa_store(const uint8_t *qa, const qa_field_t *f, struct WeaponDef *out)
{
    uint8_t *dst = (uint8_t *)out + f->target;
    if (f->kind == QA_FLAG) { int value = qa[f->qa]; memcpy(dst, &value, sizeof(value)); }
    else memcpy(dst, qa + f->qa, 4);
}

/* Enum tables shared with 3.19: QA/3.19 append "melee" to type (5), class (12), and inventory (6)
 * for swords, katanas, glaives, bats, and knives. Under CODOL_SERVER, type 5 maps to WEAPTYPE_MELEE
 * and inventory 6 maps to WEAPINVENTORY_MELEE so extra-slot melee weapons stay distinct from primary
 * guns; weapClass stays WEAPCLASS_ITEM (9) to keep IW3's 10-entry animWeaponClassStr table in bounds. */
static const weapType_t qa_types[] = { WEAPTYPE_BULLET, WEAPTYPE_GRENADE, WEAPTYPE_PROJECTILE,
    WEAPTYPE_BINOCULARS, WEAPTYPE_GRENADE,
#ifdef CODOL_SERVER
    WEAPTYPE_MELEE
#else
    WEAPTYPE_BINOCULARS
#endif
};
static const weapInventoryType_t qa_inventories[] = { WEAPINVENTORY_PRIMARY, WEAPINVENTORY_OFFHAND,
    WEAPINVENTORY_ITEM, WEAPINVENTORY_ALTMODE
#ifdef CODOL_SERVER
    , WEAPINVENTORY_EXCLUSIVE, WEAPINVENTORY_SCAVENGER, WEAPINVENTORY_MELEE
#endif
};
static const int qa_classes[] = { WEAPCLASS_RIFLE, WEAPCLASS_RIFLE, WEAPCLASS_MG, WEAPCLASS_SMG, WEAPCLASS_SPREAD,
    WEAPCLASS_PISTOL, WEAPCLASS_GRENADE, WEAPCLASS_ROCKETLAUNCHER, WEAPCLASS_TURRET, WEAPCLASS_GRENADE,
    WEAPCLASS_NON_PLAYER, WEAPCLASS_ITEM, WEAPCLASS_ITEM };
static const PenetrateType qa_penetration[] = { PENETRATE_TYPE_NONE, PENETRATE_TYPE_SMALL, PENETRATE_TYPE_MEDIUM,
    PENETRATE_TYPE_LARGE };
static const OffhandClass qa_offhand[] = { OFFHAND_CLASS_NONE, OFFHAND_CLASS_FRAG_GRENADE,
    OFFHAND_CLASS_SMOKE_GRENADE, OFFHAND_CLASS_FLASH_GRENADE, OFFHAND_CLASS_CODOL_FRAG_ALT,
    OFFHAND_CLASS_CODOL_EQUIPMENT };
static const weapFireType_t qa_fire_types[] = { WEAPON_FIRETYPE_FULLAUTO, WEAPON_FIRETYPE_SINGLESHOT,
    WEAPON_FIRETYPE_BURSTFIRE2, WEAPON_FIRETYPE_BURSTFIRE3, WEAPON_FIRETYPE_BURSTFIRE4,
    (weapFireType_t)5, (weapFireType_t)6 };
#define COUNT(a) (sizeof(a) / sizeof(*(a)))
_Static_assert(sizeof(codol_weapon_timing_extensions_t) == 10 * sizeof(int), "timing extensions are ten ints");

/* QA first-set anim slot -> 1.1.1.13 slot, by role. QA events -> slots come from the view anim dispatcher
 * sub_557390; names from the running client's loaded definitions (m4, csg12ss, c4, frag, rpg, usp ...).
 * Same slot through 19; QA inserts an alt-raise variant at 20, so alt drop .. sprint out move up by one;
 * empty-sprint 29..31; detonate 35 (C4_detonator_fire_offhand, event 32 as in 1.1.1.13); ADS fire, last shot and
 * rechamber 38..40; dive to prone 41..46 and ADS up/down 54/55 have no 1.1.1.13 slot. */
static int CODOL_QAAnimationSlot(unsigned qa)
{
    if (qa <= 19) return (int)qa;
    if (qa >= 21 && qa <= 28) return (int)qa - 1;
    if (qa == 35) return 31;
    if (qa >= 38 && qa <= 40) return (int)qa - 4;
    return -1;
}

static const codol_weapon_dependency_t *qa_entry(const codol_qa_mounted_weapon_t *qa, unsigned offset)
{
    unsigned i;
    for (i = 0; i < qa->count; ++i) if (qa->entries[i].offset == offset) return qa->entries + i;
    return NULL;
}

int CODOL_QAWeaponViews(const codol_qa_mounted_weapon_t *qa, codol_qa_weapon_views_t *out)
{
    /* 1.1.1.13 tail key, QA offset, count. */
    static const unsigned tail_map[][3] = {
        {0x684,0x7dc,4},{0x758,0x8b0,1},{0x7b0,0x910,1},{0x7b8,0x918,2},{0x7c0,0x920,2},{0x8cc,0xa38,2},
        {0x8ec,0xa58,1},{0x8f0,0xa5c,1},{0x9a0,0xb24,1},{0x9a8,0xb2c,1},{0x9a4,0xb28,1},{0x9ac,0xb30,1},
        {0x9fc,0xb80,2},{0xa20,0xba4,2},{0xaa0,0xc44,2},{0xaa8,0xc4c,1},{0xac4,0xc6c,1},{0xac8,0xc70,1},
        {0xacc,0xc74,1},{0xadc,0xc84,9},{0xb00,0xca8,2},{0xb48,0xcf0,6},{0xb78,0xd20,1},{0xb84,0xd30,2},
        {0xb90,0xd3c,3},{0xbb4,0xd60,2}
    };
    static const unsigned visual_map[][3] = { {0x440,0x580,4},{0x450,0x590,2},{0x52c,0x66c,6},{0x548,0x688,1},
        {0x550,0x690,1} };
    codol_qa_weapon_views_t result;
    const codol_weapon_dependency_t *e;
    unsigned i, j, n;
    if (!qa || !out || qa->asset.size < CODOL_QA_WEAPON_SIZE || !qa->strings[0] || !*qa->strings[0]) return 0;
    memset(&result, 0, sizeof(result));
    result.source.asset = qa->asset;
    memcpy(result.source.strings, qa->strings, sizeof(result.source.strings));
    result.source.dependency_offset = CODOL_QA_WEAPON_SIZE;
    for (i = 0; i < 10; ++i) {
        if (!(e = qa_entry(qa, 0x10 + 4 * i))) return 0;
        result.models[i + 1].name = e->name; result.models[i + 1].asset = e->asset;
    }
    for (i = 0; i < 168; ++i) {
        if (!(e = qa_entry(qa, 0x78 + 4 * i))) return 0;
        result.qa_animation_names[i] = e->name;
        if (i < 56 && CODOL_QAAnimationSlot(i) >= 0) result.animations.names[CODOL_QAAnimationSlot(i)] = e->name;
    }
    for (i = 0; i < 2; ++i) {
        if (!(e = qa_entry(qa, 0x498 + 4 * i))) return 0;
        result.effects.names[i] = e->name; result.effects.assets[i] = e->asset;
    }
    for (i = 0; i < 53; ++i) {
        if (!(e = qa_entry(qa, 0x4a4 + 4 * i))) return 0;
        result.sounds.names[i] = e->name;
    }
    memcpy(result.sounds.arrays, qa->sound_arrays, sizeof(result.sounds.arrays));
    for (i = n = 0; i < COUNT(visual_map); ++i) for (j = 0; j < visual_map[i][2]; ++j) {
        if (!(e = qa_entry(qa, visual_map[i][1] + 4 * j))) return 0;
        result.visuals.entries[n] = *e; result.visuals.entries[n++].offset = visual_map[i][0] + 4 * j;
    }
    {
        static const unsigned ammo_offsets[3] = { 0x6b4, 0x6bc, 0x6cc };
        const char **names[3] = { &result.ammo.ammo, &result.ammo.clip, &result.ammo.shared_cap };
        for (i = 0; i < 3; ++i) {
            if (!(e = qa_entry(qa, ammo_offsets[i]))) return 0;
            *names[i] = e->name;
        }
    }
    for (i = 0; i < COUNT(tail_map); ++i) for (j = 0; j < tail_map[i][2]; ++j) {
        if (!(e = qa_entry(qa, tail_map[i][1] + 4 * j)) || result.tail.count >= 64) return 0;
        result.tail.entries[result.tail.count] = *e;
        result.tail.entries[result.tail.count++].offset = tail_map[i][0] + 4 * j;
    }
    memcpy(result.hide_tags.names, qa->hide_tags, sizeof(result.hide_tags.names));
    *out = result;
    return 1;
}

static int qa_magazine_total(uint32_t magazines, uint32_t clip, int *out)
{
    if (magazines > INT_MAX || clip > INT_MAX || (clip && magazines > INT_MAX / clip)) return 0;
    *out = (int)(magazines * clip);
    return 1;
}

int CODOL_ApplyQANativeWeaponScalars(const uint8_t *qa, size_t size, struct WeaponDef *out,
    codol_qa_weapon_extras_t *extras)
{
    static const unsigned extension_offsets[10] = { 0x704, 0x720, 0x72c, 0x734, 0x738, 0x73c, 0x784, 0x78c,
        0xce4, 0xce8 };
    static const unsigned flag_offsets[] = { 0xd70, 0xd6b, 0xd75, 0xd78, 0xd83, 0xd8a, 0xd8f, 0xd93, 0xdac };
    struct WeaponDef def; codol_qa_weapon_extras_t ext;
    uint32_t type, inventory, weapon_class, penetration, offhand, fire, anim, explosion, guidance, clip;
    float location[20]; int extensions[10]; unsigned i;
    qa_fail_offset = 0;
    if (!qa || !out || !extras || size < CODOL_QA_WEAPON_SIZE) return qa_fail(0);
    for (i = 0; i < COUNT(qa_fields); ++i)
        if (!qa_check(qa, qa_fields + i)) return qa_fail(qa_fields[i].qa);
    for (i = 0; i < COUNT(flag_offsets); ++i)
        if (qa[flag_offsets[i]] > 1) return qa_fail(flag_offsets[i]);
    type = qa_word(qa + 0x47c); inventory = qa_word(qa + 0x488); weapon_class = qa_word(qa + 0x480);
    penetration = qa_word(qa + 0x484); offhand = qa_word(qa + 0x490); fire = qa_word(qa + 0x48c);
    anim = qa_word(qa + 0x478); explosion = qa_word(qa + 0x914); guidance = qa_word(qa + 0xa4c);
    if (type >= COUNT(qa_types)) return qa_fail(0x47c);
    if (inventory >= COUNT(qa_inventories)) return qa_fail(0x488);
    if (weapon_class >= COUNT(qa_classes)) return qa_fail(0x480);
    if (penetration >= COUNT(qa_penetration)) return qa_fail(0x484);
    if (offhand >= COUNT(qa_offhand)) return qa_fail(0x490);
    if (fire >= COUNT(qa_fire_types)) return qa_fail(0x48c);
    if (anim >= 64) return qa_fail(0x478);
    if (explosion > WEAPPROJEXP_NUM) return qa_fail(0x914);
    for (i = 0; i < 20; ++i) {
        uint32_t bits = qa_word(qa + 0xbf0 + 4 * i);
        memcpy(location + i, &bits, 4);
        if (!isfinite(location[i]) || location[i] < 0.0f) return qa_fail(0xbf0 + 4 * i);
    }
    for (i = 0; i < 10; ++i) {
        uint32_t value = qa_word(qa + extension_offsets[i]);
        if (value > INT_MAX) return qa_fail(extension_offsets[i]);
        extensions[i] = (int)value;
    }
    memset(&ext, 0, sizeof(ext));
    if (!CODOL_QADamageCurveRead(qa, size, &ext.damage_curve)) return qa_fail(CODOL_QA_DAMAGE_OFFSET);
    for (i = 0; i < CODOL_WEAPON_BOUNCE_SURFACES; ++i) {
        uint32_t p = qa_word(qa + 0x940 + 4 * i), q = qa_word(qa + 0x9bc + 4 * i);
        memcpy(ext.bounce.parallel + i, &p, 4);
        memcpy(ext.bounce.perpendicular + i, &q, 4);
        if (!isfinite(ext.bounce.parallel[i]) || !isfinite(ext.bounce.perpendicular[i]))
            return qa_fail(0x940 + 4 * i);
    }
    /* QA BG_GetMaxAmmo (sub_429D20): with +dac set, ammo is counted in magazines of the clip size. */
    ext.ammo_in_magazines = qa[0xdac];
    ext.max_magazines = (int)qa_word(qa + 0x6c4);
    ext.start_magazines = (int)qa_word(qa + 0x6ac);
    clip = qa_word(qa + 0xd08);
    if (qa_word(qa + 0x6c4) > INT_MAX) return qa_fail(0x6c4);
    if (qa_word(qa + 0x6ac) > INT_MAX) return qa_fail(0x6ac);

    def = *out;
    for (i = 0; i < COUNT(qa_fields); ++i) qa_store(qa, qa_fields + i, &def);
    if (ext.ammo_in_magazines) {
        if (!qa_magazine_total(qa_word(qa + 0x6c4), clip, &def.iMaxAmmo)) return qa_fail(0x6c4);
        if (!qa_magazine_total(qa_word(qa + 0x6ac), clip, &def.iStartAmmo)) return qa_fail(0x6ac);
    } else {
        def.iMaxAmmo = ext.max_magazines;
        def.iStartAmmo = ext.start_magazines;
    }
    def.weapType = qa_types[type]; def.inventoryType = qa_inventories[inventory];
    def.weapClass = (weapClass_t)qa_classes[weapon_class]; def.penetrateType = qa_penetration[penetration];
    def.offhandClass = qa_offhand[offhand]; def.fireType = qa_fire_types[fire]; def.playerAnimType = (int)anim;
    def.projExplosion = (weapProjExposion_t)explosion;
    /* A QA grenade with a fuse detonates on that fuse: the engine's G_FireGrenade takes the supplied fuse (or the
     * cooked time) only with timedDetonation set (0x5ac), else it falls back to a 30 s timer (level.time + 0x7530).
     * QA's byte +0xd91 reads 0 on the 3.19 skins (fragholiday_grenade_mp, pink_concussion_grenade_mp), which then
     * never went off in a match while the C1 base grenades did (2026-11-17). */
    if (def.weapType == WEAPTYPE_GRENADE && def.fuseTime > 0 && !def.timedDetonation) def.timedDetonation = 1;
    def.guidedMissileType = guidance < MISSILE_GUIDANCE_COUNT ? (guidedMissileType_t)guidance
                                                              : MISSILE_GUIDANCE_NONE;
    /* The retained steering code turns a guided missile by maxSteeringAccel (+0x6bc) after projIgnitionDelay
     * (+0x6c0). They follow the guidance word in the asset (QA +0xa50 / +0xa54) and were never copied, so every guided
     * weapon had a turn rate of zero: 3.19's missile_drone_projectile_mp (8000 / 500) flew straight. */
    {
        float steering; int32_t ignition;
        memcpy(&steering, qa + 0xa50, sizeof(steering));
        memcpy(&ignition, qa + 0xa54, sizeof(ignition));
        def.maxSteeringAccel = (isfinite(steering) && steering >= 0.0f && steering <= 1000000.0f) ? steering : 0.0f;
        def.projIgnitionDelay = (ignition >= 0 && ignition <= 60000) ? ignition : 0;
    }
    /* The engine's two-point damage holds the curve's endpoints until the bullet path evaluates the curve. */
    def.damage = ext.damage_curve.damage[0];
    def.minDamage = ext.damage_curve.damage[ext.damage_curve.count - 1];
    def.fMaxDamageRange = ext.damage_curve.range[0];
    def.fMinDamageRange = ext.damage_curve.range[ext.damage_curve.count - 1];
    memcpy(def.locationDamageMultipliers, location, sizeof(def.locationDamageMultipliers));
    ext.shield_damage_multiplier = location[19];
    memcpy(ext.zoom_fov, qa + 0xac4, sizeof(ext.zoom_fov));
    ext.bounce.rolling = qa[0xd8a];
    memcpy(&ext.timings, extensions, sizeof(ext.timings));
    ext.inherits_perks = qa[0xd70]; ext.lock_warning_gate = qa[0xd6b]; ext.dual_mag = qa[0xd75];
    ext.ads_reload = qa[0xd78]; ext.dual_wield = qa[0xd83]; ext.detonate_trigger = qa[0xd8f];
    ext.hold_pin = qa[0xd93]; ext.requires_ground = qa[0xd94]; ext.offhand_cancel = qa[0xd9b] != 0;
    ext.thermal_scope = qa[0xd95] != 0; ext.hpbt = qa[0xda2] != 0; ext.gps = qa[0xda3] != 0;
    ext.id_lock = qa[0xda4] != 0;
    ext.qa_type = type; ext.qa_class = weapon_class; ext.qa_inventory = inventory;
    *out = def; *extras = ext;
    return 1;
}
