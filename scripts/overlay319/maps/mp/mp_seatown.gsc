// Level script for the 3.19.26.22 map mp_seatown.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	maps\mp\mp_seatown_fx::main();
	if ( !isdefined( level.createFXent ) || !level.createFXent.size )
		maps\createfx\mp_seatown_fx::main();
	maps\createart\mp_seatown_art::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_seatown" );
	VisionSetNaked( "mp_seatown" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
