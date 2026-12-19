// Clean-room ZM audio & verified 3.19 FX registry for r1xo-server 3.19.
// All FX aliases checked against r1-mod_ncs319.tsv.
// SPDX-License-Identifier: AGPL-3.0-or-later

init_audio_fx()
{
	level.zm_fx = [];
	level.zm_fx[ "powerup_on" ] = safe_load_fx( "misc/fx_zombie_powerup_on" );
	level.zm_fx[ "powerup_grab" ] = safe_load_fx( "misc/fx_zombie_powerup_grab" );
	level.zm_fx[ "powerup_wave" ] = safe_load_fx( "misc/fx_zombie_powerup_wave" );
	level.zm_fx[ "tesla_death" ] = safe_load_fx( "weapon/tesla/fx_tesla_death" );
	level.zm_fx[ "tesla_impact" ] = safe_load_fx( "maps/zombie/fx_tesla_impact_axis" );
	level.zm_fx[ "monkey_light" ] = safe_load_fx( "maps/zombie/fx_zombie_monkey_light" );
	level.zm_fx[ "brute_death" ] = safe_load_fx( "zombie/fx_zm_kingpin_death" );
}

safe_load_fx( path )
{
	if ( !isDefined( path ) || path == "" )
	{
		return undefined;
	}
	return loadFx( path );
}

zm_play_fx( key, origin )
{
	if ( !isDefined( level.zm_fx ) || !isDefined( level.zm_fx[ key ] ) )
	{
		return;
	}
	playFx( level.zm_fx[ key ], origin );
}

zm_play_global_sound( alias )
{
	if ( !isDefined( alias ) || alias == "" )
	{
		return;
	}
	players = getEntArray( "player", "classname" );
	for ( i = 0; i < players.size; i++ )
	{
		if ( isDefined( players[ i ] ) && isPlayer( players[ i ] ) )
		{
			players[ i ] playLocalSound( alias );
		}
	}
}
