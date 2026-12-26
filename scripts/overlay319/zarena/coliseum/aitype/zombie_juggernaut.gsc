// Build164 zarena 胖子 (Heavy/Goliath) — native species row "zombie_juggernaut"
// (animtree generic_human selector 3, animlist 0x08; animscripts
// maps/mp/animscripts/zm_juggernaut_*). Use the full-body island tourist
// giant; the old c_zom_goliath_melee binding resolved to the void model.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	self.animTree = "generic_human.atr";
	self.team = "axis";
	self.type = "zombie_juggernaut";
	self.zarena_no_emp_roar = true;
	self.health = 600;
	self.weapon = "";
	self.secondaryweapon = "";
	self.sidearm = "";
	self.grenadeWeapon = "";
	self.grenadeAmmo = 0;
	self.csvInclude = "";
	if ( codol_isModelMounted( "za_island_goliath_heavy_tourist" ) )
		self setModel( "za_island_goliath_heavy_tourist" );
	else if ( codol_isModelMounted( "c_zom_goliath_melee" ) )
		self setModel( "c_zom_goliath_melee" );
	self setModelScale( 1.15 );
	self setEngagementMinDist( 0, 0 );
	self setEngagementMaxDist( 64, 128 );
}

spawner()
{
	self setspawnerteam( "axis" );
}

precache()
{
	if ( codol_isModelMounted( "za_island_goliath_heavy_tourist" ) )
		precacheModel( "za_island_goliath_heavy_tourist" );
	else if ( codol_isModelMounted( "c_zom_goliath_melee" ) )
		precacheModel( "c_zom_goliath_melee" );
}
