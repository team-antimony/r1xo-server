// za_island level script.
//
// GScr_LoadScripts asks for exactly one module, maps/mp/<mapname>, for every
// asset category (src/scr_vm_main.c), and the per-category source root is what
// makes that file zarena's rather than multiplayer's. Without this file the
// server prints "no level script for za_island" and the map runs with no
// per-map setup at all -- and because the shared tree has no maps/mp/
// za_island.gsc either, there is nothing for it to fall back to.
//
// mp/basemaps.arena gives za_island gametype "zarena" (the shipped playlist
// trio 135/140/143 carries `script zarena`), so the zarena rules script plus
// this file is the whole per-map contract.
//
// DELIBERATELY NOT HERE, and why:
//
//  * maps/mp/_load::main() -- the multiplayer level loader; naming it compiles
//    the whole multiplayer chain (100 scripts) into a zarena match.
//  * maps/mp/za_island_fx::main() and maps/createfx/za_island_fx.gsc -- the
//    map's ambient effects are drawn by C1 itself: on every map load the
//    client reads the rawfiles out of the map zone with its own parser and
//    plays them locally (the zm category measured this at C1 0x42df70; see
//    zm/maps/mp/zm_prototype_sh.gsc).
//  * maps/mp/_compass::setupMiniMap -- _compass is a multiplayer module; the
//    shipped zarena HUD keys off MPUI_ZA_ISLAND instead.

main()
{
	maps\mp\gametypes\_zarena::levelMain();

	// Sea air: a light warm haze over the beach approaches. V1 keeps the
	// vanilla-atmosphere convention the zm level scripts established; the
	// shipped vision/sun rawfiles come out of the zone with the map itself.
	// The 7-argument form is start, halfway, r, g, b, opacity, transition
	// seconds. The earlier 10-argument call mixed in sun-fog fields the
	// retained builtin does not accept (IW4/C1 take 7 or 14); the sun
	// extension is authored in sun/za_island.sun, so the base fog is enough.
	setExpFog( 128, 2200, 0.48, 0.52, 0.60, 0.35, 0 );
}
