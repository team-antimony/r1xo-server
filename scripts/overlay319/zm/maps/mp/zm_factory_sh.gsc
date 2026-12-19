// Clean-room zm_factory_sh map entry point.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	maps\mp\gametypes\_zombiemode::levelMain( "zm_factory_sh" );
	setExpFog( 128, 2200, 0.48, 0.52, 0.60, 0.35, 0, 0.867, 0.929, 1, anglesToForward( ( -146.5, 311.8, 0 ) ), 0, 90, 1 );
	maps\mp\gametypes\_zm_factory_bridge::init();
}
