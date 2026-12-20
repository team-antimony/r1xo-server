// Clean-room Zarena HUD: wave dvars, boss bar (3448/3449), and summary banners.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;

init_announcer()
{
	init_boss_hud();
}

init_boss_hud()
{
	maps\mp\gametypes\_zarena_waves::set_dvar( "3448", 0 );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3449", 0 );
}

update_boss_hud( hp, maxhp )
{
	if ( !isDefined( hp ) || hp <= 0 )
	{
		maps\mp\gametypes\_zarena_waves::set_dvar( "3448", 0 );
		maps\mp\gametypes\_zarena_waves::set_dvar( "3449", 0 );
		return;
	}
	if ( !isDefined( maxhp ) )
	{
		if ( isDefined( level.zarena_boss_maxhp ) )
		{
			maxhp = level.zarena_boss_maxhp;
		}
		else
		{
			maxhp = hp;
		}
	}
	if ( maxhp <= 0 )
	{
		maxhp = 1;
	}
	pct = int( hp * 100.0 / maxhp );
	if ( pct < 0 )
	{
		pct = 0;
	}
	if ( pct > 100 )
	{
		pct = 100;
	}
	maps\mp\gametypes\_zarena_waves::set_dvar( "3448", 1 );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3449", pct );
}

announce( alias )
{
	if ( isDefined( alias ) && alias != "" )
	{
		za_log( "announcer " + alias );
	}
}

announce_countdown( seconds )
{
	if ( seconds >= 1 && seconds <= 5 )
	{
		announce( "za_m1_countdown" + seconds );
	}
}

play_skill_fx( origin )
{
	za_log( "skill effect at " + origin );
}

play_boss_death_fx( origin )
{
	za_log( "boss death effect at " + origin );
}

present_wave_summary( clearedWave )
{
	players = za_get_players();
	bonus = 250 * clearedWave;
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		maps\mp\gametypes\_zarena::add_points( p, bonus );
		p iprintlnbold( "Wave " + clearedWave + " Complete! (+" + bonus + " pts)" );
	}
}
