// SPDX-License-Identifier: AGPL-3.0-or-later
// Level script for the 3.19.26.22 map mp_overwatch_sh.
main()
{
	maps\mp\mp_overwatch_sh_fx::main();
	if ( !isdefined( level.createFXent ) || !level.createFXent.size )
		maps\createfx\mp_overwatch_sh_fx::main();
	maps\createart\mp_overwatch_sh_art::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_overwatch_sh" );
	VisionSetNaked( "mp_overwatch_sh" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
