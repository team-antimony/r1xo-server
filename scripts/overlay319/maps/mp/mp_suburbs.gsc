// Level script for the 3.19.26.22 map mp_suburbs.
// SPDX-License-Identifier: AGPL-3.0-or-later
// Note: retail mp_suburbs.ff ships an SP-origin mp_suburbs_fx.gsc
// (maps\_lights::strobeLight) that cannot compile in MP, so *_fx is omitted.
main()
{
	maps\createart\mp_suburbs_art::main();
	maps\mp\_explosive_barrels::main();
	maps\mp\_load::main();

	maps\mp\_compass::setupMiniMap( "compass_map_mp_suburbs" );
	VisionSetNaked( "mp_suburbs" );

	game[ "attackers" ] = "allies";
	game[ "defenders" ] = "axis";
}
