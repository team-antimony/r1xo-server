// Level script for the 3.19.26.22 map mp_terminal_cls.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	maps\mp\mp_terminal_cls_fx::main();
	if ( !isdefined( level.createFXent ) || !level.createFXent.size )
		maps\createfx\mp_terminal_cls_fx::main();
	maps\createart\mp_terminal_cls_art::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_terminal_cls" );
	VisionSetNaked( "mp_terminal_cls" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
