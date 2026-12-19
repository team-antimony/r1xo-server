// Clean-room zm_factory_sh map entry point.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_zones;

main()
{
	level.zm_initial_zone = "receiver_zone";
	level.zm_map_csv = "";
	maps\mp\gametypes\zm::main();
	register_adjacent( "receiver_zone", "outside_south_zone", "enter_tp_south" );
	register_adjacent( "receiver_zone", "outside_west_zone", "enter_outside_west" );
	register_adjacent( "receiver_zone", "outside_east_zone", "enter_outside_east" );
	register_adjacent( "outside_west_zone", "tp_west_zone", "enter_tp_west" );
	register_adjacent( "outside_east_zone", "tp_east_zone", "enter_tp_east" );
	register_adjacent( "outside_east_zone", "wnuen_zone", "enter_wnuen_building" );
	register_adjacent( "wnuen_zone", "wnuen_bridge_zone", "enter_wnuen_loading_dock" );
	register_adjacent( "outside_west_zone", "warehouse_bottom_zone", "enter_warehouse_building" );
	register_adjacent( "warehouse_bottom_zone", "warehouse_top_zone", "enter_warehouse_second_floor" );
	register_adjacent( "outside_south_zone", "tp_south_zone", "enter_tp_south" );
	register_adjacent( "outside_south_zone", "bridge_zone", "power_on" );
}
