// aitype\enemy_arctic_shotgun_so -- coop campaign actor for actor_enemy_arctic_shotgun_so spawners.
// SPDX-License-Identifier: AGPL-3.0-or-later

/*QUAKED actor_enemy_arctic_shotgun_so (1.0 0.25 0.0) (-16 -16 0) (16 16 72) SPAWNER FORCESPAWN UNDELETABLE PERFECTENEMYINFO DONTSHAREENEMYINFO
defaultmdl="body_opforce_arctic_shotgun"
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

	aitype\enemy_coop_soldier::soldier_setup( "shgn" );

	if ( aitype\enemy_coop_soldier::scripted_character() )
		return;

	if ( codol_isModelMounted( "body_opforce_arctic_shotgun" ) )
		self setModel( "body_opforce_arctic_shotgun" );
	else
		self character\character_coop_soldier::main( "shadow", "shgn" );
}

spawner()
{
	self setspawnerteam( "axis" );
}

precache()
{
	if ( codol_isModelMounted( "body_opforce_arctic_shotgun" ) )
		precacheModel( "body_opforce_arctic_shotgun" );
	character\character_coop_soldier::precache();
}
