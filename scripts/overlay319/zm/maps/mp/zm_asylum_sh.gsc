// Clean-room zm_asylum_sh map entry point.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_zones;

main()
{
	level.zm_initial_zone = "west_downstairs_zone";
	level.zm_map_csv = "mp/zombiemode_asylum.csv";
	maps\mp\gametypes\zm::main();
	register_adjacent( "west_downstairs_zone", "north_downstairs_zone", "north_door1" );
	register_adjacent( "west_downstairs_zone", "west2_downstairs_zone", "south_access_1" );
	register_adjacent( "north_downstairs_zone", "north_upstairs_zone", "north_upstairs_blocker" );
	register_adjacent( "west2_downstairs_zone", "south_upstairs_zone", "south_upstairs_blocker" );
	register_adjacent( "north_upstairs_zone", "north2_upstairs_zone", "upstairs_north_door1" );
	register_adjacent( "north2_upstairs_zone", "power_upstairs_zone", "upstairs_north_door2" );
	register_adjacent( "south_upstairs_zone", "south2_upstairs_zone", "magic_box_south" );
	register_adjacent( "north_upstairs_zone", "kitchen_upstairs_zone", "magic_box_north" );
}
