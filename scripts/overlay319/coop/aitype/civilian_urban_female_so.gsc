// aitype\civilian_urban_female_so -- coop campaign actor for actor_civilian_urban_female_so spawners.
// SPDX-License-Identifier: AGPL-3.0-or-later

/*QUAKED actor_civilian_urban_female_so (1.0 0.25 0.0) (-16 -16 0) (16 16 72) SPAWNER FORCESPAWN UNDELETABLE PERFECTENEMYINFO DONTSHAREENEMYINFO
defaultmdl="body_city_civ_female_a"
*/
main()
{
	self.animTree = "generic_human.atr";
	self.additionalAssets = "";
	self.team = "neutral";
	self.type = "soldier";
	self.subclass = "regular";
	self.accuracy = 0.5;
	self.health = 100;
	self.secondaryweapon = "";
	self.sidearm = "";
	self.grenadeWeapon = "";
	self.grenadeAmmo = 0;

	self.weapon = "";

	if ( aitype\enemy_coop_soldier::scripted_character() )
		return;

	if ( codol_isModelMounted( "body_city_civ_female_a" ) )
		self setModel( "body_city_civ_female_a" );
	else
		self character\character_coop_soldier::main( "militia", "ar" );
}

spawner()
{
	self setspawnerteam( "neutral" );
}

precache()
{
	if ( codol_isModelMounted( "body_city_civ_female_a" ) )
		precacheModel( "body_city_civ_female_a" );
	character\character_coop_soldier::precache();
}
