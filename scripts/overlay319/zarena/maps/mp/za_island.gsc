// Clean-room za_island map entry point.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	maps\mp\gametypes\_zarena::levelMain();
	setExpFog( 128, 2200, 0.48, 0.52, 0.60, 0.35, 0 );
}
