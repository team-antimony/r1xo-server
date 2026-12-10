// aitype\enemy_juggernaut_so -- coop campaign actor for actor_enemy_juggernaut_so spawners.
// SPDX-License-Identifier: AGPL-3.0-or-later

/*QUAKED actor_enemy_juggernaut_so (1.0 0.25 0.0) (-16 -16 0) (16 16 72) SPAWNER FORCESPAWN UNDELETABLE PERFECTENEMYINFO DONTSHAREENEMYINFO
defaultmdl="body_complete_sp_juggernaut"
*/
main()
{
	self.animTree = "generic_human.atr";
	self.additionalAssets = "";
	self.team = "axis";
	self.type = "soldier";
	self.subclass = "juggernaut";
	self.accuracy = 0.2;
	self.health = 3600;
	self.secondaryweapon = "";
	self.sidearm = "";
	self.grenadeWeapon = "";
	self.grenadeAmmo = 0;

	aitype\enemy_coop_soldier::soldier_setup( "lmg" );

	if ( aitype\enemy_coop_soldier::scripted_character() )
		return;

	if ( codol_isModelMounted( "body_complete_sp_juggernaut" ) )
		self setModel( "body_complete_sp_juggernaut" );
	else
		self character\character_coop_soldier::main( "juggernaut", "lmg" );
}

spawner()
{
	self setspawnerteam( "axis" );
}

precache()
{
	if ( codol_isModelMounted( "body_complete_sp_juggernaut" ) )
		precacheModel( "body_complete_sp_juggernaut" );
	character\character_coop_soldier::precache();
}
