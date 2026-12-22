// SPDX-License-Identifier: AGPL-3.0-or-later
// Level script for CoDOL 3.19 map mp_battlecity_mountains_td.
// Uses the Battle City Mountains exterior ambient verified in retail 3.19 DMZ demos.
main()
{
	maps\mp\mp_battlecity_mountains_td_fx::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_battlecity_mountains_td" );
	ambientPlay( "amb_dmz_mtn_ext" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
