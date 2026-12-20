// Clean-room zm_sumpf_sh map entry point.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	maps\mp\gametypes\_zombiemode::levelMain( "zm_sumpf_sh" );
	setExpFog( 128, 2200, 0.48, 0.52, 0.60, 0.35, 0, 1, 0.96, 0.70, anglesToForward( ( -30, -340, 0 ) ), 0, 90, 1 );
}
