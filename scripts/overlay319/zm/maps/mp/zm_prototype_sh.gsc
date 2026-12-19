// Clean-room zm_prototype_sh map entry point.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	maps\mp\gametypes\_zombiemode::levelMain( "zm_prototype_sh" );
	setExpFog( 128, 2200, 0.48, 0.52, 0.60, 0.35, 0, 1, 0.74, 0.48, anglesToForward( ( -30, 173, 0 ) ), 0, 90, 1 );
}
