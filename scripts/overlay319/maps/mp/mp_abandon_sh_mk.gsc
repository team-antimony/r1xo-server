// Level script for the 3.19.26.22 map mp_abandon_sh_mk.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	maps\mp\mp_abandon_sh_mk_fx::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_abandon_sh_mk" );
	VisionSetNaked( "mp_abandon_sh_mk" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
