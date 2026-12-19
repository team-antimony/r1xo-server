// Clean-room Zarena enemy_zombie_zm aitype for za_island (r1xo-server 3.19).
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self.type = "zombie";
	self.team = "axis";
	self.aiteam = "axis";
	self.accuracy = 0.25;
	self.health = 120;
	self.maxhealth = 120;
	self.goalradius = 48;
	self.goalheight = 96;
	self.meleeattackdist = 64;
	self.stopanimdistsq = 3600;
	self.safetochangescript = true;
	self.animplaybackrate = 1.0;

	if ( codol_isWeaponMounted( "m9_mp" ) )
	{
		self.aiweapon = "m9_mp";
	}
	self character\character_zm_zombie::main();
}

precache()
{
	character\character_zm_zombie::precache();
	if ( codol_isWeaponMounted( "m9_mp" ) )
	{
		precacheItem( "m9_mp" );
	}
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
