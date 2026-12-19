// Clean-room Zarena juggernaut variant aitype for za_island.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self.type = "zombie";
	self.team = "axis";
	self.aiteam = "axis";
	self.health = 650;
	self.maxhealth = 650;
	self.goalradius = 56;
	self.goalheight = 112;
	self.meleeattackdist = 72;
	self.stopanimdistsq = 4096;
	self.safetochangescript = true;
	self.animplaybackrate = 0.9;
	if ( codol_isWeaponMounted( "m9_mp" ) )
	{
		self.aiweapon = "m9_mp";
	}
	if ( codol_isModelMounted( "c_zom_goliath_melee" ) )
	{
		self setModel( "c_zom_goliath_melee" );
	}
	else
	{
		self character\character_zm_zombie::main();
	}
}

precache()
{
	if ( codol_isModelMounted( "c_zom_goliath_melee" ) )
	{
		precacheModel( "c_zom_goliath_melee" );
	}
	character\character_zm_zombie::precache();
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
