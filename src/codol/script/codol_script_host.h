#ifndef CODOL_SCRIPT_HOST_H
#define CODOL_SCRIPT_HOST_H
#include "scr_vm.h"
/* Host entry points for the shipped zarena test package. The package's
 * gametypes/ol_island_waves.gsc calls campaignwaves / validationroster /
 * beachwave / beachspecial as bare functions, and ol_island_bosses.gsc calls
 * playbossidle; GSC resolves a bare call only against the file's own functions
 * and the engine builtins, never another script's globals. These builtins
 * record the package's declarations so _zarena_host.gsc can read them back
 * through the codol_host_* accessors. */
void CODOL_Scr_HostCampaignWaves(void);
void CODOL_Scr_HostValidationRoster(void);
void CODOL_Scr_HostBeachWave(void);
void CODOL_Scr_HostBeachSpecial(void);
void CODOL_Scr_HostPlayBossIdle(void);

void CODOL_Scr_HostWaveTotal(void);
void CODOL_Scr_HostWaveCount(void);
void CODOL_Scr_HostWaveInterval(void);
void CODOL_Scr_HostWaveHealth(void);
void CODOL_Scr_HostSpecialCount(void);
void CODOL_Scr_HostSpecialSpecies(void);
void CODOL_Scr_HostBossIdleCount(void);
void CODOL_Scr_HostBossIdleKind(void);
void CODOL_Scr_HostBossIdleAnim(void);
void CODOL_Scr_HostGbkText(void);
void CODOL_Scr_HostActorWeaponRecipe(void);
void CODOL_Scr_HostGroundMaterial(void);
void CODOL_Scr_HostNavNode(void);
void CODOL_Scr_HostClearActorCorpses(void);
void CODOL_Scr_HostGoldChestStatus(void);
void CODOL_Scr_HostGoldChestOutcome(void);
void CODOL_Scr_HostAbsorbArmor(scr_entref_t ref);
void CODOL_Scr_HostActorHullTrace(scr_entref_t ref);
void CODOL_Scr_HostApplyLoadoutMelee(scr_entref_t ref);
void CODOL_Scr_HostApplyLoadoutSword(scr_entref_t ref);
void CODOL_Scr_HostCameraQuake(scr_entref_t ref);
void CODOL_Scr_HostClearLoadoutSword(scr_entref_t ref);
void CODOL_Scr_HostGetLoadoutSwordWeapon(scr_entref_t ref);
void CODOL_Scr_HostGetLoadoutWeaponGroup(scr_entref_t ref);
void CODOL_Scr_HostGetOwnedMeleeWeapon(scr_entref_t ref);
void CODOL_Scr_HostGetArmor(scr_entref_t ref);
void CODOL_Scr_HostSetCarriedKnife(scr_entref_t ref);
void CODOL_Scr_HostSetArmor(scr_entref_t ref);
void CODOL_Scr_HostBuggerMissile(scr_entref_t ref);
void CODOL_Scr_HostGoldChest(scr_entref_t ref);
void CODOL_Scr_HostQuad(scr_entref_t ref);
void CODOL_Scr_HostSplashReceived(scr_entref_t ref);
void CODOL_Scr_HostVisualOwner(scr_entref_t ref);
void CODOL_Scr_HostVisualReady(scr_entref_t ref);
void CODOL_Scr_HostDogFireball(scr_entref_t ref);
void CODOL_Scr_HostSetZarenaSkill(scr_entref_t ref);
int CODOL_HostGetZarenaSkills(int entnum, short out[7]);
void CODOL_Scr_HostSetBatteryEnergy(scr_entref_t ref);
uint32_t CODOL_HostGetBatteryEnergy(int entnum);
void CODOL_Scr_SetZmDeaths(scr_entref_t ref);
void CODOL_Scr_SetZmScoreStat(scr_entref_t ref);
#endif
