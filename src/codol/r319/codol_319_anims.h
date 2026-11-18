/* CoD Online 3.19.26.22 player animation numbering (codoMP_319).
 *
 * Player legs / torso (entity +220 / +224, 12 bits; player state too) are indices into the client's animation
 * table, built from its own "multiplayer" animtree: 104-byte records, name at +0, at the pointer 0x827F734, count at
 * +0x1A000 (QA's twin 0x7817B84). 3.19's BG code masks the index with 0x3FF and cgame toggles 0x400 (0x54C947), as
 * QA. Export: r1-mod `cx_anims319` -> r1-mod_player_anims319.tsv (index<TAB>name), read from codol_319AnimsPath.
 * The server's own index (CODOL_AnimationRecords) is matched by name.
 * SPDX-License-Identifier: AGPL-3.0-or-later */
#ifndef CODOL_319_ANIMS_H
#define CODOL_319_ANIMS_H
#ifdef __cplusplus
extern "C" {
#endif

/* Server animation word (index | 0x400 toggle) -> 3.19 animation word; one 3.19 lacks becomes 0, toggle kept. */
unsigned CODOL_319PlayerAnim(unsigned server_anim);
/* 3.19 index of the animation with this name, 0 when none. */
unsigned CODOL_319PlayerAnimByName(const char *name);
void CODOL_319ResetPlayerAnims(void);

#ifdef __cplusplus
}
#endif
#endif
