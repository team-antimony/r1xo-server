// Level script for the 3.19.26.22 map mp_firingrange.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	maps\mp\mp_firingrange_fx::main();
	if ( !isdefined( level.createFXent ) || !level.createFXent.size )
		maps\createfx\mp_firingrange_fx::main();
	maps\createart\mp_firingrange_art::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_firingrange" );
	VisionSetNaked( "mp_firingrange" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
