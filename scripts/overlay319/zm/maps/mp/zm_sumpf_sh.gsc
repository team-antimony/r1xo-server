// Clean-room zm_sumpf_sh map entry point.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_zones;

main()
{
	level.zm_initial_zone = "center_building_upstairs";
	level.zm_map_csv = "";
	maps\mp\gametypes\zm::main();
	register_adjacent( "center_building_upstairs", "center_building_combined", "unlock_hospital_downstairs" );
	register_adjacent( "center_building_upstairs", "center_building_upstairs_buy", "unlock_hospital_upstairs" );
	register_adjacent( "center_building_combined", "southwest_outside", "sw_magic_box" );
	register_adjacent( "southwest_outside", "southwest_building", "southwest_building_unlocked" );
	register_adjacent( "center_building_combined", "northwest_outside", "nw_magic_box" );
	register_adjacent( "northwest_outside", "northwest_building", "northwest_building_unlocked" );
	register_adjacent( "center_building_combined", "northeast_outside", "ne_magic_box" );
	register_adjacent( "northeast_outside", "northeast_building", "northeast_building_unlocked" );
	register_adjacent( "center_building_combined", "southeast_outside", "se_magic_box" );
	register_adjacent( "southeast_outside", "southeast_building", "southeast_building_unlocked" );
}
