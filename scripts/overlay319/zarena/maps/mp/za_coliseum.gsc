// Clean-room za_coliseum map entry point.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	maps\mp\gametypes\_zarena::levelMain();
	maps\mp\_compass::setupMiniMap( "compass_map_za_coliseum" );
	setExpFog( 128, 2200, 0.45, 0.46, 0.50, 0.30, 0, 1, 0, 90 );
}
