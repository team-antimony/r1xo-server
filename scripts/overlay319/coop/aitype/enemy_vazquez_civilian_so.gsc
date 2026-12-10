// aitype\enemy_vazquez_civilian_so -- coop campaign actor for actor_enemy_vazquez_civilian_so spawners.
// SPDX-License-Identifier: AGPL-3.0-or-later

/*QUAKED actor_enemy_vazquez_civilian_so (1.0 0.25 0.0) (-16 -16 0) (16 16 72) SPAWNER FORCESPAWN UNDELETABLE PERFECTENEMYINFO DONTSHAREENEMYINFO
defaultmdl="body_vil_mac_suit"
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

	if ( codol_isModelMounted( "body_vil_mac_suit" ) )
		self setModel( "body_vil_mac_suit" );
	else
		self character\character_coop_soldier::main( "militia", "ar" );
}

spawner()
{
	self setspawnerteam( "axis" );
}

precache()
{
	if ( codol_isModelMounted( "body_vil_mac_suit" ) )
		precacheModel( "body_vil_mac_suit" );
	character\character_coop_soldier::precache();
}
