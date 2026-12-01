/* CoD Online 3.19.26.22 PM_Weapon typed layouts with compile-time offset assertions.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef PM319_TYPES_H
#define PM319_TYPES_H

#include <stddef.h>
#include <stdint.h>
#include <string.h>

#ifdef __cplusplus
extern "C" {
#endif

#define PM319_PS_SIZE      0x4000
#define PM319_PM_SIZE      0x200
#define PM319_PML_SIZE     0x200
#define PM319_WEAPDEF_SIZE 4124
#define PM319_MAX_WEAPONS  2048
#define PM319_MAX_SLOTS    15

typedef struct {
    int32_t weapAnim;               /* +0x00 */
    int32_t weaponTime;             /* +0x04 */
    int32_t weaponDelay;            /* +0x08 */
    int32_t weaponRestrictKickTime; /* +0x0C */
    int32_t weaponState;            /* +0x10 */
    int32_t weaponFireLatch;        /* +0x14 */
    int32_t weaponShotCount;        /* +0x18 */
} pm319_weapstate_t;

_Static_assert(sizeof(pm319_weapstate_t) == 0x1C, "pm319_weapstate_t size");
_Static_assert(offsetof(pm319_weapstate_t, weaponTime) == 4, "weapstate weaponTime");
_Static_assert(offsetof(pm319_weapstate_t, weaponDelay) == 8, "weapstate weaponDelay");
_Static_assert(offsetof(pm319_weapstate_t, weaponRestrictKickTime) == 12, "weapstate weaponRestrictKickTime");
_Static_assert(offsetof(pm319_weapstate_t, weaponState) == 16, "weapstate weaponState");
_Static_assert(offsetof(pm319_weapstate_t, weaponFireLatch) == 20, "weapstate weaponFireLatch");
_Static_assert(offsetof(pm319_weapstate_t, weaponShotCount) == 24, "weapstate weaponShotCount");

typedef struct {
    uint8_t  flags[5];              /* +0x00 (byte +1 = dual-wield) */
    uint8_t  pad[3];                /* +0x05 */
    uint32_t extra;                 /* +0x08 */
} pm319_weaprec_t;

_Static_assert(sizeof(pm319_weaprec_t) == 12, "pm319_weaprec_t size");
_Static_assert(offsetof(pm319_weaprec_t, extra) == 8, "weaprec extra");

typedef struct {
    int32_t ammoIndex;              /* +0x00 */
    int32_t count;                  /* +0x04 */
} pm319_ammo_t;

_Static_assert(sizeof(pm319_ammo_t) == 8, "pm319_ammo_t size");
_Static_assert(offsetof(pm319_ammo_t, count) == 4, "ammo count");

typedef struct {
    int32_t clipIndex;              /* +0x00 */
    int32_t ammo[2];                /* +0x04 */
} pm319_clip_t;

_Static_assert(sizeof(pm319_clip_t) == 12, "pm319_clip_t size");
_Static_assert(offsetof(pm319_clip_t, ammo) == 4, "clip ammo");

typedef struct {
    int32_t  event;                 /* +0x00 */
    uint32_t parm;                  /* +0x04 */
} pm319_event_t;

_Static_assert(sizeof(pm319_event_t) == 8, "pm319_event_t size");
_Static_assert(offsetof(pm319_event_t, parm) == 4, "event parm");

typedef struct {
    int32_t  serverTime;            /* +0x00 */
    uint32_t buttons;               /* +0x04 */
    int32_t  angles[3];             /* +0x08 */
    uint16_t weapon;                /* +0x14 (20) */
    uint16_t weapon2;               /* +0x16 (22) */
    uint16_t offHandIndex;          /* +0x18 (24) */
    int8_t   forwardmove;           /* +0x1A (26) */
    int8_t   rightmove;             /* +0x1B (27) */
    float    meleeChargeYaw;        /* +0x1C (28) */
    uint8_t  meleeChargeDist;       /* +0x20 (32) */
    uint8_t  pad[11];               /* +0x21..0x2B */
} pm319_usercmd_t;

_Static_assert(sizeof(pm319_usercmd_t) == 44, "pm319_usercmd_t size");
_Static_assert(offsetof(pm319_usercmd_t, buttons) == 4, "usercmd buttons");
_Static_assert(offsetof(pm319_usercmd_t, weapon) == 20, "usercmd weapon");
_Static_assert(offsetof(pm319_usercmd_t, weapon2) == 22, "usercmd weapon2");
_Static_assert(offsetof(pm319_usercmd_t, offHandIndex) == 24, "usercmd offHandIndex");
_Static_assert(offsetof(pm319_usercmd_t, forwardmove) == 26, "usercmd forwardmove");
_Static_assert(offsetof(pm319_usercmd_t, rightmove) == 27, "usercmd rightmove");
_Static_assert(offsetof(pm319_usercmd_t, meleeChargeYaw) == 28, "usercmd meleeChargeYaw");
_Static_assert(offsetof(pm319_usercmd_t, meleeChargeDist) == 32, "usercmd meleeChargeDist");

typedef struct {
    union {
        uint8_t raw[PM319_PS_SIZE];
        struct {
            int32_t           commandTime;               /* 0 */
            int32_t           pm_type;                   /* 4 */
            int32_t           pm_time;                   /* 8 */
            uint32_t          pm_flags;                  /* 12 */
            uint32_t          other_flags_pad;           /* 16 */
            uint32_t          other_flags;               /* 20 */
            uint8_t           _pad24[20];                /* 24..43 */
            int32_t           bobCycle;                  /* 44 */
            float             origin[3];                 /* 48 */
            float             velocity[3];               /* 60 */
            int32_t           throwbackGrenadeTimeLeft;  /* 72 */
            int32_t           throwbackGrenadeOwner;     /* 76 */
            uint8_t           _pad80[84];                /* 80..163 */
            int32_t           gravity;                   /* 164 */
            uint8_t           _pad168[8];                /* 168..175 */
            int32_t           speed;                     /* 176 */
            uint8_t           _pad180[12];               /* 180..191 */
            int32_t           groundEntityNum;           /* 192 */
            uint8_t           _pad196[24];               /* 196..219 */
            int32_t           legsAnim;                  /* 220 */
            int32_t           torsoTimer;                /* 224 */
            int32_t           torsoAnim;                 /* 228 */
            uint8_t           _pad232[20];               /* 232..251 */
            int32_t           corpseIndex;               /* 252 */
            uint8_t           _pad256[4];                /* 256..259 */
            uint32_t          eFlags;                    /* 260 */
            uint32_t          eventSequence;             /* 264 */
            pm319_event_t     events[4];                 /* 268..299 */
            uint8_t           _pad300[44];               /* 300..343 */
            int32_t           clientNum;                 /* 344 */
            uint8_t           _pad348[4];                /* 348..351 */
            float             viewangles[3];             /* 352 */
            int32_t           viewHeightTarget;          /* 364 */
            float             viewHeightCurrent;         /* 368 */
            int32_t           viewHeightLerpTime;        /* 372 */
            int32_t           viewHeightLerpTarget;      /* 376 */
            uint8_t           _pad380[108];              /* 380..487 */
            float             proneDirection;            /* 488 */
            uint8_t           _pad492[104];              /* 492..595 */
            int32_t           cursorHintEntIndex;        /* 596 */
            uint8_t           _pad600[64];               /* 600..663 */
            float             holdBreathScale;           /* 664 */
            uint8_t           _pad668[24];               /* 668..691 */
            int32_t           mantleTransIndex;          /* 692 */
            uint32_t          mantleFlags;               /* 696 */
            pm319_weapstate_t weapState[2];              /* 700..755 */
            int32_t           weapons[PM319_MAX_SLOTS];  /* 756..815 */
            pm319_weaprec_t   weapRecords[PM319_MAX_SLOTS]; /* 816..995 */
            int32_t           offHandIndex;              /* 996 */
            int32_t           offhandSlots[4];           /* 1000..1015 */
            int32_t           weapon;                    /* 1016 */
            int32_t           weapon2;                   /* 1020 */
            uint32_t          weapFlags;                 /* 1024 */
            float             fWeaponPosFrac;            /* 1028 */
            float             aimSpreadScale;            /* 1032 */
            uint8_t           _pad1036[12];              /* 1036..1047 */
            int32_t           dualActive;                /* 1048 */
            pm319_ammo_t      ammo[PM319_MAX_SLOTS];     /* 1052..1171 */
            pm319_clip_t      ammoClip[PM319_MAX_SLOTS]; /* 1172..1351 */
            uint8_t           _pad1352[32];              /* 1352..1383 */
            int32_t           swayClock;                 /* 1384 */
            float             meleeChargeYaw;            /* 1388 */
            int32_t           meleeChargeDist;           /* 1392 */
            int32_t           meleeChargeTime;           /* 1396 */
            uint8_t           _pad1400[48];              /* 1400..1447 */
            float             abilityMods[16];           /* 1448..1511 */
            uint8_t           _pad1512[12604];           /* 1512..14115 */
            int32_t           respawnTime;               /* 14116 */
        };
    };
} pm319_ps_t;

_Static_assert(sizeof(pm319_ps_t) == PM319_PS_SIZE, "pm319_ps_t size");
_Static_assert(offsetof(pm319_ps_t, pm_flags) == 12, "ps pm_flags");
_Static_assert(offsetof(pm319_ps_t, other_flags) == 20, "ps other_flags");
_Static_assert(offsetof(pm319_ps_t, origin) == 48, "ps origin");
_Static_assert(offsetof(pm319_ps_t, velocity) == 60, "ps velocity");
_Static_assert(offsetof(pm319_ps_t, eFlags) == 260, "ps eFlags");
_Static_assert(offsetof(pm319_ps_t, eventSequence) == 264, "ps eventSequence");
_Static_assert(offsetof(pm319_ps_t, events) == 268, "ps events");
_Static_assert(offsetof(pm319_ps_t, clientNum) == 344, "ps clientNum");
_Static_assert(offsetof(pm319_ps_t, holdBreathScale) == 664, "ps holdBreathScale");
_Static_assert(offsetof(pm319_ps_t, mantleFlags) == 696, "ps mantleFlags");
_Static_assert(offsetof(pm319_ps_t, weapState) == 700, "ps weapState");
_Static_assert(offsetof(pm319_ps_t, weapons) == 756, "ps weapons");
_Static_assert(offsetof(pm319_ps_t, weapRecords) == 816, "ps weapRecords");
_Static_assert(offsetof(pm319_ps_t, offHandIndex) == 996, "ps offHandIndex");
_Static_assert(offsetof(pm319_ps_t, weapon) == 1016, "ps weapon");
_Static_assert(offsetof(pm319_ps_t, weapon2) == 1020, "ps weapon2");
_Static_assert(offsetof(pm319_ps_t, weapFlags) == 1024, "ps weapFlags");
_Static_assert(offsetof(pm319_ps_t, fWeaponPosFrac) == 1028, "ps fWeaponPosFrac");
_Static_assert(offsetof(pm319_ps_t, aimSpreadScale) == 1032, "ps aimSpreadScale");
_Static_assert(offsetof(pm319_ps_t, dualActive) == 1048, "ps dualActive");
_Static_assert(offsetof(pm319_ps_t, ammo) == 1052, "ps ammo");
_Static_assert(offsetof(pm319_ps_t, ammoClip) == 1172, "ps ammoClip");
_Static_assert(offsetof(pm319_ps_t, swayClock) == 1384, "ps swayClock");
_Static_assert(offsetof(pm319_ps_t, meleeChargeTime) == 1396, "ps meleeChargeTime");
_Static_assert(offsetof(pm319_ps_t, abilityMods) == 1448, "ps abilityMods");
_Static_assert(offsetof(pm319_ps_t, respawnTime) == 14116, "ps respawnTime");

typedef struct {
    union {
        uint8_t raw[PM319_PM_SIZE];
        struct {
            pm319_ps_t     *ps;             /* +0 */
            pm319_usercmd_t cmd;            /* +4 */
            pm319_usercmd_t oldcmd;         /* +48 */
            uint8_t         _pad92[204];    /* +92..295 */
            uint8_t         handler;        /* +296 */
        };
    };
} pm319_pmove_t;

_Static_assert(sizeof(pm319_pmove_t) == PM319_PM_SIZE, "pm319_pmove_t size");
_Static_assert(offsetof(pm319_pmove_t, ps) == 0, "pm ps");
_Static_assert(offsetof(pm319_pmove_t, cmd) == 4, "pm cmd");
_Static_assert(offsetof(pm319_pmove_t, oldcmd) == 48, "pm oldcmd");
_Static_assert(offsetof(pm319_pmove_t, handler) == 296, "pm handler");

typedef struct {
    union {
        uint8_t raw[PM319_PML_SIZE];
        struct {
            uint8_t  _pad0[36];             /* +0..35 */
            float    frametime;             /* +36 */
            int32_t  msec;                  /* +40 */
            uint8_t  _pad44[80];            /* +44..123 */
            uint32_t weaponUpdateFlags;     /* +124 */
        };
    };
} pm319_pml_t;

_Static_assert(sizeof(pm319_pml_t) == PM319_PML_SIZE, "pm319_pml_t size");
_Static_assert(offsetof(pm319_pml_t, frametime) == 36, "pml frametime");
_Static_assert(offsetof(pm319_pml_t, msec) == 40, "pml msec");
_Static_assert(offsetof(pm319_pml_t, weaponUpdateFlags) == 124, "pml weaponUpdateFlags");

typedef struct {
    uint8_t raw[PM319_WEAPDEF_SIZE];
} pm319_weapdef_t;

_Static_assert(sizeof(pm319_weapdef_t) == PM319_WEAPDEF_SIZE, "pm319_weapdef_t size");

/* Typed little-endian accessors over raw buffers (strict-aliasing safe under -O2) */
static inline int32_t  pm319_rd_i32(const void *p, size_t off) { int32_t v; memcpy(&v, (const uint8_t *)p + off, 4); return v; }
static inline uint32_t pm319_rd_u32(const void *p, size_t off) { uint32_t v; memcpy(&v, (const uint8_t *)p + off, 4); return v; }
static inline float    pm319_rd_f32(const void *p, size_t off) { float v; memcpy(&v, (const uint8_t *)p + off, 4); return v; }
static inline double   pm319_rd_f64(const void *p, size_t off) { double v; memcpy(&v, (const uint8_t *)p + off, 8); return v; }
static inline int16_t  pm319_rd_i16(const void *p, size_t off) { int16_t v; memcpy(&v, (const uint8_t *)p + off, 2); return v; }
static inline uint16_t pm319_rd_u16(const void *p, size_t off) { uint16_t v; memcpy(&v, (const uint8_t *)p + off, 2); return v; }
static inline uint8_t  pm319_rd_u8(const void *p, size_t off)  { return *((const uint8_t *)p + off); }
static inline int8_t   pm319_rd_i8(const void *p, size_t off)  { return *((const int8_t *)p + off); }
static inline void    *pm319_rd_ptr(const void *p, size_t off) { uintptr_t v; memcpy(&v, (const uint8_t *)p + off, sizeof(v)); return (void *)v; }

static inline void pm319_wr_i32(void *p, size_t off, int32_t v)   { memcpy((uint8_t *)p + off, &v, 4); }
static inline void pm319_wr_u32(void *p, size_t off, uint32_t v)  { memcpy((uint8_t *)p + off, &v, 4); }
static inline void pm319_wr_f32(void *p, size_t off, float v)     { memcpy((uint8_t *)p + off, &v, 4); }
static inline void pm319_wr_f64(void *p, size_t off, double v)    { memcpy((uint8_t *)p + off, &v, 8); }
static inline void pm319_wr_i16(void *p, size_t off, int16_t v)   { memcpy((uint8_t *)p + off, &v, 2); }
static inline void pm319_wr_u16(void *p, size_t off, uint16_t v)  { memcpy((uint8_t *)p + off, &v, 2); }
static inline void pm319_wr_u8(void *p, size_t off, uint8_t v)    { *((uint8_t *)p + off) = v; }
static inline void pm319_wr_ptr(void *p, size_t off, const void *ptr) { uintptr_t v = (uintptr_t)ptr; memcpy((uint8_t *)p + off, &v, sizeof(v)); }

static inline int32_t     pm319_def_i32(const pm319_weapdef_t *d, size_t off) { return pm319_rd_i32(d->raw, off); }
static inline uint32_t    pm319_def_u32(const pm319_weapdef_t *d, size_t off) { return pm319_rd_u32(d->raw, off); }
static inline float       pm319_def_f32(const pm319_weapdef_t *d, size_t off) { return pm319_rd_f32(d->raw, off); }
static inline uint16_t    pm319_def_u16(const pm319_weapdef_t *d, size_t off) { return pm319_rd_u16(d->raw, off); }
static inline uint8_t     pm319_def_u8(const pm319_weapdef_t *d, size_t off)  { return pm319_rd_u8(d->raw, off); }
static inline const char *pm319_def_str(const pm319_weapdef_t *d, size_t off) { return (const char *)pm319_rd_ptr(d->raw, off); }

/* Key 3.19 WeaponDef offsets */
enum {
    DEF319_OFF_NAME               = 0,
    DEF319_OFF_ANIMS_RIGHT        = 0x7C,   /* 124: 62 pointers */
    DEF319_OFF_ANIMS_LEFT         = 0x174,  /* 372: 62 pointers */
    DEF319_OFF_WEAP_TYPE          = 1416,
    DEF319_OFF_WEAP_CLASS         = 1420,
    DEF319_OFF_OFFHAND_CLASS      = 1424,
    DEF319_OFF_INVENTORY_TYPE     = 1428,
    DEF319_OFF_FIRE_TYPE          = 1432,
    DEF319_OFF_NO_CLIP            = 2020,
    DEF319_OFF_AMMO_NAME          = 2024,
    DEF319_OFF_AMMO_INDEX         = 2028,
    DEF319_OFF_CLIP_NAME          = 2032,
    DEF319_OFF_CLIP_INDEX         = 2036,
    DEF319_OFF_RECHAMBER_TIME     = 2108,
    DEF319_OFF_ADS_ZOOM_MODE      = 2348,
    DEF319_OFF_ADS_TRANS_IN_TIME  = 0xC28,  /* 3112 */
    DEF319_OFF_ADS_TRANS_OUT_TIME = 0xC2C,  /* 3116 */
    DEF319_OFF_POS_RELOAD_TRANS   = 3216,
    DEF319_OFF_ADS_RATE_IN        = 0xD08,  /* 3336 */
    DEF319_OFF_ADS_RATE_OUT       = 0xD0C,  /* 3340 */
    DEF319_OFF_ALT_WEAPON_NAME    = 3716,
    DEF319_OFF_ALT_WEAPON_INDEX   = 3720,
    DEF319_OFF_ADS_FIRE           = 3806,
    DEF319_OFF_AKIMBO             = 3820,
    DEF319_OFF_SEGMENTED_RELOAD   = 3824,
    DEF319_OFF_OFFHAND_CANCEL     = 3847
};

/* Execution context replacing setjmp/longjmp */
typedef struct {
    int  error;
    char error_msg[160];
} pm319_ctx_t;

#ifdef __cplusplus
}
#endif

#endif /* PM319_TYPES_H */
