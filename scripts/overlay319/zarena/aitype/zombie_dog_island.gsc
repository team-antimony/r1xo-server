// Clean-room Zarena zombie_dog_island aitype matching retail za_island .mapents.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self.type = "zombie";
	self.team = "axis";
	self.aiteam = "axis";
	self.health = 100;
	self.maxhealth = 100;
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
	// NOTE: C species_table has no quadruped "dog" row for category "zarena";
	// use humanoid fallback until a zarena dog species row exists.
	self character\character_zm_zombie::main();
}

precache()
{
	character\character_zm_zombie::precache();
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
