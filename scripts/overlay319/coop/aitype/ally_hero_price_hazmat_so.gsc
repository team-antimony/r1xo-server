// aitype\ally_hero_price_hazmat_so -- coop campaign actor for actor_ally_hero_price_hazmat_so spawners.
// SPDX-License-Identifier: AGPL-3.0-or-later

/*QUAKED actor_ally_hero_price_hazmat_so (1.0 0.25 0.0) (-16 -16 0) (16 16 72) SPAWNER FORCESPAWN UNDELETABLE PERFECTENEMYINFO DONTSHAREENEMYINFO
defaultmdl="c_usa_rebirth_hazmat_body"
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

	if ( codol_isModelMounted( "c_usa_rebirth_hazmat_body" ) )
		self setModel( "c_usa_rebirth_hazmat_body" );
	else
		self character\character_coop_soldier::main( "shadow", "ar" );
}

spawner()
{
	self setspawnerteam( "allies" );
}

precache()
{
	if ( codol_isModelMounted( "c_usa_rebirth_hazmat_body" ) )
		precacheModel( "c_usa_rebirth_hazmat_body" );
	character\character_coop_soldier::precache();
}
