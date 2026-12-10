// aitype\ally_hero_ghost_socom_so -- coop campaign actor for actor_ally_hero_ghost_socom_so spawners.
// SPDX-License-Identifier: AGPL-3.0-or-later

/*QUAKED actor_ally_hero_ghost_socom_so (1.0 0.25 0.0) (-16 -16 0) (16 16 72) SPAWNER FORCESPAWN UNDELETABLE PERFECTENEMYINFO DONTSHAREENEMYINFO
defaultmdl="body_hero_ghost_socom"
*/
main()
{
	self.animTree = "generic_human.atr";
	self.additionalAssets = "";
	self.team = "allies";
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

	if ( codol_isModelMounted( "body_hero_ghost_socom" ) )
		self setModel( "body_hero_ghost_socom" );
	else
		self character\character_coop_soldier::main( "militia", "ar" );
}

spawner()
{
	self setspawnerteam( "allies" );
}

precache()
{
	if ( codol_isModelMounted( "body_hero_ghost_socom" ) )
		precacheModel( "body_hero_ghost_socom" );
	character\character_coop_soldier::precache();
}
