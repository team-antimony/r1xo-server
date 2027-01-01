// Clean-room Zombies dog aitype for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self applyDogDefaults();
	self applyDogModel();
}

applyDogDefaults()
{
	baseHp = 150;
	self.type = "zombie_dog";
	self.team = "axis";
	self.aiteam = "axis";
	self.health = baseHp;
	self.maxhealth = baseHp;
	self.goalradius = 40;
	self.goalheight = 64;
	self.meleeattackdist = 64;
	self.stopanimdistsq = 1024;
	self.safetochangescript = true;
	self.animplaybackrate = 1.0;
	self.moveplaybackrate = 1.0;
	self setEngagementMinDist( 0, 0 );
	self setEngagementMaxDist( 64, 128 );
}

applyDogModel()
{
	dogModel = "zombie_wolf";
	if ( codol_isModelMounted( dogModel ) )
		self setModel( dogModel );
	else
		self character\character_zm_zombie::main();
}

precache()
{
	dogModel = "zombie_wolf";
	if ( codol_isModelMounted( dogModel ) )
		precacheModel( dogModel );
	character\character_zm_zombie::precache();
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
