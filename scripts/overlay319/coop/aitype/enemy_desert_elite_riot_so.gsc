// aitype\enemy_desert_elite_riot_so -- coop campaign actor for actor_enemy_desert_elite_riot_so spawners.
// SPDX-License-Identifier: AGPL-3.0-or-later

/*QUAKED actor_enemy_desert_elite_riot_so (1.0 0.25 0.0) (-16 -16 0) (16 16 72) SPAWNER FORCESPAWN UNDELETABLE PERFECTENEMYINFO DONTSHAREENEMYINFO
defaultmdl="body_complete_sp_sas_ct_benjamin"
*/
main()
{
	self.animTree = "generic_human.atr";
	self.additionalAssets = "";
	self.team = "axis";
	self.type = "soldier";
	self.subclass = "regular";
	self.accuracy = 0.5;
	self.health = 150;
	self.secondaryweapon = "";
	self.sidearm = "";
	self.grenadeWeapon = "";
	self.grenadeAmmo = 0;

	aitype\enemy_coop_soldier::soldier_setup( "ar" );

	if ( aitype\enemy_coop_soldier::scripted_character() )
		return;

	if ( codol_isModelMounted( "body_complete_sp_sas_ct_benjamin" ) )
		self setModel( "body_complete_sp_sas_ct_benjamin" );
	else
		self character\character_coop_soldier::main( "shadow", "ar" );
}

spawner()
{
	self setspawnerteam( "axis" );
}

precache()
{
	if ( codol_isModelMounted( "body_complete_sp_sas_ct_benjamin" ) )
		precacheModel( "body_complete_sp_sas_ct_benjamin" );
	character\character_coop_soldier::precache();
}
