// Clean-room ZM zombie_juggernaut_melee aitype matching the 3.19 actor_zombie_juggernaut_melee contract.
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
	if ( codol_isModelMounted( "c_zom_juggernaut_body_red" ) )
	{
		self setModel( "c_zom_juggernaut_body_red" );
		if ( codol_isModelMounted( "c_zom_juggernaut_head_red" ) )
		{
			self attach( "c_zom_juggernaut_head_red", "", true );
			self.headModel = "c_zom_juggernaut_head_red";
		}
		self setModelScale( 1.3 );
	}
	else
	{
		self character\character_zm_zombie::main();
	}
}

precache()
{
	if ( codol_isModelMounted( "c_zom_juggernaut_body_red" ) )
	{
		precacheModel( "c_zom_juggernaut_body_red" );
	}
	if ( codol_isModelMounted( "c_zom_juggernaut_head_red" ) )
	{
		precacheModel( "c_zom_juggernaut_head_red" );
	}
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
