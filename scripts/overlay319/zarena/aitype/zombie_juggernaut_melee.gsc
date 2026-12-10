// Build164 zarena 自爆怪 (Keggernaut, powder-keg bomber) and 炮手 (Cannoneer)
// base — native species row "zombie_juggernaut_melee" (animtree generic_human
// selector 3, animlist 0x08; animscripts maps/mp/animscripts/zm_juggernaut_*).
// The wave loop overrides the body per composition token: the keggernaut gets
// the island's authored powder-keg pirate body, the cannoneer the goliath
// cannon body (both setModel'd right after spawn, precached below).
// SPDX-License-Identifier: AGPL-3.0-or-later
body_model()
{
	if ( codol_isModelMounted( "za_island_powderkeg_pirate_fullbody" ) )
		return "za_island_powderkeg_pirate_fullbody";
	if ( codol_isModelMounted( "c_zom_sprinter_body" ) )
		return "c_zom_sprinter_body";
	if ( codol_isModelMounted( "c_zom_goliath_melee" ) )
		return "c_zom_goliath_melee";
	return undefined;
}

main()
{
	self.animTree = "generic_human.atr";
	self.team = "axis";
	self.type = "zombie_juggernaut_melee";
	self.health = 400;
	self.weapon = "";
	self.secondaryweapon = "";
	self.sidearm = "";
	self.grenadeWeapon = "";
	self.grenadeAmmo = 0;
	self.csvInclude = "";
	model = body_model();
	if ( isDefined( model ) )
		self setModel( model );
	self setEngagementMinDist( 0, 0 );
	self setEngagementMaxDist( 64, 128 );
}

spawner()
{
	self setspawnerteam( "axis" );
}

precache()
{
	model = body_model();
	if ( isDefined( model ) )
		precacheModel( model );
	if ( codol_isModelMounted( "za_island_goliath_cannon_pirate" ) )
		precacheModel( "za_island_goliath_cannon_pirate" );
}
