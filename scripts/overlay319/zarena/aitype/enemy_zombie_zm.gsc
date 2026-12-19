// Clean-room Zarena enemy_zombie_zm aitype for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self.animTree = "generic_human.atr";
	self.team = "axis";
	self.type = "zombie";
	self.accuracy = 1;
	self.health = 150;
	self.maxhealth = 150;
	self.weapon = "";
	self.secondaryweapon = "";
	self.sidearm = "";
	self.grenadeWeapon = "";
	self.grenadeAmmo = 0;
	self.csvInclude = "";
	self setEngagementMinDist( 0, 0 );
	self setEngagementMaxDist( 64, 128 );
	self.meleeattackdist = 64;
	character\character_zm_zombie::main();
}

precache()
{
	character\character_zm_zombie::precache();
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
