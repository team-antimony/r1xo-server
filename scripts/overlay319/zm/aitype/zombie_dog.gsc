// Clean-room ZM zombie_dog aitype matching the 3.19 actor_zombie_dog contract.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self.type = "zombie_dog";
	self.team = "axis";
	self.aiteam = "axis";
	self.health = 150;
	self.maxhealth = 150;
	self.goalradius = 40;
	self.goalheight = 64;
	self.meleeattackdist = 64;
	self.stopanimdistsq = 1024;
	self.safetochangescript = true;
	self.animplaybackrate = 1;
	self.moveplaybackrate = 1;
	self setEngagementMinDist( 0, 0 );
	self setEngagementMaxDist( 64, 128 );
	if ( codol_isModelMounted( "zombie_wolf" ) )
	{
		self setModel( "zombie_wolf" );
	}
	else
	{
		self character\character_zm_zombie::main();
	}
}

precache()
{
	if ( codol_isModelMounted( "zombie_wolf" ) )
	{
		precacheModel( "zombie_wolf" );
	}
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
