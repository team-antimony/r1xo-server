// Clean-room zm_prototype_sh map entry point.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_zones;

main()
{
	level.zm_initial_zone = "start_zone";
	level.zm_map_csv = "";
	maps\mp\gametypes\zm::main();
	register_adjacent( "start_zone", "upstairs_zone", "start_2_upstairs" );
	register_adjacent( "start_zone", "box_zone", "start_2_box" );
	register_adjacent( "box_zone", "upstairs_zone", "box_2_upstairs" );
}
