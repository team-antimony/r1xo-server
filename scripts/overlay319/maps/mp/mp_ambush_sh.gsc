// Level script for the 3.19.26.22 map mp_ambush_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	maps\mp\mp_ambush_sh_fx::main();
	if ( !isdefined( level.createFXent ) || !level.createFXent.size )
		maps\createfx\mp_ambush_sh_fx::main();
	maps\createart\mp_ambush_sh_art::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( maps\mp\_compass::materialForMap( "mp_ambush_sh" ) );
	VisionSetNaked( "mp_ambush_sh" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
