// aitype\ally_taskforce_arctic_ar_so -- coop campaign actor for actor_ally_taskforce_arctic_ar_so spawners.
// SPDX-License-Identifier: AGPL-3.0-or-later

/*QUAKED actor_ally_taskforce_arctic_ar_so (1.0 0.25 0.0) (-16 -16 0) (16 16 72) SPAWNER FORCESPAWN UNDELETABLE PERFECTENEMYINFO DONTSHAREENEMYINFO
defaultmdl="body_seal_soccom_assault_a"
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

	if ( codol_isModelMounted( "body_seal_soccom_assault_a" ) )
		self setModel( "body_seal_soccom_assault_a" );
	else
		self character\character_coop_soldier::main( "shadow", "ar" );
}

spawner()
{
	self setspawnerteam( "allies" );
}

precache()
{
	if ( codol_isModelMounted( "body_seal_soccom_assault_a" ) )
		precacheModel( "body_seal_soccom_assault_a" );
	character\character_coop_soldier::precache();
}
