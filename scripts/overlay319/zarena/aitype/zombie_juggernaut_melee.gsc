// Clean-room Zarena juggernaut_melee aitype matching the 3.19 actor_zombie_juggernaut_melee contract.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self.type = "zombie_juggernaut_melee";
	self.team = "axis";
	self.aiteam = "axis";
	self.health = 450;
	self.maxhealth = 450;
	self.goalradius = 52;
	self.goalheight = 112;
	self.meleeattackdist = 64;
	self.stopanimdistsq = 1024;
	self.safetochangescript = true;
	self.animplaybackrate = 1;
	self.moveplaybackrate = 1;
	self setEngagementMinDist( 0, 0 );
	self setEngagementMaxDist( 64, 128 );
	model = undefined;
	if ( codol_isModelMounted( "za_island_goliath_heavy_tourist" ) )
	{
		model = "za_island_goliath_heavy_tourist";
	}
	else if ( codol_isModelMounted( "c_zom_juggernaut_body_red" ) )
	{
		model = "c_zom_juggernaut_body_red";
	}
	if ( isDefined( model ) )
	{
		self setModel( model );
		self setModelScale( 1.25 );
	}
	else
	{
		self character\character_zm_zombie::main();
	}
}

precache()
{
	if ( codol_isModelMounted( "za_island_goliath_heavy_tourist" ) )
	{
		precacheModel( "za_island_goliath_heavy_tourist" );
	}
	if ( codol_isModelMounted( "c_zom_juggernaut_body_red" ) )
	{
		precacheModel( "c_zom_juggernaut_body_red" );
	}
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
