// Clean-room Zarena announcer (verified za_m1_* aliases), boss HUD, and skill FX.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;

init_announcer()
{
	level.za_fx_sparkler = loadFx( "zombie/arena/fire_sparkler" );
	level.za_fx_boss_death = loadFx( "zombie/fx_zm_kingpin_death" );
	init_boss_hud();
}

init_boss_hud()
{
	hud = newHudElem();
	hud.alignX = "center";
	hud.alignY = "top";
	hud.horzAlign = "center";
	hud.vertAlign = "top";
	hud.x = 0;
	hud.y = 18;
	hud.fontScale = 1.4;
	hud.color = ( 1.0, 0.35, 0.2 );
	hud.alpha = 0.0;
	level.za_boss_hud = hud;
}

update_boss_hud( hp )
{
	if ( !isDefined( level.za_boss_hud ) )
	{
		return;
	}
	if ( hp <= 0 )
	{
		level.za_boss_hud.alpha = 0.0;
		return;
	}
	level.za_boss_hud.alpha = 0.95;
	level.za_boss_hud setValue( hp );
}

announce( alias )
{
	if ( !isDefined( alias ) || alias == "" )
	{
		return;
	}
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] playLocalSound( alias );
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
	if ( isDefined( level.za_fx_sparkler ) )
	{
		playFx( level.za_fx_sparkler, origin );
	}
}

play_boss_death_fx( origin )
{
	if ( isDefined( level.za_fx_boss_death ) )
	{
		playFx( level.za_fx_boss_death, origin );
	}
}

present_wave_summary( clearedWave )
{
	players = za_get_players();
	bonus = 250 * clearedWave;
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( !isDefined( p.za_points ) )
		{
			p.za_points = 0;
		}
		p.za_points = p.za_points + bonus;
		p.pers["score"] = p.za_points;
		p iprintlnbold( "Wave " + clearedWave + " Complete! (+" + bonus + " pts)" );
	}
}
