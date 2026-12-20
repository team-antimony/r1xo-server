// Level script for the 3.19.26.22 map mp_subbase_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	maps\mp\mp_subbase_sh_fx::main();
	if ( !isdefined( level.createFXent ) || !level.createFXent.size )
		maps\createfx\mp_subbase_sh_fx::main();
	maps\createart\mp_subbase_sh_art::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_subbase_sh" );
	VisionSetNaked( "mp_subbase_sh" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
