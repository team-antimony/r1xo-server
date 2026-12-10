// Level script for the 3.19.26.22 map mp_dr_cistern.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	maps\mp\mp_dr_cistern_fx::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_dr_cistern" );
	VisionSetNaked( "mp_dr_cistern" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
