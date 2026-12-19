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
	if ( codol_isModelMounted( "zombie_dog_dlc" ) )
	{
		self setModel( "zombie_dog_dlc" );
	}
	else
	{
		self character\character_zm_zombie::main();
	}
}

precache()
{
	if ( codol_isModelMounted( "zombie_dog_dlc" ) )
	{
		precacheModel( "zombie_dog_dlc" );
	}
	character\character_zm_zombie::precache();
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
