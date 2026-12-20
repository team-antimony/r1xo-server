// Level script for the 3.19.26.22 map mp_cha_quad.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	maps\mp\mp_cha_quad_fx::main();
	if ( !isdefined( level.createFXent ) || !level.createFXent.size )
		maps\createfx\mp_cha_quad_fx::main();
	maps\createart\mp_cha_quad_art::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_cha_quad" );
	VisionSetNaked( "mp_cha_quad" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
