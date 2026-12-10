// aitype\enemy_favela_deserteagle_so -- coop campaign actor for actor_enemy_favela_deserteagle_so spawners.
// SPDX-License-Identifier: AGPL-3.0-or-later

/*QUAKED actor_enemy_favela_deserteagle_so (1.0 0.25 0.0) (-16 -16 0) (16 16 72) SPAWNER FORCESPAWN UNDELETABLE PERFECTENEMYINFO DONTSHAREENEMYINFO
defaultmdl="body_militia_assault_aa_blk"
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

	aitype\enemy_coop_soldier::soldier_setup( "pistol" );

	if ( aitype\enemy_coop_soldier::scripted_character() )
		return;

	if ( codol_isModelMounted( "body_militia_assault_aa_blk" ) )
		self setModel( "body_militia_assault_aa_blk" );
	else
		self character\character_coop_soldier::main( "shadow", "pistol" );
}

spawner()
{
	self setspawnerteam( "axis" );
}

precache()
{
	if ( codol_isModelMounted( "body_militia_assault_aa_blk" ) )
		precacheModel( "body_militia_assault_aa_blk" );
	character\character_coop_soldier::precache();
}
