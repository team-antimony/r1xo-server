// Clean-room ZM zombie_juggernaut_melee_red aitype matching retail .mapents.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self.type = "zombie";
	self.team = "axis";
	self.aiteam = "axis";
	self.health = 520;
	self.maxhealth = 520;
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
