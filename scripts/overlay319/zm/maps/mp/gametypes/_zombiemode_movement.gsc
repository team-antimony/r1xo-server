#include maps\mp\gametypes\_zombiemode_utility;

init()
{
	level.zm_slow_triggers = [];
	// The original map supplies the volume, but no movement tuning/script.
	level.zm_swamp_speed_scale = 0.5;
	if ( getDvar( "mapname" ) != "zm_sumpf_sh" )
		return;

	level.zm_slow_triggers = getEntArray( "slow_player", "targetname" );
	codolPrintLn( "CoDOL zm movement: " + level.zm_slow_triggers.size + " swamp volumes" );
}

on_spawn()
{
	self notify( "zm_movement_restart" );
	self.zm_movement_scale = 1;
	self.zm_movement_sprint = true;
	self.zm_in_swamp = false;
	self update_zone();
	self apply();
	if ( isDefined( level.zm_slow_triggers ) && level.zm_slow_triggers.size > 0 )
		self thread watch_zone();
}

watch_zone()
{
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "zm_movement_restart" );
	level endon( "end_game" );

	for ( ;; )
	{
		wait( 0.05 );
		self update_zone();
	}
}

update_zone()
{
	in_swamp = false;
	if ( self.sessionstate == "playing" && !is_true( self.zm_escaped ) &&
		isDefined( level.zm_slow_triggers ) )
	{
		for ( i = 0; i < level.zm_slow_triggers.size; i++ )
		{
			if ( isDefined( level.zm_slow_triggers[ i ] ) &&
				self isTouching( level.zm_slow_triggers[ i ] ) )
			{
				in_swamp = true;
				break;
			}
		}
	}
	if ( isDefined( self.zm_in_swamp ) && self.zm_in_swamp == in_swamp )
		return;
	self.zm_in_swamp = in_swamp;
	self apply();
}

// Keep the requested movement separate from the terrain restriction so a
// drink, revive or speed perk cannot overwrite it or lose its value on exit.
set_move_speed_scale( scale )
{
	self.zm_movement_scale = scale;
	self apply();
}

allow_sprint( allowed )
{
	self.zm_movement_sprint = allowed;
	self apply();
}

apply()
{
	scale = 1;
	if ( isDefined( self.zm_movement_scale ) )
		scale = self.zm_movement_scale;
	sprint = !isDefined( self.zm_movement_sprint ) || self.zm_movement_sprint;
	if ( is_true( self.laststand ) )
	{
		// The engine already applies its last-stand crawl multiplier.
		sprint = false;
	}
	else if ( is_true( self.zm_in_swamp ) )
	{
		scale = scale * level.zm_swamp_speed_scale;
		sprint = false;
	}
	self setMoveSpeedScale( scale );
	self allowSprint( sprint );
}
