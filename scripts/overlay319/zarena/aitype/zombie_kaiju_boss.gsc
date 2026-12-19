// Clean-room Zarena zombie_kaiju_boss aitype matching retail za_island .mapents.
// NOTE: retail model has 134 bones > native 128-bone limit (C-side follow-up).
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self.type = "zombie";
	self.team = "axis";
	self.aiteam = "axis";
	self.health = 2500;
	self.maxhealth = 2500;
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
	if ( codol_isModelMounted( "za_island_zombieboss_kaiju" ) )
	{
		self setModel( "za_island_zombieboss_kaiju" );
	}
	else
	{
		self character\character_zm_zombie::main();
	}
}

precache()
{
	if ( codol_isModelMounted( "za_island_zombieboss_kaiju" ) )
	{
		precacheModel( "za_island_zombieboss_kaiju" );
	}
	character\character_zm_zombie::precache();
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
