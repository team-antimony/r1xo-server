/* codoMP_319: 3.19's own PM_Weapon (codol_319_pmweapon_gen.c, generated) run on a 3.19-layout pmove/playerState.
 * docs/CODOMP319_WEAPONS.md.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_319_PMWEAPON_H
#define CODOL_319_PMWEAPON_H
#ifdef __cplusplus
extern "C" {
#endif

#define CODOL_319_PS_SIZE 0x4000        /* 3.19 playerState as far as the weapon code reaches (+15220 max seen) */
#define CODOL_319_PM_SIZE 0x200         /* 3.19 pmove_t: ps +0, cmd +4 (44 bytes), oldcmd +48, handler byte +296 */
#define CODOL_319_PM_PS 0
#define CODOL_319_PM_CMD 4
#define CODOL_319_PM_OLDCMD 48
#define CODOL_319_PM_HANDLER 296

/* Run 3.19's PM_Weapon (0x42B4E0) on pm (a CODOL_319_PM_SIZE block whose +0 points at a CODOL_319_PS_SIZE block).
 * 1 = ran, 0 = the client code raised Com_Error (CODOL_319PmWeaponError says what) and the frame was left. */
int CODOL_319PmWeaponRun(void *pm, void *pml);   /* pml: 3.19 pmoveLocals (0x108 bytes, PmoveSingle frame) */
const char *CODOL_319PmWeaponError(void);
/* store the plain getter/setter for the protected value at ps+16 (call once per ps block, after it moves) */
void CODOL_319PmWeaponEncodeValue(unsigned char *ps);
void CODOL_319PmWeaponSetTime(int ms);
void CODOL_319PmWeaponSetGameMode(const char *gametype, const char *mapname);   /* level game-mode bytes from the gametype (client sub_514E70) */
int CODOL_319PmWeaponTime(void);
void *CODOL_319PmWeaponHandlerTable(void);
/* codoMP_319 pmove hook (codol_319_pmweapon_bridge.c): 1 when 3.19's PM_Weapon ran for this frame and the retained
 * weapon code must be skipped (codol_319NativeWeapons 1); 0 keeps the retained path */
struct pmove_t;
struct pml_t;
int CODOL_319PmWeaponFrame(struct pmove_t *pm, struct pml_t *pml);
/* the client's 3.19 weapon block for the snapshot writer, NULL when the native path is off */
const unsigned char *CODOL_319PmWeaponState(int client);
const unsigned char *CODOL_319PmWeaponStateAt(int client, int command_time);   /* killcam: the block as it was then */
void CODOL_319PmWeaponReset(int client);
/* (re)build the 3.19 weapon definitions; dir holds r1-mod_weapon_anims319.tsv (ends with a slash) */
void CODOL_319PmWeaponLoadDefs(const char *dir);
unsigned CODOL_319PmWeaponDefsLoaded(void);
void CODOL_319PmWeaponEnsureLoaded(void);
unsigned CODOL_319PmWeaponDefsNative(void);   /* how many came from r1-mod_weapdefs319_raw.bin */
/* the 3.19 definition record (4,124 bytes) of a 3.19 weapon id, NULL when none */
const unsigned char *CODOL_319PmWeaponDef(int id);
int CODOL_319PmWeaponEnsureDef(int id);
int CODOL_319AttachSlotSetting(unsigned weapon, unsigned offset);   /* part slot whose override writes offset */   /* composed ids: the base gun's record (or the alternate fire's) */
void CODOL_319PmWeaponSetAltLink(int id, int link);   /* def+3720 */
/* the 3.19 player animation table storage (dword_827F734), filled by the bridge */
unsigned char *CODOL_319PmWeaponAnimTable(void);
/* the generated entry point */
int *r319_sub_42B4E0(int *pm, int pml);
/* 3.19 PM_UpdateAimDownSightFlag (generated), run on the block before PM_Weapon */
void r319_sub_421DE0(int pm);

#ifdef __cplusplus
}
#endif
/* codol_319_iw4_timings.c: bg_legacyTimings 1 writes MW2's weapon times into the MW2 guns' records */
void CODOL_319Iw4TimingsUpdate(void);
void CODOL_319Iw4TimingsStatus(void);

#endif
