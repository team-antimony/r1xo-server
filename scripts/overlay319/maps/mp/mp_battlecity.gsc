// SPDX-License-Identifier: AGPL-3.0-or-later
// Level script for CoDOL 3.19 map mp_battlecity.
// Verified against retail 3.19 DMZ demo captures: ambient amb_dmz_ext_wind_med_tonal,
// minimap compass_map_mp_battlecity, baseline vision mp_battlecity.
main()
{
	maps\mp\mp_battlecity_fx::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_battlecity" );
	VisionSetNaked( "mp_battlecity" );
	ambientPlay( "amb_dmz_ext_wind_med_tonal" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
