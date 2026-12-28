// Level script for the 3.19.26.22 map mp_hunted_spring.
// SPDX-License-Identifier: AGPL-3.0-or-later
// Note: retail mp_hunted_spring.ff ships an SP-origin mp_hunted_spring_fx.gsc
// (#include common_scripts\shared) that cannot compile in MP, so *_fx is omitted.
main()
{
	maps\createart\mp_hunted_spring_art::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_hunted" );
	VisionSetNaked( "hunted" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
