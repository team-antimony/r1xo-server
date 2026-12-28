// Level script for the 3.19.26.22 map mp_boomtown.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	maps\mp\mp_boomtown_fx::main();
	if ( !isdefined( level.createFXent ) || !level.createFXent.size )
		maps\createfx\mp_boomtown_fx::main();
	maps\createart\mp_boomtown_art::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_boomtown" );
	VisionSetNaked( "mp_boomtown" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
