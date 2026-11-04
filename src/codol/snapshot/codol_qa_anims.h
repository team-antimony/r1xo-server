/* QA 3.3.3.3 player animation numbering.
 *
 * Player legs/torso animations travel as indices into each side's animation table, built from
 * its own "multiplayer" animtree: the server's CODOL_AnimationRecords (64-char name at +0, stride
 * 0x60) and the QA client's script data table (104-byte entries, name at +0, 619 entries, read
 * live from 0x7817B84; export codol_qaAnimsPath, index<TAB>name). The trees differ, so the same
 * index names different animations (a running bot played QA 289 pb_knife_runjump_land).
 * Both sides use the 1024-entry namespace with the 0x400 restart toggle.
 *
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_QA_ANIMS_H
#define CODOL_QA_ANIMS_H
#ifdef __cplusplus
extern "C" {
#endif

/* Server animation word (index | 0x400 toggle) -> QA animation word. An animation QA does not
 * have becomes index 0 with the same toggle. */
unsigned CODOL_QAPlayerAnim(unsigned server_anim);
/* QA index of the animation with this name (no toggle), 0 when QA has none. */
unsigned CODOL_QAPlayerAnimByName(const char *name);
/* Forget the mapping (new animtree after a map change). */
void CODOL_QAResetPlayerAnims(void);

#ifdef __cplusplus
}
#endif
#endif
