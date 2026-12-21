// Clean-room Zarena HUD: wave banners, announcer queue, root5 boss bar, heavy bars, and FX.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;

init_announcer()
{
	init_zarena_fx();
	precache_hud_assets();
	init_boss_hud();
	level.zarena_voice_until = 0;
	level.za_species_announced = [];
}

precache_hud_assets()
{
	precacheMenu( "intro_splash" );
	precacheShader( "zombie_swarm" );
	precacheShader( "zombie_swarm_done" );
	precacheShader( "progress_bar_bg" );
	precacheShader( "progress_bar_fill" );
	precacheString( &"ZARENA_WAVE_START" );
	precacheString( &"ZARENA_WAVE_END" );
	precache_tip_assets();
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
	level._effect[ "za_transform" ] = loadfx( "misc/fx_zombie_powerup_grab" );
	level._effect[ "za_boss_death" ] = loadfx( "explosions/zm_exploder_death_explosion" );
	level._effect[ "za_pwup_on" ] = loadfx( "misc/fx_zombie_powerup_on" );
	level._effect[ "za_pwup_grab" ] = loadfx( "misc/fx_zombie_powerup_grab" );
	level._effect[ "za_pwup_wave" ] = loadfx( "misc/fx_zombie_powerup_wave" );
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
	maps\mp\gametypes\_zarena_waves::set_dvar( "3450", 0 );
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
	startX = int( 0 - ( 5 * segW + 4 * gap ) / 2 );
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
	update_boss_hud_ex( hp, maxhp, 1, 5 );
}

update_boss_hud_ex( hp, maxhp, frameState, stages )
{
	if ( !isDefined( hp ) || hp <= 0 )
	{
		maps\mp\gametypes\_zarena_waves::set_dvar( "3448", 0 );
		maps\mp\gametypes\_zarena_waves::set_dvar( "3449", 0 );
		maps\mp\gametypes\_zarena_waves::set_dvar( "3450", 0 );
		destroy_boss_hud_elems();
		return;
	}
	if ( !isDefined( maxhp ) || maxhp <= 0 )
	{
		maxhp = hp;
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
	segTicks = stages - 3;
	if ( segTicks < 0 )
	{
		segTicks = 0;
	}
	maps\mp\gametypes\_zarena_waves::set_dvar( "3448", frameState );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3449", pct );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3450", segTicks );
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
		frac = ( hp - i * segHp ) / segHp;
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
	announce_priority( alias, false, 0 );
}

announce_wait_min( alias, minMs )
{
	announce_priority( alias, true, minMs );
	waitMs = resolve_alias_ms( alias, minMs ) + 450;
	deadline = getTime() + waitMs;
	while ( getTime() < deadline && !level.game_ended )
	{
		wait( 0.05 );
	}
}

announce_priority( alias, force, minMs )
{
	if ( !isDefined( alias ) || alias == "" )
	{
		return;
	}
	now = getTime();
	if ( !isDefined( level.zarena_voice_until ) )
	{
		level.zarena_voice_until = 0;
	}
	if ( !force && now < level.zarena_voice_until )
	{
		return;
	}
	dur = resolve_alias_ms( alias, minMs );
	level.zarena_voice_until = now + dur + 400;
	za_log( "announcer " + alias + " (" + dur + "ms)" );
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		za_safe_sound( players[ i ], alias );
	}
}

resolve_alias_ms( alias, minMs )
{
	dur = codol_soundlength( alias );
	if ( !isDefined( dur ) || dur < 400 )
	{
		dur = 1200;
	}
	if ( isDefined( minMs ) && dur < minMs )
	{
		dur = minMs;
	}
	return dur;
}

announce_species_once( species )
{
	if ( !isDefined( level.za_species_announced ) )
	{
		level.za_species_announced = [];
	}
	if ( isDefined( level.za_species_announced[ species ] ) && level.za_species_announced[ species ] )
	{
		return;
	}
	level.za_species_announced[ species ] = true;
	alias = species_callout_alias( species );
	if ( alias != "" )
	{
		announce_priority( alias, false, 1500 );
	}
}

species_callout_alias( species )
{
	if ( species == "crab" )
	{
		return "za_m1_pincers_zombie_1";
	}
	if ( species == "dog" || species == "fire_dog" )
	{
		return "za_m1_transform_dog";
	}
	if ( species == "suicide" || species == "devil" )
	{
		return "za_m1_zombie_blow_1";
	}
	if ( species == "bugger" || species == "flier" )
	{
		return "za_m1_transform_flier";
	}
	return "";
}

announce_countdown( seconds )
{
	if ( seconds >= 1 && seconds <= 5 )
	{
		announce_priority( "za_m1_countdown" + seconds, true, 700 );
	}
}

open_intro_splash( player, selector )
{
	if ( !isDefined( player ) )
	{
		return;
	}
	if ( isDefined( selector ) && selector > 0 )
	{
		setDvar( "codol_zarenaSplash", selector );
	}
	if ( !za_is_coliseum() && isDefined( selector ) && selector == 1 )
	{
		player stopLoopSound();
		za_safe_sound( player, "zaisland_splash_screen" );
	}
	player openMenuNoMouse( "intro_splash" );
	player.za_intro_splash_open = true;
}

close_intro_splash( player )
{
	if ( !isDefined( player ) )
	{
		return;
	}
	if ( isDefined( player.za_intro_splash_open ) && player.za_intro_splash_open )
	{
		player closeMenu( "intro_splash" );
		player.za_intro_splash_open = false;
	}
}

show_wave_banner( isStart )
{
	shader = "zombie_swarm";
	label = &"ZARENA_WAVE_START";
	if ( !isStart )
	{
		shader = "zombie_swarm_done";
		label = &"ZARENA_WAVE_END";
	}
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		if ( isStart )
		{
			za_safe_sound( players[ i ], "alarm_01" );
			za_safe_sound( players[ i ], "zm_swarm_start" );
		}
		players[ i ] thread wave_banner_for_player( shader, label );
	}
}

wave_banner_for_player( shader, label )
{
	self endon( "disconnect" );
	icon = newClientHudElem( self );
	icon.alignX = "center";
	icon.alignY = "top";
	icon.horzAlign = "center";
	icon.vertAlign = "top";
	icon.x = 0;
	icon.y = 54;
	icon.foreground = true;
	icon.hidewheninmenu = true;
	icon setShader( shader, 64, 64 );
	icon.alpha = 1;
	txt = newClientHudElem( self );
	txt.alignX = "center";
	txt.alignY = "top";
	txt.horzAlign = "center";
	txt.vertAlign = "top";
	txt.x = 0;
	txt.y = 122;
	txt.font = "objective";
	txt.fontScale = 1.4;
	txt.foreground = true;
	txt.hidewheninmenu = true;
	txt setText( label );
	txt.alpha = 1;
	wait( 2.5 );
	icon fadeOverTime( 0.5 );
	txt fadeOverTime( 0.5 );
	icon.alpha = 0;
	txt.alpha = 0;
	wait( 0.55 );
	if ( isDefined( icon ) )
	{
		icon destroy();
	}
	if ( isDefined( txt ) )
	{
		txt destroy();
	}
}

show_event_banner( title, desc )
{
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] thread event_banner_for_player( title, desc );
	}
}

event_banner_for_player( title, desc )
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	tHud = create_event_text_elem( self, -96, 1.05, title );
	dHud = undefined;
	if ( isDefined( desc ) )
	{
		dHud = create_event_text_elem( self, -72, 0.75, desc );
	}
	wait( 3.6 );
	if ( isDefined( tHud ) )
	{
		tHud fadeOverTime( 0.6 );
		tHud.alpha = 0;
	}
	if ( isDefined( dHud ) )
	{
		dHud fadeOverTime( 0.6 );
		dHud.alpha = 0;
	}
	wait( 0.65 );
	if ( isDefined( tHud ) ) tHud destroy();
	if ( isDefined( dHud ) ) dHud destroy();
}

create_event_text_elem( player, yOff, scale, label )
{
	hud = newClientHudElem( player );
	hud.alignX = "center";
	hud.alignY = "middle";
	hud.horzAlign = "center_adjustable";
	hud.vertAlign = "middle";
	hud.x = 0;
	hud.y = yOff;
	hud.sort = 90;
	hud.font = "hudbig";
	hud.fontScale = scale;
	hud.color = ( 0.32, 0.84, 1.0 );
	hud.foreground = true;
	hud.hidewheninmenu = true;
	hud setText( label );
	hud.alpha = 1;
	return hud;
}

precache_tip_assets()
{
	precacheString( &"MP_WAITING_FOR_MORE_PLAYERS" );
	precacheString( &"MP_MATCH_STARTING_IN" );
	precacheString( &"ZARENA_HINT" );
	precacheString( &"ZARENA_LOADOUT_CHANGE" );
}

show_loadout_change_tip()
{
	level endon( "zarena_end_game" );
	wait( 2.5 );
	if ( level.game_ended )
	{
		return;
	}
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( !isDefined( p ) )
		{
			continue;
		}
		if ( soundExists( "mp_bonus_start" ) )
		{
			p playLocalSound( "mp_bonus_start" );
		}
		else
		{
			za_safe_sound( p, "mp_hit_kill" );
		}
		p thread loadout_tip_for_player();
	}
}

loadout_tip_for_player()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	head = create_tip_elem( self, -178, 0.85, ( 0.35, 0.80, 1.0 ), &"ZARENA_HINT" );
	body = create_tip_elem( self, -152, 0.72, ( 1.0, 1.0, 1.0 ), &"ZARENA_LOADOUT_CHANGE" );
	wait( 5.5 );
	if ( isDefined( head ) )
	{
		head fadeOverTime( 0.55 );
		head.alpha = 0;
	}
	if ( isDefined( body ) )
	{
		body fadeOverTime( 0.55 );
		body.alpha = 0;
	}
	wait( 0.6 );
	if ( isDefined( head ) ) head destroy();
	if ( isDefined( body ) ) body destroy();
}

create_tip_elem( player, yOff, scale, color, label )
{
	hud = newClientHudElem( player );
	hud.alignX = "center";
	hud.alignY = "middle";
	hud.horzAlign = "center_adjustable";
	hud.vertAlign = "middle";
	hud.x = 0;
	hud.y = yOff;
	hud.sort = 85;
	hud.font = "hudbig";
	hud.fontScale = scale;
	hud.color = color;
	hud.foreground = true;
	hud.hidewheninmenu = true;
	hud setText( label );
	hud.alpha = 1;
	return hud;
}

register_heavy_health_bar( actor, maxhp )
{
	if ( !isDefined( level.za_heavy_bars ) )
	{
		level.za_heavy_bars = [];
	}
	if ( level.za_heavy_bars.size >= 8 )
	{
		return;
	}
	rec = spawnStruct();
	rec.actor = actor;
	rec.maxhp = maxhp;
	level.za_heavy_bars[ level.za_heavy_bars.size ] = rec;
	actor thread heavy_bar_watch( rec );
}

create_heavy_bar_elem( alignX, color, shader, width, height )
{
	hud = newHudElem();
	hud.alignX = alignX;
	hud.alignY = "middle";
	hud.color = color;
	hud.alpha = 0;
	hud setWaypoint( true, true );
	hud setShader( shader, width, height );
	return hud;
}

heavy_bar_watch( rec )
{
	bg = create_heavy_bar_elem( "center", ( 0.08, 0.08, 0.08 ), "progress_bar_bg", 68, 8 );
	fill = create_heavy_bar_elem( "left", ( 0.95, 0.25, 0.15 ), "progress_bar_fill", 64, 4 );
	tick = 0;
	while ( !level.game_ended && isDefined( rec.actor ) && isAlive( rec.actor ) )
	{
		pct = rec.actor.health / ( rec.maxhp * 1.0 );
		if ( pct < 0 ) pct = 0;
		if ( pct > 1 ) pct = 1;
		bg.x = rec.actor.origin[ 0 ];
		bg.y = rec.actor.origin[ 1 ];
		bg.z = rec.actor.origin[ 2 ] + 104;
		fill.x = bg.x;
		fill.y = bg.y;
		fill.z = bg.z;
		if ( tick % 2 == 0 )
		{
			update_heavy_bar_visual( bg, fill, rec.actor, pct );
		}
		tick = tick + 1;
		wait( 0.05 );
	}
	if ( isDefined( bg ) ) bg destroy();
	if ( isDefined( fill ) ) fill destroy();
	level.za_heavy_bars = za_remove_item( level.za_heavy_bars, rec );
}

update_heavy_bar_visual( bg, fill, actor, pct )
{
	visible = heavy_bar_visible( actor );
	w = int( 64 * pct );
	if ( w < 1 ) w = 1;
	fill setShader( "progress_bar_fill", w, 4 );
	if ( visible )
	{
		bg.alpha = 0.85;
		fill.alpha = 0.95;
		return;
	}
	bg.alpha = 0;
	fill.alpha = 0;
}

heavy_bar_visible( actor )
{
	players = za_get_alive_players();
	target = actor.origin + ( 0, 0, 64 );
	for ( i = 0; i < players.size; i++ )
	{
		if ( sightTracePassed( players[ i ] getEye(), target, false, players[ i ] ) )
		{
			return true;
		}
	}
	return false;
}

play_skill_fx( origin )
{
	za_log( "skill effect at " + origin );
	if ( isDefined( level._effect[ "za_transform" ] ) && level._effect[ "za_transform" ] > 0 )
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
	show_wave_banner( false );
	players = za_get_players();
	bonus = za_csv_int( "mp/xp_event_table.csv", 0, "zarena_round_complete_score", 38, 250 * clearedWave );
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		maps\mp\gametypes\_zarena::add_points( p, bonus );
		p iprintlnbold( "Wave " + clearedWave + " Complete! (+" + bonus + " pts)" );
	}
}
