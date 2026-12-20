// Level script for the 3.19.26.22 map mp_shipment_long.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	maps\mp\mp_shipment_long_fx::main();
	if ( !isdefined( level.createFXent ) || !level.createFXent.size )
		maps\createfx\mp_shipment_long_fx::main();
	maps\createart\mp_shipment_long_art::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_shipment_long" );
	VisionSetNaked( "mp_shipment_long" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
