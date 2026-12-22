// Clean-room zm_factory_sh map entry point.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	maps\mp\gametypes\_zombiemode::levelMain( "zm_factory_sh" );
	maps\mp\gametypes\_zm_factory_bridge::init();
}
