// Clean-room r1xo-server Zarena island/region presentation state helper.
// SPDX-License-Identifier: AGPL-3.0-or-later

r1_mark_present_state( target_player, field_key, is_active )
{
	if ( !isDefined( target_player ) )
		return;
	if ( !isDefined( target_player.r1_present_flags ) )
		target_player.r1_present_flags = [];
	target_player.r1_present_flags[field_key] = is_active;
}

start_island_title( target_player )
{
	r1_mark_present_state( target_player, "island_title", true );
}

end_island_title( target_player )
{
	r1_mark_present_state( target_player, "island_title", false );
}

start_region_splash( target_player )
{
	r1_mark_present_state( target_player, "region_splash", true );
}

end_region_splash( target_player )
{
	r1_mark_present_state( target_player, "region_splash", false );
}
