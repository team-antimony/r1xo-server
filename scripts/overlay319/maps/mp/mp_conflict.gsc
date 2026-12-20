// GENERATED 2026-11-17 for codoMP_319 (r1-server): level script for the 3.19.26.22 map mp_conflict.
// Neither the QA nor the 3.19 zones ship maps/mp/mp_conflict.gsc; the server owns it. Every name below is an asset
// of the map's own 3.19 zone: the fx script maps/mp/mp_conflict_fx.gsc, the minimap material compass_map_mp_conflict and vision/mp_conflict.vision.
// No ambientPlay: the map zone carries no ambient_mp_conflict sound alias.
// Sides follow the common default of the existing level scripts (attackers allies).
main()
{
	maps\mp\mp_conflict_fx::main();
	if ( !isdefined( level.createFXent ) || !level.createFXent.size )
		maps\createfx\mp_conflict_fx::main();
	maps\createart\mp_conflict_art::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_conflict" );
	VisionSetNaked( "mp_conflict" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
