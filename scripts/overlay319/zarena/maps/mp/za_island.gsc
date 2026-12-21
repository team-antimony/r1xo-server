// Clean-room za_island map entry point.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	maps\mp\gametypes\_zarena::levelMain();
	maps\mp\_compass::setupMiniMap( "compass_map_za_island" );
	setExpFog( 128, 2200, 0.48, 0.52, 0.60, 0.35, 0, 1, 0, 90 );
}
