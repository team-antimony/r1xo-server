#ifndef CODOL_PLAYER_WORLDWEAPON_H
#define CODOL_PLAYER_WORLDWEAPON_H
#ifdef __cplusplus
extern "C" {
#endif
/* C1 native linked script_model world guns. Call after player appearance and
 * playerState->entityState producers, before snapshot capture. */
void CODOL_UpdatePlayerWorldWeapons(void);
/* Live lifecycle only. Archived entity states retain their captured selector. */
void CODOL_ResetPlayerWorldWeaponEntity(unsigned entity);
void CODOL_ResetPlayerWorldWeapons(void);
/* The client whose linked world gun entity this is (0..MAX_CLIENTS-1), -1 for any other entity. */
int CODOL_PlayerWorldWeaponOwner(unsigned entity);
/* the entity number of client's world gun in hand 0 / 1, 0 when it has none */
unsigned CODOL_PlayerWorldWeaponEntity(unsigned client, unsigned hand);
/* The tag name that world gun entity is linked to on its player, NULL when none. */
const char *CODOL_PlayerWorldWeaponTag(unsigned entity);
/* Attach or clear a linked 3.19 script_model world weapon on an AI actor's tag_weapon_right. */
struct gentity_s;
int CODOL_SetActorWorldWeapon(struct gentity_s *actor, const char *weapon_name);
/* Re-arms the per-(cause,tag) entity-link warnings. A link that cannot be
 * published is otherwise invisible, and the previous global eight-message cap
 * was exhausted during boot by one repeating tag. */
void CODOL_ResetEntityLinkReports(void);
#ifdef __cplusplus
}
#endif
#endif
