// Clean-room ZM enemy_zombie_zm aitype for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self.type = "zombie";
	self.team = "axis";
	self.aiteam = "axis";
	self.accuracy = 0.2;
	self.health = 100;
	self.maxhealth = 100;
	self.goalradius = 48;
	self.goalheight = 96;
	self.meleeattackdist = 64;
	self.stopanimdistsq = 3600;
	self.safetochangescript = true;
	self.animplaybackrate = 1.0;

	// Required by C ActorMelee() (codol_actor_lifecycle.cpp:2315).
	if ( codol_isWeaponMounted( "m9_mp" ) )
	{
		self.aiweapon = "m9_mp";
	}
	else if ( isDefined( level.zm_melee_weapon ) )
	{
		self.aiweapon = level.zm_melee_weapon;
	}

	self character\character_zm_zombie::main();
}

precache()
{
	character\character_zm_zombie::precache();
	if ( codol_isWeaponMounted( "m9_mp" ) )
	{
		precacheItem( "m9_mp" );
		level.zm_melee_weapon = "m9_mp";
	}
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
