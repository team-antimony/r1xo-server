// Level script for the 3.19.26.22 map mp_cargoship.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	maps\mp\mp_cargoship_fx::main();
	if ( !isdefined( level.createFXent ) || !level.createFXent.size )
		maps\createfx\mp_cargoship_fx::main();
	maps\createart\mp_cargoship_art::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_cargoship" );
	VisionSetNaked( "mp_cargoship" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
