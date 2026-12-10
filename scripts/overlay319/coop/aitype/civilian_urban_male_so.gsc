// aitype\civilian_urban_male_so -- coop campaign actor for actor_civilian_urban_male_so spawners.
// SPDX-License-Identifier: AGPL-3.0-or-later

/*QUAKED actor_civilian_urban_male_so (1.0 0.25 0.0) (-16 -16 0) (16 16 72) SPAWNER FORCESPAWN UNDELETABLE PERFECTENEMYINFO DONTSHAREENEMYINFO
defaultmdl="body_urban_civ_male_aa"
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

	if ( codol_isModelMounted( "body_urban_civ_male_aa" ) )
		self setModel( "body_urban_civ_male_aa" );
	else
		self character\character_coop_soldier::main( "militia", "ar" );
}

spawner()
{
	self setspawnerteam( "neutral" );
}

precache()
{
	if ( codol_isModelMounted( "body_urban_civ_male_aa" ) )
		precacheModel( "body_urban_civ_male_aa" );
	character\character_coop_soldier::precache();
}
