// Clean-room Zarena dog variant aitype for za_island.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self.type = "zombie";
	self.team = "axis";
	self.aiteam = "axis";
	self.health = 100;
	self.maxhealth = 100;
	self.goalradius = 40;
	self.goalheight = 64;
	self.meleeattackdist = 56;
	self.stopanimdistsq = 2500;
	self.safetochangescript = true;
	self.animplaybackrate = 1.1;
	if ( codol_isWeaponMounted( "m9_mp" ) )
	{
		self.aiweapon = "m9_mp";
	}
	// NOTE: C species_table has no quadruped "dog" row for category "zarena"
	// (codol_actor_scripts.cpp); use humanoid fallback until a species row exists.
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
