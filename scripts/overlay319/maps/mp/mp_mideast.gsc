// Level script for the 3.19.26.22 map mp_mideast.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	maps\mp\mp_mideast_fx::main();
	if ( !isdefined( level.createFXent ) || !level.createFXent.size )
		maps\createfx\mp_mideast_fx::main();
	maps\createart\mp_mideast_art::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_mideast" );
	VisionSetNaked( "mp_mideast" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
