// Clean-room Zarena zombie_keggernaut aitype matching retail za_island .mapents.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self.type = "zombie";
	self.team = "axis";
	self.aiteam = "axis";
	self.health = 350;
	self.maxhealth = 350;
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
	if ( codol_isModelMounted( "za_island_powderkeg_pirate_fullbody" ) )
	{
		self setModel( "za_island_powderkeg_pirate_fullbody" );
	}
	else
	{
		self character\character_zm_zombie::main();
	}
}

precache()
{
	if ( codol_isModelMounted( "za_island_powderkeg_pirate_fullbody" ) )
	{
		precacheModel( "za_island_powderkeg_pirate_fullbody" );
	}
	character\character_zm_zombie::precache();
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
