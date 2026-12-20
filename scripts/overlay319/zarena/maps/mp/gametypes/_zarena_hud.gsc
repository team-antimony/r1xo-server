// Clean-room Zarena HUD: wave dvars, island/coliseum boss bars, FX, and announcements.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;

init_announcer()
{
	init_zarena_fx();
	init_boss_hud();
}

init_zarena_fx()
{
	if ( isDefined( level.za_fx_loaded ) && level.za_fx_loaded )
	{
		return;
	}
	level.za_fx_loaded = true;
	level._effect[ "za_fire" ] = loadfx( "zombie/arena/fire_sparkler" );
	level._effect[ "za_fire_body" ] = loadfx( "zombie/td/fx_tower_zombie_on_fire01" );
	level._effect[ "za_fire_torso" ] = loadfx( "env/fire/fx_fire_player_torso" );
	level._effect[ "za_transform" ] = loadfx( "zombie/fx_kingpin_transform" );
	level._effect[ "za_boss_death" ] = loadfx( "zombie/fx_zm_kingpin_death" );
	level._effect[ "za_explosion" ] = loadfx( "explosions/zm_exploder_death_explosion" );
	level._effect[ "za_aerial_exp" ] = loadfx( "explosions/aerial_explosion_large" );
	level._effect[ "za_nova_cloud" ] = loadfx( "weapon/thunder_gun/fx_thundergun_smoke_cloud" );
	level._effect[ "za_lightning" ] = loadfx( "zombie/ship/lightning_bolt" );
	level._effect[ "za_shock" ] = loadfx( "weapon/famasss/fx_wpn_electric_shock" );
	level._effect[ "za_sparks" ] = loadfx( "explosions/sparks_a" );
	level._effect[ "za_ice" ] = loadfx( "weapon/freeze_gun/fx_freezegun_crumple_ice" );
}

init_boss_hud()
{
	maps\mp\gametypes\_zarena_waves::set_dvar( "3448", 0 );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3449", 0 );
	destroy_boss_hud_elems();
}

destroy_boss_hud_elems()
{
	if ( isDefined( level.za_island_boss_bg ) )
	{
		level.za_island_boss_bg destroy();
		level.za_island_boss_bg = undefined;
	}
	if ( isDefined( level.za_island_boss_fill ) )
	{
		level.za_island_boss_fill destroy();
		level.za_island_boss_fill = undefined;
	}
	if ( isDefined( level.za_island_boss_lbl ) )
	{
		level.za_island_boss_lbl destroy();
		level.za_island_boss_lbl = undefined;
	}
	destroy_coliseum_segments();
}

destroy_coliseum_segments()
{
	if ( isDefined( level.za_col_boss_bgs ) )
	{
		for ( i = 0; i < level.za_col_boss_bgs.size; i++ )
		{
			if ( isDefined( level.za_col_boss_bgs[ i ] ) )
			{
				level.za_col_boss_bgs[ i ] destroy();
			}
		}
		level.za_col_boss_bgs = undefined;
	}
	if ( isDefined( level.za_col_boss_fills ) )
	{
		for ( i = 0; i < level.za_col_boss_fills.size; i++ )
		{
			if ( isDefined( level.za_col_boss_fills[ i ] ) )
			{
				level.za_col_boss_fills[ i ] destroy();
			}
		}
		level.za_col_boss_fills = undefined;
	}
}

ensure_island_boss_bar()
{
	if ( isDefined( level.za_island_boss_bg ) )
	{
		return;
	}
	bg = newHudElem();
	bg.alignX = "left";
	bg.alignY = "bottom";
	bg.horzAlign = "center";
	bg.vertAlign = "bottom";
	bg.x = -122;
	bg.y = -26;
	bg.color = ( 0.05, 0.08, 0.10 );
	bg.alpha = 0.85;
	bg.foreground = true;
	bg.hidewheninmenu = true;
	bg setShader( "white", 244, 14 );
	level.za_island_boss_bg = bg;

	fill = newHudElem();
	fill.alignX = "left";
	fill.alignY = "bottom";
	fill.horzAlign = "center";
	fill.vertAlign = "bottom";
	fill.x = -120;
	fill.y = -28;
	fill.color = ( 0.12, 0.85, 0.56 );
	fill.alpha = 0.95;
	fill.foreground = true;
	fill.hidewheninmenu = true;
	fill setShader( "white", 240, 10 );
	level.za_island_boss_fill = fill;
}

ensure_coliseum_boss_bar()
{
	if ( isDefined( level.za_col_boss_bgs ) )
	{
		return;
	}
	level.za_col_boss_bgs = [];
	level.za_col_boss_fills = [];
	segW = 54;
	gap = 6;
	totalW = 5 * segW + 4 * gap;
	startX = int( 0 - totalW / 2 );
	for ( i = 0; i < 5; i++ )
	{
		sx = startX + i * ( segW + gap );
		bg = newHudElem();
		bg.alignX = "left";
		bg.alignY = "top";
		bg.horzAlign = "center";
		bg.vertAlign = "top";
		bg.x = sx - 1;
		bg.y = 18;
		bg.color = ( 0.08, 0.07, 0.05 );
		bg.alpha = 0.85;
		bg.foreground = true;
		bg.hidewheninmenu = true;
		bg setShader( "white", segW + 2, 12 );
		level.za_col_boss_bgs[ i ] = bg;

		fill = newHudElem();
		fill.alignX = "left";
		fill.alignY = "top";
		fill.horzAlign = "center";
		fill.vertAlign = "top";
		fill.x = sx;
		fill.y = 19;
		fill.color = ( 1.0, 0.78, 0.12 );
		fill.alpha = 0.96;
		fill.foreground = true;
		fill.hidewheninmenu = true;
		fill setShader( "white", segW, 10 );
		level.za_col_boss_fills[ i ] = fill;
	}
}

update_boss_hud( hp, maxhp )
{
	if ( !isDefined( hp ) || hp <= 0 )
	{
		maps\mp\gametypes\_zarena_waves::set_dvar( "3448", 0 );
		maps\mp\gametypes\_zarena_waves::set_dvar( "3449", 0 );
		destroy_boss_hud_elems();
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
	if ( za_is_coliseum() )
	{
		update_coliseum_bar_segments( hp, maxhp );
	}
	else
	{
		update_island_bar_fill( pct );
	}
}

update_island_bar_fill( pct )
{
	ensure_island_boss_bar();
	w = int( 240.0 * pct / 100.0 );
	if ( w < 1 )
	{
		w = 1;
	}
	level.za_island_boss_fill setShader( "white", w, 10 );
}

update_coliseum_bar_segments( hp, maxhp )
{
	ensure_coliseum_boss_bar();
	segHp = maxhp / 5.0;
	for ( i = 0; i < 5; i++ )
	{
		segStart = i * segHp;
		frac = ( hp - segStart ) / segHp;
		if ( frac <= 0 )
		{
			level.za_col_boss_fills[ i ].alpha = 0;
			continue;
		}
		if ( frac > 1 )
		{
			frac = 1;
		}
		w = int( 54.0 * frac );
		if ( w < 1 )
		{
			w = 1;
		}
		level.za_col_boss_fills[ i ].alpha = 0.96;
		level.za_col_boss_fills[ i ] setShader( "white", w, 10 );
	}
}

announce( alias )
{
	if ( !isDefined( alias ) || alias == "" )
	{
		return;
	}
	za_log( "announcer " + alias );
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
	za_log( "skill effect at " + origin );
	if ( isDefined( level._effect[ "za_transform" ] ) )
	{
		playFX( level._effect[ "za_transform" ], origin );
	}
}

play_boss_death_fx( origin )
{
	za_log( "boss death effect at " + origin );
	if ( isDefined( level._effect[ "za_boss_death" ] ) )
	{
		playFX( level._effect[ "za_boss_death" ], origin );
	}
	if ( isDefined( level._effect[ "za_aerial_exp" ] ) )
	{
		playFX( level._effect[ "za_aerial_exp" ], origin + ( 0, 0, 48 ) );
	}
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
