// Level script for the 3.19.26.22 map mp_mountain (Summit).
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	maps\mp\mp_mountain_fx::main();
	if ( !isdefined( level.createFXent ) || !level.createFXent.size )
		maps\createfx\mp_mountain_fx::main();
	maps\createart\mp_mountain_art::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_mountain" );
	VisionSetNaked( "mp_mountain" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
