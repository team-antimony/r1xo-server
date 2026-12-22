// SPDX-License-Identifier: AGPL-3.0-or-later
// Level script for CoDOL 3.19 map mp_battlecity_mountains.
// Verified against retail 3.19 DMZ demo captures: ambient amb_dmz_mtn_ext,
// minimap compass_map_mp_battlecity_mountains, baseline vision mp_battlecity_mountains.
main()
{
	maps\mp\mp_battlecity_mountains_fx::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_battlecity_mountains" );
	VisionSetNaked( "mp_battlecity_mountains" );
	ambientPlay( "amb_dmz_mtn_ext" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
