// Clean-room ZM zombie_dog aitype matching retail .mapents classname.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self.type = "zombie";
	self.team = "axis";
	self.aiteam = "axis";
	self.accuracy = 0.2;
	self.health = 80;
	self.maxhealth = 80;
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
	// NOTE: C species_table has no quadruped "dog" row for category "zm"
	// (codol_actor_scripts.cpp); binding zombie_wolf onto generic_human
	// distorts the rig. Use humanoid fallback until a zm dog species row exists.
	self character\character_zm_zombie::main();
}

precache()
{
	character\character_zm_zombie::precache();
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
