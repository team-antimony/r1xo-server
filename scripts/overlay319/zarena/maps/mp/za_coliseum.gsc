// za_coliseum level script.
//
// Per-category level entry point for the second shipped zarena map
// (za_coliseum; mounts common_gametype_zombie_arena, zarena_addon_za_coliseum,
// za_coliseum_const, za_coliseum_load, za_coliseum). Mirrors za_island.gsc:
// does not compile multiplayer _load/_compass or map CreateFX rawfiles, which
// the client runs locally out of the map zone.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	maps\mp\gametypes\_zarena::levelMain();

	// Base atmospheric haze; vision/sun rawfiles load from the map zone.
	setExpFog( 128, 2200, 0.45, 0.46, 0.50, 0.30, 0 );
}
