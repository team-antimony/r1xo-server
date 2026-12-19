// Clean-room ZM zombie_juggernaut aitype matching retail .mapents classname.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self.type = "zombie";
	self.team = "axis";
	self.aiteam = "axis";
	self.accuracy = 0.35;
	self.health = 600;
	self.maxhealth = 600;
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
	if ( codol_isModelMounted( "c_zom_juggernaut_body1" ) )
	{
		self setModel( "c_zom_juggernaut_body1" );
	}
	else
	{
		self character\character_zm_zombie::main();
	}
}

precache()
{
	if ( codol_isModelMounted( "c_zom_juggernaut_body1" ) )
	{
		precacheModel( "c_zom_juggernaut_body1" );
	}
	character\character_zm_zombie::precache();
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
