/* QA 3.3.3.3 configstring namespace translation (C1 client index -> QA client index).
 *
 * QA numbers its asset configstrings by net-const category (layout rows at 0xC57118:
 * base, count, offset). The leading slots of a category hold the names of the client's
 * loaded ncs_<cat>_* assets at fixed indices and are typed in g_csTypes; QA's
 * CL_ConfigstringModified (0x4F94F0) refuses updates to a typed slot. Names that are not
 * net-consts go to an untyped slot further into the same category.
 *
 * Data: codol_qaNcsPath (index<TAB>category<TAB>string, from r1-mod tools\data\dump_ncs.py)
 * and codol_qaTypesPath (the 7058-byte csTypes dump).
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_QA_CSMAP_H
#define CODOL_QA_CSMAP_H
#include <stddef.h>
#ifdef __cplusplus
extern "C" {
#endif

/* QA slow motion "start duration from to" (sscanf "%i %i %g %g", sub_579F30). CG init parses it
 * on every map load with no defaults, so an empty slot fed uninitialized stack into the script
 * timescale lerp (flt_2E8A974, sub_59D2F0/sub_59D3D0). The gamestate always carries one. */
#define CODOL_QA_CS_SLOWMOTION 6415
#define CODOL_QA_SLOWMOTION_NONE "0 0 1 1"

/* Translate one C1 "d" update. Returns 1 and the QA index when the update should be sent,
 * 0 when it has no QA counterpart (drop it). *already_constant is set when the name is a
 * QA net-const the client already holds (nothing needs sending, but the slot is known). */
int CODOL_QATranslateConfigstring(unsigned c1_index, const char *value, unsigned *qa_index,
    int *already_constant);
/* Rewrite a "d <c1 index> <value>" command into "d <qa index> <value>". Returns 1 with the
 * rewritten text in out, 0 when the command must be dropped, -1 when cmd is not a "d". */
int CODOL_QARewriteConfigstringCommand(const char *cmd, char *out, size_t out_size);
/* Any reliable text command for a QA client: 1 with the QA form in out, 0 to drop it
 * (a letter QA reads differently, or an index with no QA counterpart). */
int CODOL_QARewriteServerCommand(const char *cmd, char *out, size_t out_size);
/* The client the next rewrites are for (its per-player weapon ids), -1 when not known. */
void CODOL_QASetRewriteClient(int client);
/* Copy the server's live C1 configstrings into a QA gamestate array (malloc'd strings,
 * replacing what is there): translated, net-consts skipped, untyped QA slots only.
 * Returns how many slots were written. */
size_t CODOL_QAOverlayServerConfigstrings(char **values, const unsigned char *qa_types, size_t count);
/* QA weapon ids are net-const slots relative to 5443 (CG_ConfigStringModified 0x57A300 requires
 * the registration to return slot-5443). Name of id n, or NULL; id of a name, or -1 (0 = none). */
const char *CODOL_QAWeaponName(unsigned qa_id);
int CODOL_QAWeaponIdForName(const char *name);
/* Composed weapons (codol_qaComposeWeapons): the QA id the client holds for plain weapon id
 * `plain` (itself when it is not composed), and the plain id behind a held id. */
int CODOL_QAComposedWeapon(unsigned plain);
/* 1 when plain QA weapon id is a hand-held gun on this server (codol_qa_inventory.c). */
int CODOL_QAWeaponIsGun(unsigned qa_id);
unsigned CODOL_QAPlainWeapon(unsigned qa);
/* The QA id of composed gun `plain` with these client part indices, allocating the next
 * variant slot (*created = 1) the first time; the plain composed id when there are no parts
 * or no slot is left. alt_plain is the plain QA id of the gun's alternate weapon (0 if none):
 * the client then registers a composed alt of its own in the NEXT slot (qa3333 sub_42C270 ->
 * sub_42DFF0, "*%s %d %d %d" + parts), so that slot is reserved for it under the same name and
 * *alt_id (if given) receives it; announcing it gives the client the alt's assembled model. */
int CODOL_QAComposedVariant(unsigned plain, const unsigned short *parts, unsigned nparts, unsigned alt_plain,
                            unsigned camo, int *created, int *alt_id);
/* A variant slot holding a plain weapon name (a skin only the client defines): the client registers that name
 * there, and composed variants can take the slot as their base. The slot's QA id, -1 when none is left;
 * *created = 1 the first time (announce it with CODOL_QAComposedVariantCommands). */
int CODOL_QAPlainVariant(const char *name, int *created);
/* QA configstring commands publishing variant `id` mid-match: its weapon slot and the weapon
 * count (cs 6800). 0 when id is not a variant. */
int CODOL_QAComposedVariantCommands(unsigned id, char *slot_cmd, size_t slot_size,
                                    char *count_cmd, size_t count_size);
/* QA model configstring (2051..3074) named after composed weapon `id` ("** ..."), placed on
 * first use (*created = 1: publish it); 0 when id is not composed. A script model with that
 * model is drawn as the assembled gun. */
int CODOL_QAWeaponModelSlot(unsigned id, int *created);
/* The name this server placed in QA configstring qa_index (a dynamic slot); 0 if none. */
int CODOL_QAConfigstringName(unsigned qa_index, const char **name);
/* Client part-table index for a part name ("<attachment><base>", e.g. red_rmracr), 0 if none
 * (codol_qaPartsPath). */
int CODOL_QAPartIndex(const char *name);
/* Like CODOL_QALookupSlot, but only a QA net-const name: the client ships that asset. An effect
 * placed by name that the QA zones lack plays a null FxEffectDef (0x4D4331 fault). */
int CODOL_QALookupConstantSlot(unsigned c1_index, unsigned qa_base, unsigned *qa_slot);
/* Fallback first-person arms (codol_qaDefaultArms): its name, and its QA model configstring
 * (2052..3074, allocated by name; 0 when it cannot be placed). */
const char *CODOL_QADefaultArmsName(void);
unsigned CODOL_QADefaultArmsModel(void);
/* Base64 player name from a QA client -> plain text in out; 0 when in is not base64. */
int CODOL_QADecodeBase64Name(const char *in, char *out, size_t out_size);
/* Name of the menu in QA menu slot n (configstring 4291+n), for a QA client's "mr". */
const char *CODOL_QAMenuName(unsigned qa_slot);
/* Rewrite a C1-numbered HUD state (CODOL_CollectServerHud) in place to QA numbering: material,
 * text and label slots become the QA slots the client holds for the same names, 0 when it holds
 * none (counted in *missing). */
/* QA slot (relative to qa_base) of the name in C1 configstring c1_index, when the client already
 * holds it (net-const or placed); 0 otherwise. Never allocates. */
int CODOL_QALookupSlot(unsigned c1_index, unsigned qa_base, unsigned *qa_slot);
struct codol_hud_state_s;
int CODOL_QATranslateHud(struct codol_hud_state_s *hud, unsigned *missing);
/* Forget dynamic slot assignments (map change). */
void CODOL_QAResetConfigstringMap(void);

const char *CODOL_QAPartNameOf(unsigned index);
#ifdef __cplusplus
}
#endif
#endif
