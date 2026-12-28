// Level script for the 3.19.26.22 map mp_con_spring.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	// Retail mp_con_spring.ff omits minimap_corner in its base MapEnts; the
	// compass_map_contingency bounds live in coop_evasion_mp_con_spring.ff.
	if ( getEntArray( "minimap_corner", "targetname" ).size == 0 )
	{
		c0 = spawn( "script_origin", ( -3328, 12032, 128 ) );
		c0.targetname = "minimap_corner";
		c1 = spawn( "script_origin", ( -40960, -25600, 128 ) );
		c1.targetname = "minimap_corner";
	}

	maps\mp\mp_con_spring_fx::main();
	if ( !isdefined( level.createFXent ) || !level.createFXent.size )
		maps\createfx\mp_con_spring_fx::main();
	maps\createart\mp_con_spring_art::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_contingency" );
	VisionSetNaked( "mp_con_spring" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
