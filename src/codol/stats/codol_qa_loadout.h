/* QA 3.3.3.3 clients' own classes as C1 loadout records.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_QA_LOADOUT_H
#define CODOL_QA_LOADOUT_H
#include "codol_script_profile_loadout.h"
#pragma pack(push, 8)
/* A QA client uploads its whole playerdata (4-byte prefix + the 32,764-byte buffer, one zlib stream); the C1
 * gametype scripts instead read a 1.1.1.13 stand-in profile, so without this a QA player spawned with the
 * stand-in's classes. The QA record is weaponClasses[5 * currentCharacterIndex + pack] (12 operators x 5
 * packs, "自选背包1..5"), laid out per codol_qaClassLayoutPath (tools/dump_qa_class_layout.py). Item ids are
 * QA marketplace ids with the same +1 codec as C1 on equipment, perks, killstreaks and the deathstreak; they
 * are translated by name (codol_qaMarketplacePath, the client's mp/coMarketplaceItems.csv) into the server's
 * C1 ids. A QA weapon whose name C1 lacks falls back to the longest C1 base its name starts with
 * (tar21se_mp -> tar21_mp); any other unknown item becomes an empty slot.
 * 1 loaded, 0 not available (not a QA upload, no layout/table, pack beyond 5): the caller keeps the stand-in. */
int CODOL_QAProfileLoadout(unsigned client, unsigned class_index, codol_profile_loadout_t *out);
/* A QA weapon or equipment item with no C1 row whose definition a mounted QA zone carries (csg12ss_mp, the Freedom
 * gun, fragholiday_grenade_mp) is not translated: its slot holds CODOL_QA_ITEM_BASE + its QA id, above every 16-bit
 * C1 marketplace id, and is given by its own QA name. CODOL_QALoadoutItemName answers that name for such an item, NULL for any other value. */
#define CODOL_QA_ITEM_BASE 0x100000
/* Operators (characterClasses[currentCharacterIndex].slots[0], a "cha_" item; see codol_qa_loadout.c):
 * CODOL_QAClientOperator names the operator a QA client's playerdata upload selects (NULL without one),
 * CODOL_QAOperatorAppearance fills the appearance fields of a QA client entry (type, gender, skin, packed
 * part keys) for an operator name, and CODOL_QAOperatorName lists the marketplace's operators by index. */
const char *CODOL_QAClientOperator(unsigned client);
/* the selected character's nine slots: 0 = operator item id, 1..8 = worn customization item ids (0 = empty) */
int CODOL_QAClientCharacterSlots(unsigned client, int slots[9]);
const char *CODOL_QAOperatorName(unsigned index);
const char *CODOL_QALoadoutItemName(int item);
/* The marketplace type ("wea", or "equ" for QA-only equipment) and group ("let", "tac", ...) of such an item.
 * 1 for a QA-only item, 0 otherwise. */
int CODOL_QALoadoutItemType(int item, const char **type, const char **group);
/* QA akimbo. QA dual-wields a pistol or machine pistol through a part, cqc_akimbo<gun> (cqc_akimbodegold on
 * degold_mp, cqc_akimbomk1911 on sportpistol_mp, 20 in 3.3.3.3), which C1 does not have: its akimbo is the
 * rof_akimbo attachment on five guns. The QA client dual-wields when the held gun's composed assembly carries
 * that part (it sets the definition's akimbo byte +0xD83) and the weapon record's bit 2 is set (ps+864,
 * sub_423B10). So the akimbo is kept per player: CODOL_QASetPlayerAkimbo records, for a class slot (0
 * primary, 1 secondary), the weapon name the loadout gives and the QA part, or clears it (weapon NULL);
 * CODOL_QAPlayerAkimboPart answers the QA part name when this client's engine weapon is the akimbo one, NULL
 * otherwise. The server's weapon state then runs both hands for that player (CODOL_WeaponIsDualWieldFor) and
 * the client's held id carries the part (CODOL_QAWeaponHeldIdFor). */
void CODOL_QASetPlayerAkimbo(unsigned client, unsigned slot, const char *weapon, const char *part);
const char *CODOL_QAPlayerAkimboPart(int client, unsigned engine);
/* 3.19 per-player weapon attachments & camo (from CaC primaryAttach/secondaryAttach). Stored per class slot
 * (0 primary, 1 secondary) keyed by the weapon's szInternalName so CODOL_319WeaponForClient composes the
 * player's equipped 3.19 parts and camo natively. */
void CODOL_QASetPlayerAttachments(unsigned client, unsigned slot, const char *weapon,
                                  const char *const *parts, unsigned count, unsigned camo);
int CODOL_QAPlayerAttachments(int client, unsigned engine, const char **out_parts,
                              unsigned max_parts, unsigned *out_count, unsigned *out_camo);
unsigned CODOL_QAAttachGeneration(void);
/* A QA skin weapon the server has no definition of (a 3.19 skin the client defines itself) is played as its C1
 * base; CODOL_QAPlayerSkin answers the skin's QA name for that player's engine weapon, NULL otherwise, and the
 * held id is composed on the skin (CODOL_QAWeaponHeldIdFor). */
void CODOL_QASetPlayerSkin(unsigned client, unsigned slot, const char *weapon, const char *skin);
const char *CODOL_QAPlayerSkin(int client, unsigned engine);
/* The QA marketplace name of an item id (any type), NULL when unknown. */
const char *CODOL_QAItemName(int qa_id);
/* codoMP_319: name the guns of this player's classes to the clients now (call when the profile upload completes),
 * so none is first composed at the spawn that holds it. */
void CODOL_319PrecomposeClientClasses(unsigned client);
#pragma pack(pop)
#endif
