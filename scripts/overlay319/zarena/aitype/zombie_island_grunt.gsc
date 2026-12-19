// Clean-room Zarena zombie_island_grunt aitype matching retail za_island .mapents.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self.type = "zombie";
	self.team = "axis";
	self.aiteam = "axis";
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
	if ( codol_isModelMounted( "zombie_pirate_female_a_fullbody" ) )
	{
		self setModel( "zombie_pirate_female_a_fullbody" );
	}
	else
	{
		self character\character_zm_zombie::main();
	}
}

precache()
{
	if ( codol_isModelMounted( "zombie_pirate_female_a_fullbody" ) )
	{
		precacheModel( "zombie_pirate_female_a_fullbody" );
	}
	character\character_zm_zombie::precache();
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
