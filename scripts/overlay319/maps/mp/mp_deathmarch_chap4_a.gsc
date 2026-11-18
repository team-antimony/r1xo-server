// GENERATED 2026-11-17 for codoMP_319 (r1-server): level script for the 3.19.26.22 map mp_deathmarch_chap4_a.
// Neither the QA nor the 3.19 zones ship maps/mp/mp_deathmarch_chap4_a.gsc; the server owns it. Every name below is an asset
// of the map's own 3.19 zone: the fx script maps/mp/mp_deathmarch_chap4_a_fx.gsc, the minimap material compass_map_mp_deathmarch_chap4_a and vision/mp_deathmarch_chap4_a.vision.
// No ambientPlay: the map zone carries no ambient_mp_deathmarch_chap4_a sound alias.
// Sides follow the common default of the existing level scripts (attackers allies).
main()
{
	maps\mp\mp_deathmarch_chap4_a_fx::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_deathmarch_chap4_a" );
	VisionSetNaked( "mp_deathmarch_chap4_a" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
