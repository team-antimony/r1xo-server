/* CoD Online 3.19.26.22 configstring numbering, as a last step after the QA translation (codol_qa_csmap.c).
 *
 * The 3.19 retail client (build 1649370) reads the QA gamestate format with wider fields (CL_ParseGamestate
 * 0x473180 -> sub_472D80: 14-bit indices, MAX 12761; block 3 count 11 bits; QA sub_46DB20: 13 bits, MAX 7058, 10)
 * and numbers its configstrings like QA with every range moved. Pinned in both clients' code (2026-11-16):
 *   QA     0 .. 1974  ->  same index   serverinfo, dvar names/values (24, 344), hint 856, loc 952 (3.19 holds 1500)
 *   QA  1975 .. 1994  ->  +477         player names (QA sub_4FAEA0 / 3.19 sub_516A20, the same function)
 *   QA  1995 .. 2034  ->  none         two per-client blocks; 3.19 has four there (2472 .. 2551), not matched yet
 *   QA  2035 .. 6342  ->  +517         ambient .. vision group (3.19 reads 2557, 2560..2562), then categories sel,
 *                                     mdl, veh, snl, vfx, shk, mnu, mat, tag, wep (layout rows 0xC57118 / 0xDA9808)
 *   QA  6343 .. 6350  ->  +1317        sts (3.19 7660, 9 slots; 3.19 adds ani 7669 x 4096 and atr 11765 x 32 here)
 *   QA  6351 .. 7057  ->  +5446        hic, mic, the 6383 block, slow motion 6415 -> 11861, ntk, 6800/6801 ->
 *                                     12246/12247 (3.19 CG dispatcher compares)
 * 3.19 also holds more net-consts per category than QA, so a slot QA leaves free can be a constant there; with
 * codol_319TypesPath (r1-mod_cstypes319.bin, the client's byte_77D8250 dumped by r1-mod) such slots are not sent:
 * the client ends a gamestate that names a typed slot with XBOXLIVE_CANTJOINSESSION.
 *
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_319_CSMAP_H
#define CODOL_319_CSMAP_H
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif

#define CODOL_319_MAX_CONFIGSTRINGS 12761
/* bg_weaponDefPath (codol_319TypesPath alias) cvar, resolved once. */
struct cvar_s *CODOL_319TypesPathCvar(void);
/* The 3.19 index of QA configstring qa, or -1 when it has none or is a 3.19 net-const (not to be sent). */
int CODOL_319ConfigstringIndex(unsigned qa);
/* The 3.19 index without the net-const check (for diagnostics). */
int CODOL_319ConfigstringSlot(unsigned qa);
/* 3.19's number n (slot 4808 + n) of the menu called name, from r1-mod_ncs319.tsv next to codol_319TypesPath;
 * -1 when 3.19 has no such menu; and reverse lookup for 0..63. */
int CODOL_319MenuSlot(const char *name);
const char *CODOL_319MenuName(unsigned slot);
/* 3.19's weapon number (configstring 5960 + n) for a weapon name, 0 when 3.19 has none; and back. */
int CODOL_319WeaponId(const char *name);
const char *CODOL_319WeaponName(unsigned id);
/* 3.19's model number (configstring 2568 + n) of a net-const model name, 0 when none; the arms model to use. */
int CODOL_319ModelId(const char *name);
/* 3.19's vehicle definition number (configstring 3592 + n) of a definition name, 0 when none */
int CODOL_319VehicleId(const char *name);
/* 3.19's effect number (configstring 4136 + n) of a net-const effect name, 0 when none */
int CODOL_319EffectId(const char *name);
int CODOL_319MaterialId(const char *name);
/* 3.19's tag number (configstring 5896 + n) of a bone / tag name (j_head, tag_origin ...), 0 when none */
int CODOL_319TagId(const char *name);
int CODOL_319AnimId(const char *name);
/* 3.19's hintstring number (configstring 856 + n) of a net-const hintstring name, -1 when none */
int CODOL_319HintStringId(const char *name);
int CODOL_319ArmsModel(void);
const char *CODOL_319ArmsName(void);
/* the configstring the gamestate must carry for a non-net-const arms model (with CODOL_319ArmsName), else -1 */
int CODOL_319ArmsConfigstring(void);
/* 0 when codol_319WeaponAnims is 0: the weapon timing/animation player-state fields are not sent */
int CODOL_319SendWeaponAnims(void);
/* 3.19's animation slot of clip in weapon's table (r1-mod_weapon_anims319.tsv), -1 when unknown */
int CODOL_319AnimSlot(const char *weapon, const char *clip);
/* the 3.19 definition of weapon name in QA's 3,624-byte layout (r1-mod_weapdefs319.bin), NULL when unknown */
const unsigned char *CODOL_319WeaponRecord(const char *name);
/* ammo / clip pool keys of 3.19 weapon id (r1-mod_weapon_keys319.tsv); 0 when unknown */
int CODOL_319WeaponKeys(unsigned id, int *ammo_key, int *clip_key);
/* 3.19 part number of a part name (r1-mod_parts319.tsv), 0 when unknown */
int CODOL_319PartIndex(const char *name);
/* composed weapons published to 3.19 clients: the 3.19 weapon id of a "** base b c parts" string (a new one gets
 * the next free id from 1224; *created says so), how many there are, and the i-th string (slot 5960 + 1224 + i) */
int CODOL_319ComposedSlot(const char *text, int *created);
/* If a composed weapon string ("** base 0 camo part1 ...") carries an attachment that sets szAltWeaponName (+3716),
 * returns that alt weapon name (e.g. "gl_m4_mp", "shotgun_m4_mp"), else NULL. */
const char *CODOL_319ComposedAltName(const char *text);
unsigned CODOL_319ComposedCount(void);
unsigned CODOL_319ComposedNamedCount(void);   /* without the reserved alternate-fire slots */
const char *CODOL_319ComposedText(unsigned i);
/* switch codol_319TypesPath to codol_319CategoryTables/<map>/ for a coop / zm match, back to the start value for mp */
void CODOL_319SelectCategoryTables(const char *zone_type, const char *map);
/* resolve <dir>/<filename>, falling back to the base MP codol_319TypesPath directory when absent */
int CODOL_319ResolveDataFile(const char *dir, const char *filename, char *out, size_t out_sz);
/* one past the client's last net-const weapon for the zones of this match (1224 mp, 1159 zm_prototype_sh) */
int CODOL_319ComposedFirst(void);
/* r1-mod's join check (getinfo r1_wfirst / r1_ncs): the first composed weapon slot and an FNV-1a checksum of the
 * net-const weapon names 1..first-1 in the loaded table (0 = no table) */
unsigned CODOL_319NcsWeaponChecksum(void);
/* counts the times the composed table was cleared (a changed first slot); slot caches compare it */
unsigned CODOL_319ComposedGeneration(void);
#define CODOL_319_COMPOSED_FIRST (CODOL_319ComposedFirst())
/* Link tags: 3.19 names a linked entity's tag (entity +238) by configstring 12248 + n (its own G code registers
 * them from n = 1, sub_4EC5D0). The server publishes the hand tags its world guns link to at the top of that range. */
#define CODOL_319_LINK_TAG_BASE 12248
#define CODOL_319_LINK_TAG_FIRST 253
#define CODOL_319_LINK_TAG_COUNT 3
const char *CODOL_319LinkTagName(unsigned i);            /* i < CODOL_319_LINK_TAG_COUNT */
int CODOL_319LinkTag(const char *name);                  /* n (253..255) of a published tag name, 0 when none */
/* codol_319TraceAnims: log weapon animation slots; CODOL_319Trace prints to the server log (server builds) */
int CODOL_319TraceWeaponAnims(void);
void CODOL_319Trace(const char *format, ...);

#ifdef __cplusplus
}
#endif
#endif
