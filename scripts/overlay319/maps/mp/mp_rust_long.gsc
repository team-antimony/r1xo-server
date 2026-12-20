// Level script for the 3.19.26.22 map mp_rust_long.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	maps\mp\mp_rust_long_fx::main();
	maps\createart\mp_rust_long_art::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_rust_long" );
	VisionSetNaked( "mp_rust_long" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
