// GENERATED 2026-11-17 for codoMP_319 (r1-server): level script for the 3.19.26.22 map mp_underground_sh.
// Neither the QA nor the 3.19 zones ship maps/mp/mp_underground_sh.gsc; the server owns it. Every name below is an asset
// of the map's own 3.19 zone: the fx script maps/mp/mp_underground_sh_fx.gsc, the minimap material compass_map_mp_underground_sh and vision/mp_underground_sh.vision.
// No ambientPlay: the map zone carries no ambient_mp_underground_sh sound alias.
// Sides follow the common default of the existing level scripts (attackers allies).
main()
{
	maps\mp\mp_underground_sh_fx::main();
	if ( !isdefined( level.createFXent ) || !level.createFXent.size )
		maps\createfx\mp_underground_sh_fx::main();
	maps\createart\mp_underground_sh_art::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_underground_sh" );
	VisionSetNaked( "mp_underground_sh" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
