// Clean-room r1xo-server animation cycle registry for Zarena Coliseum.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	if ( isDefined( level.r1_zarena_cycle_rates ) )
		return;
	rates = spawnStruct();
	rates.walk = 0.85;
	rates.run = 1.0;
	rates.sprint = 1.25;
	rates.super_sprint = 1.35;
	level.r1_zarena_cycle_rates = rates;
}

set_zombie_run_cycle( cycle_name )
{
	if ( !isDefined( self ) )
		return;
	chosen = "run";
	if ( isDefined( cycle_name ) && cycle_name != "" )
		chosen = cycle_name;
	self.zombie_move_speed = chosen;
	rate = 1.0;
	if ( chosen == "walk" )
		rate = 0.85;
	else if ( chosen == "sprint" )
		rate = 1.25;
	else if ( chosen == "super_sprint" )
		rate = 1.35;
	self.animplaybackrate = rate;
	self.moveplaybackrate = rate;
}
