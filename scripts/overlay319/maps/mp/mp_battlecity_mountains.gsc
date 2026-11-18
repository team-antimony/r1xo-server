// GENERATED 2026-11-17 for codoMP_319 (r1-server): level script for the 3.19.26.22 map mp_battlecity_mountains.
// Neither the QA nor the 3.19 zones ship maps/mp/mp_battlecity_mountains.gsc; the server owns it. Every name below is an asset
// of the map's own 3.19 zone: the fx script maps/mp/mp_battlecity_mountains_fx.gsc, the minimap material compass_map_mp_battlecity_mountains and vision/mp_battlecity_mountains.vision.
// No ambientPlay: the map zone carries no ambient_mp_battlecity_mountains sound alias.
// Sides follow the common default of the existing level scripts (attackers allies).
main()
{
	maps\mp\mp_battlecity_mountains_fx::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_battlecity_mountains" );
	VisionSetNaked( "mp_battlecity_mountains" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
