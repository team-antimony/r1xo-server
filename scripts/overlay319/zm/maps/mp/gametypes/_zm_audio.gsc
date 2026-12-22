// Clean-room ZM audio & 100%-verified retail 3.19 common_gametype_zm FX registry.
// SPDX-License-Identifier: AGPL-3.0-or-later

init_audio_fx()
{
	level.zm_fx = [];
	level.zm_fx[ "powerup_on" ] = safe_load_fx( "misc/fx_zombie_powerup_on" );
	level.zm_fx[ "powerup_grab" ] = safe_load_fx( "misc/fx_zombie_powerup_grab" );
	level.zm_fx[ "powerup_wave" ] = safe_load_fx( "misc/fx_zombie_powerup_wave" );
	level.zm_fx[ "powerup_solo_on" ] = safe_load_fx( "misc/fx_zombie_powerup_solo_on" );
	level.zm_fx[ "powerup_solo_grab" ] = safe_load_fx( "misc/fx_zombie_powerup_solo_grab" );
	level.zm_fx[ "instakill" ] = safe_load_fx( "misc/fx_zombie_instakill" );
	level.zm_fx[ "double_points" ] = safe_load_fx( "impacts/double_points" );
	level.zm_fx[ "tesla_death" ] = safe_load_fx( "maps/zombie/fx_zombie_tesla_shock" );
	level.zm_fx[ "tesla_impact" ] = safe_load_fx( "maps/zombie/fx_zombie_tesla_shock_secondary" );
	level.zm_fx[ "tesla_bolt" ] = safe_load_fx( "maps/zombie/fx_zombie_tesla_bolt_secondary" );
	level.zm_fx[ "tesla_neck" ] = safe_load_fx( "maps/zombie/fx_zombie_tesla_neck_spurt" );
	level.zm_fx[ "brute_death" ] = safe_load_fx( "maps/zombie/fx_zombie_dog_explosion_blue" );
	level.zm_fx[ "blue_glow" ] = safe_load_fx( "zombie/machine_glow_screen_blue" );
	level.zm_fx[ "blue_burst" ] = safe_load_fx( "weapon/bullet/fx_flesh_gib_fatal_01_blue" );
	level.zm_fx[ "elec_shock" ] = safe_load_fx( "maps/zombie/fx_elec_player_torso" );
	level.zm_fx[ "elec_bolt" ] = safe_load_fx( "maps/zombie/fx_electro_connect" );
	level.zm_fx[ "elec_spark" ] = safe_load_fx( "env/electrical/fx_elec_wire_spark_dl_oneshot" );
	level.zm_fx[ "elec_short" ] = safe_load_fx( "env/electrical/fx_elec_short_oneshot" );
	level.zm_fx[ "sparks" ] = safe_load_fx( "env/electrical/fx_elec_wire_spark_burst" );
	level.zm_fx[ "debris_dust" ] = safe_load_fx( "misc/fx_zombie_body_dirt_billowing" );
	level.zm_fx[ "debris_brown" ] = safe_load_fx( "impacts/fx_large_woodhit" );
	level.zm_fx[ "machine_glow" ] = safe_load_fx( "zombie/machine_glow_big" );
	level.zm_fx[ "pap_fx" ] = safe_load_fx( "maps/zombie/fx_zombie_packapunch" );
	level.zm_fx[ "pap_elec" ] = safe_load_fx( "env/electrical/fx_elec_glow_pack_punch" );
	level.zm_fx[ "pap_wire" ] = safe_load_fx( "env/electrical/fx_elec_wire_lightning_pack_punch" );
	level.zm_fx[ "box_glow" ] = safe_load_fx( "zombie/treasure_box2" );
	level.zm_fx[ "box_marker" ] = safe_load_fx( "maps/zombie/fx_zombie_factory_marker" );
	level.zm_fx[ "cola_jugg" ] = safe_load_fx( "misc/fx_zombie_cola_jugg_on_glow" );
	level.zm_fx[ "cola_revive" ] = safe_load_fx( "misc/fx_zombie_cola_revive_on_glow" );
	level.zm_fx[ "cola_doubletap" ] = safe_load_fx( "misc/fx_zombie_cola_doubletap_on_glow" );
	level.zm_fx[ "cola_speed" ] = safe_load_fx( "misc/fx_zombie_cola_on_glow" );
	level.zm_fx[ "portal_lightning" ] = safe_load_fx( "misc/fx_zombie_portal_lightning" );
	init_map_specific_fx();
}

init_map_specific_fx()
{
	mapname = getDvar( "mapname" );
	if ( mapname == "zm_asylum_sh" || mapname == "zm_sumpf_sh" || mapname == "zm_factory_sh" )
	{
		level.zm_fx[ "elec_trap" ] = safe_load_fx( "misc/fx_zombie_electric_trap" );
	}
	else
	{
		level.zm_fx[ "elec_trap" ] = level.zm_fx[ "elec_bolt" ];
	}
	if ( mapname == "zm_asylum_sh" )
	{
		level.zm_fx[ "power_bloom" ] = safe_load_fx( "maps/zombie/fx_glow_liaght_asylum" );
		level.zm_fx[ "powerbox_on" ] = safe_load_fx( "misc/fx_zombie_zapper_powerbox_on" );
	}
	else if ( mapname == "zm_factory_sh" )
	{
		level.zm_fx[ "powerbox_on" ] = safe_load_fx( "misc/fx_zombie_zapper_powerbox_on" );
	}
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

intro_alias_for_map( mapname )
{
	if ( mapname == "zm_asylum_sh" )
	{
		return "crtx_zm_asylum_sh_intro_0" + ( 1 + randomInt( 3 ) );
	}
	if ( mapname == "zm_factory_sh" )
	{
		return "crtx_zm_factory_sh_intro_0" + ( 1 + randomInt( 2 ) );
	}
	if ( mapname == "zm_prototype_sh" )
	{
		return "crtx_zm_prototype_sh_intro_0" + ( 1 + randomInt( 3 ) );
	}
	if ( mapname == "zm_sumpf_sh" )
	{
		return "crtx_zm_sumpf_sh_intro_0" + ( 1 + randomInt( 3 ) );
	}
	return undefined;
}

start_player_voice()
{
	if ( isDefined( self.zm_voice_started ) || ( isDefined( self.isbot ) && self.isbot ) )
	{
		return;
	}
	self.zm_voice_started = true;
	self.zm_voice_busy_until = 0;
	self endon( "disconnect" );
	level endon( "end_game" );

	intro = intro_alias_for_map( getDvar( "mapname" ) );
	if ( isDefined( intro ) )
	{
		wait( 1.0 );
		self play_voice( intro );
	}
	for ( ;; )
	{
		wait( 45 + randomInt( 31 ) );
		if ( isAlive( self ) && ( !isDefined( self.laststand ) || !self.laststand ) )
		{
			alias = "crtx_backstory";
			if ( randomInt( 2 ) == 1 )
			{
				alias = "crtx_taunt";
			}
			self play_voice( alias );
		}
	}
}

play_voice_all( alias )
{
	players = getEntArray( "player", "classname" );
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( isDefined( p ) && isPlayer( p ) && ( !isDefined( p.isbot ) || !p.isbot ) )
		{
			p thread priority_voice( alias );
		}
	}
}

priority_voice( alias )
{
	if ( !isDefined( alias ) || alias == "" )
	{
		return;
	}
	self notify( "zm_voice_cut" );
	if ( isDefined( self.zm_voice_current ) )
	{
		self stopLocalSound( self.zm_voice_current );
	}
	self.zm_voice_current = undefined;
	self.zm_voice_busy_until = 0;
	self play_voice( alias );
}

play_voice( alias )
{
	self endon( "disconnect" );
	self endon( "zm_voice_cut" );
	level endon( "end_game" );
	if ( !isDefined( alias ) || alias == "" )
	{
		return;
	}
	now = getTime();
	if ( isDefined( self.zm_voice_busy_until ) && now < self.zm_voice_busy_until )
	{
		return;
	}
	msec = codol_soundlength( alias );
	if ( !isDefined( msec ) || msec <= 0 )
	{
		msec = 2500;
	}
	self.zm_voice_current = alias;
	self.zm_voice_busy_until = now + msec + 100;
	self playLocalSound( alias );
	wait( msec / 1000.0 + 0.1 );
	self.zm_voice_current = undefined;
}

zm_notify_warning_all( label )
{
	players = getEntArray( "player", "classname" );
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( isDefined( p ) && isPlayer( p ) && ( !isDefined( p.isbot ) || !p.isbot ) )
		{
			p iprintlnbold( label );
		}
	}
}

announce_special( kind, roundNum )
{
	if ( kind == "dog" )
	{
		if ( isDefined( level.zm_dog_voice_round ) && level.zm_dog_voice_round == roundNum )
		{
			return;
		}
		level.zm_dog_voice_round = roundNum;
		zm_notify_warning_all( &"ZOMBIE_WARNING_DOG_ARRIVED" );
		play_voice_all( "fx_zm_gen_dog_spawn" );
	}
	else if ( kind == "heavy" || kind == "heavy_armed" )
	{
		if ( isDefined( level.zm_heavy_voice_round ) && level.zm_heavy_voice_round == roundNum )
		{
			return;
		}
		level.zm_heavy_voice_round = roundNum;
		zm_notify_warning_all( &"ZOMBIE_WARNING_JUGGERNAUT_ARRIVED" );
		play_voice_all( "fx_zm_gen_jugg_spawn" );
	}
}
