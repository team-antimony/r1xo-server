// Clean-room ZM zombie_juggernaut_melee aitype matching retail .mapents classname.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self.type = "zombie";
	self.team = "axis";
	self.aiteam = "axis";
	self.accuracy = 0.3;
	self.health = 450;
	self.maxhealth = 450;
	self.goalradius = 52;
	self.goalheight = 112;
	self.meleeattackdist = 76;
	self.stopanimdistsq = 4096;
	self.safetochangescript = true;
	self.animplaybackrate = 1.0;
	if ( codol_isWeaponMounted( "m9_mp" ) )
	{
		self.aiweapon = "m9_mp";
	}
	if ( codol_isModelMounted( "c_zom_juggernaut_body_RED" ) )
	{
		self setModel( "c_zom_juggernaut_body_RED" );
	}
	else
	{
		self character\character_zm_zombie::main();
	}
}

precache()
{
	if ( codol_isModelMounted( "c_zom_juggernaut_body_RED" ) )
	{
		precacheModel( "c_zom_juggernaut_body_RED" );
	}
	character\character_zm_zombie::precache();
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
