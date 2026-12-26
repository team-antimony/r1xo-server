// Zombie Arena - Coliseum (za_coliseum) progression:
//   - Official 5-tree 36-skill progression (Tank 1-7, Support 101-107,
//     Sniper 201-207, Rampager 301-307, Gambler 401-408)
//   - Strict 7-slot atomic cap (safe across Unlimited W21+ loops)
//   - Center Gambler Crystal (gambler_trigger) + 30s rotating mystery gun (406)
//   - Composed player move-speed helper cooperating with Frozen Floor hazard
// Self-contained and island-free.
// SPDX-License-Identifier: AGPL-3.0-or-later

precache()
{
	precacheMenu( "zombiearena_levelup" );
	precacheMenu( "zombiearena_gamblerroll" );
	precacheString( &"ZARENA_GAMBLER_HINT" );
	precacheString( &"ZARENA_GAMBLER_ACTIVATED" );
	precacheShader( "scaleform_ash/miscicons/gambler" );

	level.col_fx_skill_heal = loadFX( "zombie/arena/heal_all" );
	level.col_fx_skill_bomb = loadFX( "zombie/arena/rampager_carpet_bomb_exp" );
	level.col_fx_skill_tesla = loadFX( "zombie/arena/tesla_bolt" );
	level.col_fx_skill_absorb = loadFX( "zombie/arena/absorb_on" );
	level.col_fx_skill_fire = loadFX( "maps/zombie_arena/fx_za_fire_head" );
	level.col_fx_skill_absorb_ring = loadFX( "maps/zombie_arena/fx_za_skill_damage_absorb" );
	level.col_fx_skill_tank_aura = loadFX( "maps/zombie_arena/fx_za_skill_tank_aura" );
	level.col_fx_skill_sup_aura = loadFX( "maps/zombie_arena/fx_za_skill_support_aura" );
	level.col_fx_skill_heal_burst = loadFX( "maps/zombie_arena/fx_za_skill_heal" );
	level.col_fx_skill_dmg_aura = loadFX( "zombie/arena/damage_aura_200" );

	// Precache a bounded set of composed mystery-loan primary weapons before
	// gamestate so Gambler 406 / crystal rolls never precache mid-match.
	level.col_gambler_guns = [];
	bases = [];
	bases[ 0 ] = "m4_mp";
	bases[ 1 ] = "ak47_mp";
	bases[ 2 ] = "mp5k_mp";
	bases[ 3 ] = "scar_mp";
	bases[ 4 ] = "m1014_mp";
	bases[ 5 ] = "rpd_mp";
	for ( i = 0; i < bases.size; i++ )
	{
		gun = codol_getActorWeaponRecipe( bases[ i ] );
		if ( !isDefined( gun ) || gun == bases[ i ] || gun == "none" || gun == "defaultweapon_mp" )
			continue;
		precacheItem( gun );
		if ( getWeaponIndexFromName( gun ) <= 0 )
			continue;
		level.col_gambler_guns[ level.col_gambler_guns.size ] = gun;
	}
	codolprintln( "CoDOL zarena coliseum progression: precached gambler guns=" + level.col_gambler_guns.size );
}

init()
{
	level.col_gambler_enabled = false;
	level.col_gambler_triggers = getEntArray( "gambler_trigger", "targetname" );
	if ( isDefined( level.col_gambler_triggers ) && level.col_gambler_triggers.size > 0 )
	{
		for ( i = 0; i < level.col_gambler_triggers.size; i++ )
		{
			t = level.col_gambler_triggers[ i ];
			t.col_base_origin = t.origin;
			t setCursorHint( "HINT_NOICON" );
			t setHintString( &"ZARENA_GAMBLER_HINT" );
			t.origin = t.col_base_origin - ( 0, 0, 10000 );
			level thread gambler_trigger_watch( t );
		}
		codolprintln( "CoDOL zarena coliseum progression: gambler_trigger bound count=" + level.col_gambler_triggers.size );
	}
}

set_gambler_enabled( enabled )
{
	level.col_gambler_enabled = enabled;
	if ( !isDefined( level.col_gambler_triggers ) )
		return;
	for ( i = 0; i < level.col_gambler_triggers.size; i++ )
	{
		t = level.col_gambler_triggers[ i ];
		if ( !isDefined( t ) || !isDefined( t.col_base_origin ) )
			continue;
		if ( enabled )
			t.origin = t.col_base_origin;
		else
			t.origin = t.col_base_origin - ( 0, 0, 10000 );
	}
}

// ---------------------------------------------------------------------------
// Composed Move Speed (Support 104 + Gambler Speed + Frozen Floor - Quicksilver 408)
// ---------------------------------------------------------------------------
reapply_move_speed()
{
	if ( !isDefined( self ) || !isAlive( self ) )
		return;
	scale = 1.0;
	if ( self has_skill( 104 ) )
		scale = scale + 0.10;
	if ( isDefined( self.col_speed_boost_until ) && getTime() < self.col_speed_boost_until )
		scale = scale + 0.18;
	if ( isDefined( self.col_on_frozen_floor ) && self.col_on_frozen_floor && !self has_gambler_perk( 408 ) )
		scale = scale * 0.78;
	if ( scale < 0.65 )
		scale = 0.65;
	if ( scale > 1.38 )
		scale = 1.38;
	self setMoveSpeedScale( scale );
}

has_gambler_perk( id )
{
	if ( !isDefined( self.col_gambler_perks ) )
		return false;
	for ( i = 0; i < self.col_gambler_perks.size; i++ )
	{
		if ( self.col_gambler_perks[ i ] == id )
			return true;
	}
	return false;
}

grant_gambler_perk( id )
{
	if ( !isDefined( self.col_gambler_perks ) )
		self.col_gambler_perks = [];
	if ( self has_gambler_perk( id ) )
		return false;
	self.col_gambler_perks[ self.col_gambler_perks.size ] = id;
	if ( id == 401 )
		self thread gambler_sprint_ram_loop();
	else if ( id == 406 )
		self thread gambler_rotating_guns_loop();
	else if ( id == 408 )
		self reapply_move_speed();
	return true;
}

// Gambler 401: high-speed sprint ram bumps & damages close zombies.
gambler_sprint_ram_loop()
{
	self notify( "col_gambler_401_replaced" );
	self endon( "col_gambler_401_replaced" );
	self endon( "disconnect" );
	level endon( "zarena_end_game" );

	prev_pos = self.origin;
	for ( ;; )
	{
		wait( 0.25 );
		if ( level.gameEnded || !isAlive( self ) || self.sessionstate != "playing" )
		{
			prev_pos = self.origin;
			continue;
		}
		if ( maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( self ) )
		{
			prev_pos = self.origin;
			continue;
		}
		cur_pos = self.origin;
		moved2 = distanceSquared( prev_pos, cur_pos );
		prev_pos = cur_pos;
		// ~208 u/s sprint displacement threshold over 0.25s.
		if ( moved2 < 52 * 52 || !isDefined( level.zarena_enemies ) )
			continue;
		now = getTime();
		for ( i = 0; i < level.zarena_enemies.size; i++ )
		{
			ai = level.zarena_enemies[ i ];
			if ( !isDefined( ai ) || !isAlive( ai ) )
				continue;
			if ( isDefined( ai.col_rammed_at ) && now - ai.col_rammed_at < 900 )
				continue;
			if ( distanceSquared( ai.origin, cur_pos ) <= 72 * 72 )
			{
				ai.col_rammed_at = now;
				ai doDamage( 45, cur_pos + ( 0, 0, 32 ), self, self, 0, "MOD_MELEE", 0, "none" );
			}
		}
	}
}

gambler_rotating_guns_loop()
{
	self notify( "col_gambler_406_replaced" );
	self endon( "col_gambler_406_replaced" );
	self endon( "disconnect" );
	level endon( "zarena_end_game" );

	for ( ;; )
	{
		wait( 30.0 );
		if ( level.gameEnded || !isAlive( self ) || self.sessionstate != "playing" )
			continue;
		if ( maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( self ) )
			continue;
		if ( self try_grant_mystery_gun() )
			self iPrintLn( "赌徒随机枪械（406）：已轮换新武器！" );
	}
}

gambler_trigger_watch( trig )
{
	level endon( "zarena_end_game" );

	for ( ;; )
	{
		trig waittill( "trigger", player );
		if ( level.gameEnded || !level.col_gambler_enabled )
			continue;
		if ( !isDefined( player ) || !isPlayer( player ) || !isAlive( player ) || player.sessionstate != "playing" )
			continue;
		if ( maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( player ) )
			continue;
		if ( isDefined( player.zarena_spawn_in_progress ) && player.zarena_spawn_in_progress )
			continue;
		if ( isDefined( player.zarena_gambler_rolling ) && player.zarena_gambler_rolling )
			continue;

		wave = level.zarena_current_wave;
		if ( wave < 1 )
			wave = 1;
		if ( isDefined( player.col_gambler_used_wave ) && player.col_gambler_used_wave == wave )
		{
			if ( !isDefined( player.col_gambler_warn_at ) || getTime() - player.col_gambler_warn_at > 2500 )
			{
				player.col_gambler_warn_at = getTime();
				player iPrintLn( "本波已使用过神奇水晶，下一波可再次抽取" );
			}
			continue;
		}
		player.col_gambler_used_wave = wave;
		player.zarena_gambler_rolling = true;
		player thread run_gambler_roll( wave );
	}
}

run_gambler_roll( wave )
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );

	if ( soundExists( "zmb_ui_gambler_roll" ) )
		self playLocalSound( "zmb_ui_gambler_roll" );
	wait( 0.45 );
	if ( level.gameEnded || !isAlive( self ) || maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( self ) )
	{
		self.zarena_gambler_rolling = false;
		return;
	}
	if ( soundExists( "zmb_ui_gambler_pick" ) )
		self playLocalSound( "zmb_ui_gambler_pick" );

	// 55% chance to grant an unowned authentic Gambler passive (all 8: 401..408),
	// otherwise grant an immediate combat boon!
	pool = [];
	gids = [];
	gids[ 0 ] = 401;
	gids[ 1 ] = 402;
	gids[ 2 ] = 403;
	gids[ 3 ] = 404;
	gids[ 4 ] = 405;
	gids[ 5 ] = 406;
	gids[ 6 ] = 407;
	gids[ 7 ] = 408;
	for ( i = 0; i < gids.size; i++ )
	{
		if ( !self has_gambler_perk( gids[ i ] ) )
			pool[ pool.size ] = gids[ i ];
	}

	if ( pool.size > 0 && randomInt( 100 ) < 55 )
	{
		perk = pool[ randomInt( pool.size ) ];
		self grant_gambler_perk( perk );
		if ( perk == 401 )
			self iPrintLnBold( "赌徒技能解锁：冲刺撞击（高速冲刺撞伤近身丧尸）！" );
		else if ( perk == 402 )
			self iPrintLnBold( "赌徒技能解锁：近战武器附带火焰燃烧伤害！" );
		else if ( perk == 403 )
			self iPrintLnBold( "赌徒技能解锁：首尾弹强化（弹匣首尾发子弹伤害 +35%）！" );
		else if ( perk == 404 )
			self iPrintLnBold( "赌徒技能解锁：击杀丧尸释放连锁电弧！" );
		else if ( perk == 405 )
			self iPrintLnBold( "赌徒技能解锁：受击震荡闪光（重伤时释放护身电爆）！" );
		else if ( perk == 406 )
		{
			self try_grant_mystery_gun();
			self iPrintLnBold( "赌徒技能解锁：每 30 秒获得随机强力枪械！" );
		}
		else if ( perk == 407 )
			self iPrintLnBold( "赌徒技能解锁：防爆护盾（大幅减免爆炸与手雷伤害）！" );
		else
			self iPrintLnBold( "赌徒技能解锁：水银身法（免疫减速与冰冻）！" );
		codolprintln( "CoDOL zarena coliseum gambler: player=" + self getEntityNumber() + " wave=" + wave + " perk=" + perk );
		self.zarena_gambler_rolling = false;
		return;
	}

	roll = randomInt( 6 );
	if ( roll == 0 )
	{
		self refill_player_ammo();
		self iPrintLnBold( "神奇水晶奖励：全武器弹药补满！" );
	}
	else if ( roll == 1 )
	{
		self thread temp_quad_damage( 20 );
		self iPrintLnBold( "神奇水晶奖励：20 秒狂暴四倍伤害！" );
	}
	else if ( roll == 2 )
	{
		self thread temp_speed_regen( 25 );
		self iPrintLnBold( "神奇水晶奖励：25 秒疾速与高速回血！" );
	}
	else if ( roll == 3 )
	{
		self trigger_shock_nova();
		self iPrintLnBold( "神奇水晶奖励：雷电冲击波清场！" );
	}
	else if ( roll == 4 )
	{
		self.col_bonus_armor = 100;
		self iPrintLnBold( "神奇水晶奖励：+100 临时护盾！" );
	}
	else
	{
		if ( !self try_grant_mystery_gun() )
		{
			self refill_player_ammo();
			self iPrintLnBold( "神奇水晶奖励：全武器弹药补满！" );
		}
	}
	codolprintln( "CoDOL zarena coliseum gambler: player=" + self getEntityNumber() + " wave=" + wave + " roll=" + roll );
	self.zarena_gambler_rolling = false;
}

temp_quad_damage( seconds )
{
	self notify( "col_quad_replaced" );
	self endon( "col_quad_replaced" );
	self endon( "disconnect" );
	self endon( "death" );
	level endon( "zarena_end_game" );

	if ( soundExists( "quad_start" ) )
		self playLocalSound( "quad_start" );
	native_ok = self codol_zarenaQuad( true );
	if ( isDefined( native_ok ) && native_ok )
		self.col_quad_native_until = getTime() + 15000;
	else
		self.col_quad_native_until = 0;
	self.col_quad_active = true;
	wait( seconds );
	self.col_quad_active = false;
	self.col_quad_native_until = 0;
	self codol_zarenaQuad( false );
	if ( soundExists( "quad_end" ) )
		self playLocalSound( "quad_end" );
}

temp_speed_regen( seconds )
{
	self notify( "col_speed_replaced" );
	self endon( "col_speed_replaced" );
	self endon( "disconnect" );
	self endon( "death" );
	level endon( "zarena_end_game" );

	self.col_fast_regen_until = getTime() + seconds * 1000;
	self.col_speed_boost_until = getTime() + seconds * 1000;
	self reapply_move_speed();
	wait( seconds );
	self.col_speed_boost_until = 0;
	self reapply_move_speed();
}

temp_tank_absorb( seconds )
{
	self notify( "col_absorb_replaced" );
	self endon( "col_absorb_replaced" );
	self endon( "disconnect" );
	self endon( "death" );
	level endon( "zarena_end_game" );

	self.col_absorb_active = true;
	self.col_bonus_armor = 150;
	if ( soundExists( "absorb_start" ) )
		self playLocalSound( "absorb_start" );
	if ( isDefined( level.col_fx_skill_absorb ) && level.col_fx_skill_absorb > 0 )
		level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_skill_absorb, self.origin + ( 0, 0, 36 ), ( 0, 0, 0 ), 2.0 );
	if ( isDefined( level.col_fx_skill_absorb_ring ) && level.col_fx_skill_absorb_ring > 0 )
		level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_skill_absorb_ring, self.origin + ( 0, 0, 12 ), ( 0, 0, 0 ), 2.5 );
	wait( seconds );
	self.col_absorb_active = false;
	if ( soundExists( "absorb_end" ) )
		self playLocalSound( "absorb_end" );
}

trigger_shock_nova()
{
	origin = self.origin + ( 0, 0, 32 );
	if ( isDefined( level.col_fx_electric_arc ) && level.col_fx_electric_arc > 0 )
		level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_electric_arc, origin, ( 0, 0, 0 ), 1.2 );
	if ( !isDefined( level.zarena_enemies ) )
		return;
	for ( i = 0; i < level.zarena_enemies.size; i++ )
	{
		ai = level.zarena_enemies[ i ];
		if ( !isDefined( ai ) || !isAlive( ai ) )
			continue;
		if ( distanceSquared( ai.origin, self.origin ) <= 340 * 340 )
			ai doDamage( 220, origin, self, self, 0, "MOD_UNKNOWN", 0, "none" );
	}
}

// Rampager 307 Ultimate: 4-step forward directional carpet bomb + retail vision.
exec_carpet_bomb()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );

	self visionSetNakedForPlayer( "carpet_bombing", 0.25 );
	dir = anglesToForward( ( 0, self.angles[ 1 ], 0 ) );
	base = ( self.origin[ 0 ], self.origin[ 1 ], 204 );
	for ( step = 1; step <= 4; step++ )
	{
		if ( level.gameEnded )
			break;
		pt = base + dir * ( step * 170 );
		if ( isDefined( level.col_fx_skill_bomb ) && level.col_fx_skill_bomb > 0 )
			playFx( level.col_fx_skill_bomb, pt );
		if ( soundExists( "exp_airstrike_bomb" ) )
			playSoundAtPosition( "exp_airstrike_bomb", pt );
		if ( isDefined( level.zarena_enemies ) )
		{
			for ( i = 0; i < level.zarena_enemies.size; i++ )
			{
				ai = level.zarena_enemies[ i ];
				if ( !isDefined( ai ) || !isAlive( ai ) )
					continue;
				if ( distanceSquared( ai.origin, pt ) <= 210 * 210 )
					ai doDamage( 340, pt, self, self, 0, "MOD_EXPLOSIVE", 0, "none" );
			}
		}
		wait( 0.25 );
	}
	restore_v = "za_coliseum";
	if ( isDefined( level.col_current_vision ) && level.col_current_vision != "" )
		restore_v = level.col_current_vision;
	self visionSetNakedForPlayer( restore_v, 0.5 );
}

try_grant_mystery_gun()
{
	if ( !isDefined( level.col_gambler_guns ) || level.col_gambler_guns.size < 1 )
		return false;
	if ( isDefined( self.zarena_spawn_in_progress ) && self.zarena_spawn_in_progress )
		return false;
	if ( isDefined( self.zarena_bag_swap_pending ) && self.zarena_bag_swap_pending )
		return false;

	pick = level.col_gambler_guns[ randomInt( level.col_gambler_guns.size ) ];
	if ( !isDefined( pick ) || getWeaponIndexFromName( pick ) <= 0 )
		return false;
	cur = self getCurrentWeapon();
	if ( isDefined( cur ) && cur != "none" && cur != pick && self hasWeapon( cur ) )
		self takeWeapon( cur );
	self giveWeapon( pick );
	self giveMaxAmmo( pick );
	self switchToWeapon( pick );
	return true;
}

refill_player_ammo()
{
	if ( !isDefined( self ) || !isAlive( self ) || maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( self ) )
		return;
	weapons = self getWeaponsListPrimaries();
	if ( isDefined( weapons ) )
	{
		for ( i = 0; i < weapons.size; i++ )
		{
			w = weapons[ i ];
			if ( isDefined( w ) && w != "none" && self hasWeapon( w ) )
				self giveMaxAmmo( w );
		}
	}
	self thread maps\mp\gametypes\_zarena_coliseum::coliseum_reserve_arrow_pulse();
}

refill_all_players_ammo()
{
	foreach ( player in getPlayers() )
	{
		if ( isDefined( player ) )
			player refill_player_ammo();
	}
}

// ---------------------------------------------------------------------------
// Wave Skill-Up Progression across all 4 difficulties + Unlimited W21+ cap
//   Recruit (10w):   W2, W4, W6, W8 normal; W9 ultimate
//   Veteran (12w):   W2, W4, W6, W8, W10 normal; W11 ultimate
//   Hero (15w):      W2, W4, W6, W9, W11, W13 normal; W14 ultimate
//   Unlimited (21+): W2, W4, W6, W9, W11, W13 normal; W14 ultimate (then capped at 7)
// ---------------------------------------------------------------------------

is_skill_wave( cleared_wave, total_waves, mode_key )
{
	if ( isDefined( mode_key ) && mode_key == "unlimited" )
		return cleared_wave == 2 || cleared_wave == 4 || cleared_wave == 6 ||
		       cleared_wave == 9 || cleared_wave == 11 || cleared_wave == 13 || cleared_wave == 14;
	if ( isDefined( total_waves ) && total_waves >= 15 )
		return cleared_wave == 2 || cleared_wave == 4 || cleared_wave == 6 ||
		       cleared_wave == 9 || cleared_wave == 11 || cleared_wave == 13 || cleared_wave == total_waves - 1;
	if ( isDefined( total_waves ) && total_waves == 12 )
		return cleared_wave == 2 || cleared_wave == 4 || cleared_wave == 6 ||
		       cleared_wave == 8 || cleared_wave == 10 || cleared_wave == 11;
	if ( cleared_wave == 2 || cleared_wave == 4 || cleared_wave == 6 || cleared_wave == 8 )
		return true;
	if ( isDefined( total_waves ) && cleared_wave == total_waves - 1 )
		return true;
	return false;
}

is_ultimate_wave( cleared_wave, total_waves, mode_key )
{
	if ( isDefined( mode_key ) && mode_key == "unlimited" )
		return cleared_wave == 14;
	return isDefined( total_waves ) && cleared_wave == total_waves - 1;
}

can_pick_skill( id, cleared_wave, total_waves, mode_key )
{
	if ( !isAlive( self ) || maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( self ) || level.gameEnded )
		return false;
	if ( isDefined( self.zarena_selected_skills ) && self.zarena_selected_skills.size >= 7 )
		return false;
	if ( self has_skill( id ) )
		return false;
	if ( id < 1 || id >= 401 )
		return false;
	branch = int( id / 100 );
	rank = id - branch * 100;
	if ( branch < 0 || branch > 3 || rank < 1 || rank > 7 )
		return false;
	ult = ( rank == 7 );
	if ( is_ultimate_wave( cleared_wave, total_waves, mode_key ) )
		return ult;
	return !ult;
}

has_skill( id )
{
	if ( !isDefined( self.zarena_selected_skills ) )
		return false;
	for ( i = 0; i < self.zarena_selected_skills.size; i++ )
	{
		if ( self.zarena_selected_skills[ i ] == id )
			return true;
	}
	return false;
}

open_skill_menus( cleared_wave, total_waves, mode_key )
{
	if ( !is_skill_wave( cleared_wave, total_waves, mode_key ) )
		return;
	level.pveSupportWave = cleared_wave;
	if ( !isDefined( level.zarena_skill_hint ) || !level.zarena_skill_hint )
	{
		level.zarena_skill_hint = 1;
		maps\mp\gametypes\_zarena_coliseum::coliseum_set_dvar( "3443", 1 );
	}
	foreach ( player in getPlayers() )
	{
		if ( !isDefined( player ) || !isAlive( player ) || maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( player ) )
			continue;
		if ( isDefined( player.zarena_selected_skills ) && player.zarena_selected_skills.size >= 7 )
			continue;
		if ( isDefined( player.zarena_skill_menu_wave ) )
			continue;
		if ( player openpopupMenu( "zombiearena_levelup" ) == 1 )
		{
			player.zarena_skill_menu_wave = cleared_wave;
			player.zarena_skill_menu_total = total_waves;
			player.zarena_skill_menu_mode = mode_key;
			codolprintln( "CoDOL zarena coliseum skill menu opened: wave=" + cleared_wave + " player=" + player getEntityNumber() );
		}
	}
}

close_player_skill_menu()
{
	if ( !isDefined( self.zarena_skill_menu_wave ) )
		return;
	self.zarena_skill_menu_wave = undefined;
	self.zarena_skill_menu_total = undefined;
	self.zarena_skill_menu_mode = undefined;
	self closepopupMenu( "zombiearena_levelup" );
}

close_all_skill_menus()
{
	foreach ( player in getPlayers() )
	{
		if ( isDefined( player ) )
			player close_player_skill_menu();
	}
}

accept_skill_string( raw )
{
	if ( !isDefined( raw ) || raw == "" || raw.size > 4 )
		return false;
	for ( i = 0; i < raw.size; i++ )
	{
		if ( !isSubStr( "0123456789", getSubStr( raw, i, i + 1 ) ) )
			return false;
	}
	return true;
}

menu_response( menu, response )
{
	if ( !isDefined( self.zarena_skill_menu_wave ) )
		return false;
	if ( menu != "zombiearena_levelup" && menu != "35" )
		return false;
	if ( !accept_skill_string( response ) )
		return true;
	id = int( response );
	total = level.zarena_total_waves;
	if ( isDefined( self.zarena_skill_menu_total ) )
		total = self.zarena_skill_menu_total;
	mode_key = level.col_mode_key;
	if ( isDefined( self.zarena_skill_menu_mode ) )
		mode_key = self.zarena_skill_menu_mode;
	if ( !self can_pick_skill( id, self.zarena_skill_menu_wave, total, mode_key ) )
	{
		codolprintln( "CoDOL zarena coliseum skill rejected: id=" + id + " wave=" + self.zarena_skill_menu_wave );
		return true;
	}
	if ( self append_skill( id ) )
		self close_player_skill_menu();
	return true;
}

append_skill( id )
{
	if ( !isDefined( self.zarena_selected_skills ) )
		self.zarena_selected_skills = [];
	slot = self.zarena_selected_skills.size;
	// Atomic dedup + strict 7-slot capacity check.
	if ( slot >= 7 || self has_skill( id ) )
		return false;
	self setzarenaskill( id, slot );
	self.zarena_selected_skills[ slot ] = id;
	publish_skill_slots();
	if ( id == 104 )
		self reapply_move_speed();
	if ( id == 3 )
		self thread tank_damage_aura_loop();
	codolprintln( "CoDOL zarena coliseum skill accepted: id=" + id + " slot=" + slot );
	return true;
}

restore_skills()
{
	if ( isDefined( self.zarena_selected_skills ) )
	{
		for ( i = 0; i < self.zarena_selected_skills.size; i++ )
			self setzarenaskill( self.zarena_selected_skills[ i ], i );
		publish_skill_slots();
		if ( self has_skill( 3 ) )
			self thread tank_damage_aura_loop();
	}
	if ( self has_gambler_perk( 401 ) )
		self thread gambler_sprint_ram_loop();
	if ( self has_gambler_perk( 406 ) )
		self thread gambler_rotating_guns_loop();
	self reapply_move_speed();
}

// Tank skill 3: periodic damage aura around player (10 dmg every 0.8s within 190u).
tank_damage_aura_loop()
{
	self notify( "col_tank_aura_replaced" );
	self endon( "col_tank_aura_replaced" );
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "zarena_end_game" );

	pulse = 0;
	for ( ;; )
	{
		wait( 0.8 );
		if ( !isAlive( self ) || maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( self ) )
			continue;
		if ( !isDefined( level.zarena_enemies ) )
			continue;
		hit_any = false;
		for ( i = 0; i < level.zarena_enemies.size; i++ )
		{
			ai = level.zarena_enemies[ i ];
			if ( !isDefined( ai ) || !isAlive( ai ) )
				continue;
			if ( distanceSquared( ai.origin, self.origin ) <= 190 * 190 )
			{
				ai doDamage( 10, self.origin + ( 0, 0, 32 ), self, self, 0, "MOD_UNKNOWN", 0, "none" );
				hit_any = true;
			}
		}
		if ( hit_any )
		{
			if ( pulse % 3 == 0 && isDefined( level.col_fx_skill_dmg_aura ) && level.col_fx_skill_dmg_aura > 0 )
				level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_skill_dmg_aura, self.origin + ( 0, 0, 12 ), ( 0, 0, 0 ), 0.9 );
			pulse++;
		}
	}
}

encode_skill_stream( player )
{
	c = player getEntityNumber();
	if ( c < 0 || c > 3 || !isDefined( player.zarena_selected_skills ) )
		return "";
	stream = "" + c + "1";
	for ( i = 0; i < player.zarena_selected_skills.size; i++ )
	{
		id = player.zarena_selected_skills[ i ];
		hundreds = int( id / 100 );
		stream = stream + hundreds + ( id - hundreds * 100 );
	}
	return stream;
}

publish_skill_slots()
{
	players = getPlayers();
	used = [];
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( !isDefined( player ) )
			continue;
		c = player getEntityNumber();
		if ( c < 0 || c > 3 )
			continue;
		slot = c + 1;
		used[ used.size ] = slot;
		stream = encode_skill_stream( player );
		maps\mp\gametypes\_zarena_coliseum::coliseum_set_dvar( "ui_zarena_skill_list_" + slot, stream );
	}
	for ( slot = 1; slot <= 4; slot++ )
	{
		taken = false;
		for ( j = 0; j < used.size; j++ )
		{
			if ( used[ j ] == slot )
				taken = true;
		}
		if ( !taken )
			maps\mp\gametypes\_zarena_coliseum::coliseum_set_dvar( "ui_zarena_skill_list_" + slot, "" );
	}
}

// ---------------------------------------------------------------------------
// Combat Modifiers (Tank 1/2/6/7, Support 101/102/103/105, Sniper 201/205/206/207,
// Rampager 304/306/307, Gambler 401..408)
// NOTE: Native C CODOL_ZarenaBulletDamage already applies 201/204/205/206 and
// Sniper 207 Quad (4x) to WEAPTYPE_BULLET damage; GSC skips bullet overlap so
// bonuses NEVER double-stack!
// ---------------------------------------------------------------------------
incoming_damage_override( iDamage, eAttacker, sMeansOfDeath )
{
	// Gambler 407: Explosive & grenade protection (100% self-blast immunity, 75% reduction otherwise).
	is_explosive = isDefined( sMeansOfDeath ) &&
		( sMeansOfDeath == "MOD_GRENADE" || sMeansOfDeath == "MOD_GRENADE_SPLASH" ||
		  sMeansOfDeath == "MOD_PROJECTILE_SPLASH" || sMeansOfDeath == "MOD_EXPLOSIVE" );
	if ( is_explosive )
	{
		has_407 = self has_gambler_perk( 407 );
		if ( !has_407 )
		{
			foreach ( ally in getPlayers() )
			{
				if ( !isDefined( ally ) || ally == self || !isAlive( ally ) )
					continue;
				if ( ally has_gambler_perk( 407 ) && distanceSquared( ally.origin, self.origin ) <= 260 * 260 )
				{
					has_407 = true;
					break;
				}
			}
		}
		if ( has_407 )
		{
			if ( isDefined( eAttacker ) && eAttacker == self )
				return 0;
			iDamage = int( iDamage * 25 / 100 );
			if ( iDamage < 1 )
				iDamage = 1;
		}
	}

	// Nearby Tank ally with active Ultimate 7 absorbs incoming zombie damage.
	// Guard against Tank-to-Tank mutual redirection recursion.
	if ( isDefined( eAttacker ) && maps\mp\gametypes\_zarena_coliseum::coliseum_is_zombie( eAttacker ) &&
	     !( isDefined( self.col_absorb_active ) && self.col_absorb_active ) &&
	     !( isDefined( level.col_in_absorb_redirect ) && level.col_in_absorb_redirect ) )
	{
		foreach ( ally in getPlayers() )
		{
			if ( !isDefined( ally ) || ally == self || !isAlive( ally ) )
				continue;
			if ( maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( ally ) )
				continue;
			if ( isDefined( ally.col_absorb_active ) && ally.col_absorb_active &&
			     distanceSquared( ally.origin, self.origin ) <= 360 * 360 )
			{
				level.col_in_absorb_redirect = true;
				ally doDamage( int( iDamage * 0.5 ), self.origin );
				level.col_in_absorb_redirect = false;
				return 0;
			}
		}
	}

	// Support 103 nearby ally aura reduces enemy damage by 15%.
	if ( isDefined( eAttacker ) && maps\mp\gametypes\_zarena_coliseum::coliseum_is_zombie( eAttacker ) )
	{
		foreach ( ally in common_scripts\_pve_companion::combatants() )
		{
			if ( !isDefined( ally ) || !isAlive( ally ) )
				continue;
			if ( distanceSquared( ally.origin, self.origin ) <= 320 * 320 && ally has_skill( 103 ) )
			{
				iDamage = int( iDamage * 85 / 100 );
				break;
			}
		}
	}

	// Tank 6 reduces special/elite/boss damage by 25%.
	if ( self has_skill( 6 ) && isDefined( eAttacker ) &&
	     ( ( isDefined( eAttacker.zarena_is_elite ) && eAttacker.zarena_is_elite ) ||
	       ( isDefined( eAttacker.zarena_is_boss ) && eAttacker.zarena_is_boss ) ) )
		iDamage = int( iDamage * 75 / 100 );

	// Tank branch baseline reduction (+6% per rank, capped 30%).
	tank_ranks = count_branch_skills( 0 );
	if ( tank_ranks > 0 )
	{
		pct = tank_ranks * 6;
		if ( pct > 30 )
			pct = 30;
		iDamage = int( iDamage * ( 100 - pct ) / 100 );
		if ( iDamage < 1 )
			iDamage = 1;
	}

	// Gambler 405: low-health shock burst when hit by zombie (10s cooldown).
	if ( self has_gambler_perk( 405 ) && isDefined( eAttacker ) &&
	     maps\mp\gametypes\_zarena_coliseum::coliseum_is_zombie( eAttacker ) &&
	     isDefined( self.health ) && ( self.health - iDamage ) <= 45 &&
	     ( !isDefined( self.col_g405_at ) || getTime() >= self.col_g405_at ) )
	{
		self.col_g405_at = getTime() + 10000;
		self thread gambler_shock_burst();
	}

	if ( isDefined( self.col_bonus_armor ) && self.col_bonus_armor > 0 )
	{
		if ( self.col_bonus_armor >= iDamage )
		{
			self.col_bonus_armor = self.col_bonus_armor - iDamage;
			return 0;
		}
		iDamage = iDamage - self.col_bonus_armor;
		self.col_bonus_armor = 0;
	}
	return iDamage;
}

gambler_shock_burst()
{
	if ( !isDefined( self ) || !isDefined( self.origin ) )
		return;
	origin = self.origin + ( 0, 0, 32 );
	if ( isDefined( level.col_fx_skill_tesla ) && level.col_fx_skill_tesla > 0 )
		level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_skill_tesla, origin, ( 0, 0, 0 ), 1.0 );
	if ( !isDefined( level.zarena_enemies ) )
		return;
	for ( i = 0; i < level.zarena_enemies.size; i++ )
	{
		ai = level.zarena_enemies[ i ];
		if ( !isDefined( ai ) || !isAlive( ai ) )
			continue;
		if ( distanceSquared( ai.origin, self.origin ) <= 185 * 185 )
			ai doDamage( 65, origin, self, self, 0, "MOD_UNKNOWN", 0, "none" );
	}
}

outgoing_damage_override( iDamage, sMeansOfDeath, target, headshot )
{
	is_bullet = isDefined( sMeansOfDeath ) &&
		( sMeansOfDeath == "MOD_RIFLE_BULLET" || sMeansOfDeath == "MOD_PISTOL_BULLET" || sMeansOfDeath == "MOD_HEAD_SHOT" );

	pct = 0;
	// Native C CODOL_ZarenaBulletDamage already handles 201/205/206 on bullets;
	// only apply them here for non-bullet weapons (grenades, launchers, melee).
	if ( !is_bullet )
	{
		if ( self has_skill( 201 ) )
			pct = pct + 20;
		if ( self has_skill( 205 ) && isDefined( target ) &&
		     ( ( isDefined( target.zarena_is_elite ) && target.zarena_is_elite ) ||
		       ( isDefined( target.zarena_is_boss ) && target.zarena_is_boss ) ||
		       ( isDefined( target.zarena_is_miniboss ) && target.zarena_is_miniboss ) ) )
			pct = pct + 30;
		if ( self has_skill( 206 ) && isDefined( headshot ) && headshot )
			pct = pct + 25;
	}
	else if ( self has_gambler_perk( 403 ) && !self has_skill( 403 ) )
	{
		// Gambler 403: +35% on first or last round of current magazine.
		cur_wep = self getCurrentWeapon();
		if ( isDefined( cur_wep ) && cur_wep != "none" )
		{
			clip_max = weaponClipSize( cur_wep );
			clip_now = self getWeaponAmmoClip( cur_wep );
			if ( isDefined( clip_max ) && isDefined( clip_now ) && clip_max > 1 &&
			     ( clip_now == 0 || clip_now >= clip_max - 1 ) )
				pct = pct + 35;
		}
	}

	if ( self has_skill( 2 ) && isDefined( sMeansOfDeath ) && sMeansOfDeath == "MOD_MELEE" )
		pct = pct + 25;

	// Support 102 nearby ally empower (+15%).
	foreach ( ally in common_scripts\_pve_companion::combatants() )
	{
		if ( !isDefined( ally ) || ally == self || !isAlive( ally ) )
			continue;
		if ( distanceSquared( ally.origin, self.origin ) <= 320 * 320 && ally has_skill( 102 ) )
		{
			pct = pct + 15;
			break;
		}
	}

	if ( pct > 0 )
		iDamage = int( iDamage * ( 100 + pct ) / 100 );

	// Quad Damage (exact retail 4x): skip bullets when native C Quad is already
	// multiplying this player's bullets so Sniper 207 never stacks to 8x or 16x!
	if ( isDefined( self.col_quad_active ) && self.col_quad_active )
	{
		native_quad = is_bullet && isDefined( self.col_quad_native_until ) && getTime() < self.col_quad_native_until;
		if ( !native_quad )
			iDamage = iDamage * 4;
	}
	return iDamage;
}

// Post-hit hooks for Rampager 304 (ricochet), Gambler 402 (melee fire DoT).
on_player_hit_zombie( target, sMeansOfDeath, iDamage )
{
	if ( !isDefined( target ) || !isAlive( target ) || level.gameEnded )
		return;
	// Gambler 402: melee ignites target for 3 ticks of 15 fire damage.
	if ( sMeansOfDeath == "MOD_MELEE" && self has_gambler_perk( 402 ) &&
	     !( isDefined( target.col_burning ) && target.col_burning ) )
	{
		target.col_burning = true;
		level thread apply_melee_fire_dot( target, self );
	}
	// Rampager 304: bullet hit arcs bounded splash to 1 nearby zombie (rate-limited).
	if ( self has_skill( 304 ) && ( sMeansOfDeath == "MOD_RIFLE_BULLET" || sMeansOfDeath == "MOD_PISTOL_BULLET" ) )
	{
		if ( !isDefined( self.col_ricochet_at ) || getTime() >= self.col_ricochet_at )
		{
			self.col_ricochet_at = getTime() + 350;
			splash = int( iDamage * 0.45 );
			if ( splash > 12 && isDefined( level.zarena_enemies ) )
			{
				for ( i = 0; i < level.zarena_enemies.size; i++ )
				{
					other = level.zarena_enemies[ i ];
					if ( !isDefined( other ) || other == target || !isAlive( other ) )
						continue;
					if ( distanceSquared( other.origin, target.origin ) <= 140 * 140 )
					{
						other doDamage( splash, target.origin + ( 0, 0, 32 ), self, self, 0, "MOD_UNKNOWN", 0, "none" );
						break;
					}
				}
			}
		}
	}
}

apply_melee_fire_dot( ai, attacker )
{
	ai endon( "death" );
	level endon( "zarena_end_game" );
	for ( t = 0; t < 3; t++ )
	{
		wait( 0.8 );
		if ( !isDefined( ai ) || !isAlive( ai ) || level.gameEnded )
			return;
		if ( isDefined( level.col_fx_skill_fire ) && level.col_fx_skill_fire > 0 )
			level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_skill_fire, ai.origin + ( 0, 0, 48 ), ( 0, 0, 0 ), 0.9 );
		if ( isDefined( attacker ) && isPlayer( attacker ) )
			ai doDamage( 15, ai.origin, attacker, attacker, 0, "MOD_UNKNOWN", 0, "none" );
		else
			ai doDamage( 15, ai.origin );
	}
	if ( isDefined( ai ) )
		ai.col_burning = false;
}

on_player_kill( victim_origin )
{
	// Tank 1: kill grants +15 armor (up to 100).
	if ( self has_skill( 1 ) )
	{
		if ( !isDefined( self.col_bonus_armor ) )
			self.col_bonus_armor = 0;
		self.col_bonus_armor = self.col_bonus_armor + 15;
		if ( self.col_bonus_armor > 100 )
			self.col_bonus_armor = 100;
	}

	// Support 101 / Support ranks: heal self and nearby teammates.
	sup = count_branch_skills( 1 );
	if ( sup > 0 && isAlive( self ) && !maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( self ) )
	{
		heal = sup * 6;
		if ( self has_skill( 101 ) )
			heal = heal + 8;
		foreach ( ally in common_scripts\_pve_companion::combatants() )
		{
			if ( !isDefined( ally ) || !isAlive( ally ) || maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( ally ) )
				continue;
			if ( ally == self || distanceSquared( ally.origin, self.origin ) <= 320 * 320 )
			{
				if ( ally.health < ally.maxhealth )
				{
					ally.health = ally.health + heal;
					if ( ally.health > ally.maxhealth )
						ally.health = ally.maxhealth;
				}
			}
		}
	}

	if ( !isDefined( victim_origin ) )
		return;

	// Rampager 306: killed zombie explodes (non-recursive via MOD_UNKNOWN, rate-limited).
	if ( self has_skill( 306 ) && ( !isDefined( self.col_explode_at ) || getTime() >= self.col_explode_at ) )
	{
		self.col_explode_at = getTime() + 700;
		if ( isDefined( level.col_fx_fire_shroom ) && level.col_fx_fire_shroom > 0 )
			playFx( level.col_fx_fire_shroom, victim_origin + ( 0, 0, 24 ) );
		if ( isDefined( level.zarena_enemies ) )
		{
			hit = 0;
			for ( i = 0; i < level.zarena_enemies.size && hit < 4; i++ )
			{
				other = level.zarena_enemies[ i ];
				if ( !isDefined( other ) || !isAlive( other ) )
					continue;
				if ( distanceSquared( other.origin, victim_origin ) <= 170 * 170 )
				{
					other doDamage( 85, victim_origin + ( 0, 0, 24 ), self, self, 0, "MOD_UNKNOWN", 0, "none" );
					hit++;
				}
			}
		}
	}

	// Gambler 404: kill chains electro arcs up to 3 nearby zombies.
	if ( self has_gambler_perk( 404 ) && ( !isDefined( self.col_electro_at ) || getTime() >= self.col_electro_at ) )
	{
		self.col_electro_at = getTime() + 800;
		if ( isDefined( level.col_fx_skill_tesla ) && level.col_fx_skill_tesla > 0 )
			level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_skill_tesla, victim_origin + ( 0, 0, 36 ), ( 0, 0, 0 ), 0.9 );
		if ( isDefined( level.zarena_enemies ) )
		{
			hit = 0;
			for ( i = 0; i < level.zarena_enemies.size && hit < 3; i++ )
			{
				other = level.zarena_enemies[ i ];
				if ( !isDefined( other ) || !isAlive( other ) )
					continue;
				if ( distanceSquared( other.origin, victim_origin ) <= 220 * 220 )
				{
					other doDamage( 70, victim_origin + ( 0, 0, 36 ), self, self, 0, "MOD_UNKNOWN", 0, "none" );
					hit++;
				}
			}
		}
	}
}

count_branch_skills( branch )
{
	if ( !isDefined( self.zarena_selected_skills ) )
		return 0;
	n = 0;
	for ( i = 0; i < self.zarena_selected_skills.size; i++ )
	{
		if ( int( self.zarena_selected_skills[ i ] / 100 ) == branch )
			n++;
	}
	return n;
}

ultimate_ready_row( id )
{
	if ( id == 107 )
		return "za_ult_support";
	if ( id == 207 )
		return "za_ult_sniper";
	if ( id == 307 )
		return "za_ult_ramp";
	return "za_ult_tank";
}

reset_ultimate_cooldown()
{
	self.col_ult_ready_at = 0;
	if ( isDefined( self ready_ultimate() ) )
		self showHudSplash( "za_pwup_ult", 0 );
}

cleanup_ultimate_hud()
{
	self notify( "col_ult_hud_replaced" );
	if ( isDefined( self.col_ult_hud_label ) )
	{
		self.col_ult_hud_label destroy();
		self.col_ult_hud_label = undefined;
	}
	if ( isDefined( self.col_ult_hud_bg ) )
	{
		self.col_ult_hud_bg destroy();
		self.col_ult_hud_bg = undefined;
	}
	if ( isDefined( self.col_ult_hud_fill ) )
	{
		self.col_ult_hud_fill destroy();
		self.col_ult_hud_fill = undefined;
	}
}

ultimate_hud()
{
	self cleanup_ultimate_hud();
	self endon( "col_ult_hud_replaced" );
	self endon( "disconnect" );
	level endon( "zarena_end_game" );

	label = newClientHudElem( self );
	label.horzAlign = "right";
	label.vertAlign = "middle";
	label.alignX = "right";
	label.alignY = "middle";
	label.x = -26;
	label.y = 96;
	label.sort = 42;
	label.font = "hudsmall";
	label.fontScale = 1.2;
	label.color = ( 1, 1, 1 );
	label.alpha = 0;
	label.foreground = true;
	label.hidewheninmenu = true;
	self.col_ult_hud_label = label;

	bar_bg = newClientHudElem( self );
	bar_bg.horzAlign = "right";
	bar_bg.vertAlign = "middle";
	bar_bg.alignX = "right";
	bar_bg.alignY = "middle";
	bar_bg.x = -6;
	bar_bg.y = 86;
	bar_bg.sort = 41;
	bar_bg.foreground = true;
	bar_bg.hidewheninmenu = true;
	bar_bg.color = ( 0.25, 0.25, 0.25 );
	bar_bg.alpha = 0;
	bar_bg setShader( "progress_bar_bg", 8, 64 );
	self.col_ult_hud_bg = bar_bg;

	bar_fill = newClientHudElem( self );
	bar_fill.horzAlign = "right";
	bar_fill.vertAlign = "middle";
	bar_fill.alignX = "right";
	bar_fill.alignY = "bottom";
	bar_fill.x = -6;
	bar_fill.y = 118;
	bar_fill.sort = 42;
	bar_fill.foreground = true;
	bar_fill.hidewheninmenu = true;
	bar_fill.color = ( 0.85, 0.1, 0.1 );
	bar_fill.alpha = 0;
	bar_fill setShader( "progress_bar_fill", 6, 60 );
	self.col_ult_hud_fill = bar_fill;

	announced = false;
	last_height = -1;
	for ( ;; )
	{
		ult = self ready_ultimate();
		if ( !isDefined( ult ) )
		{
			announced = false;
			label.alpha = 0;
			bar_bg.alpha = 0;
			bar_fill.alpha = 0;
			last_height = -1;
			wait( 0.35 );
			continue;
		}
		ready_at = 0;
		if ( isDefined( self.col_ult_ready_at ) )
			ready_at = self.col_ult_ready_at;
		remaining = ready_at - getTime();
		if ( remaining > 0 )
		{
			announced = false;
			label.alpha = 1;
			label setValue( int( remaining / 1000.0 + 0.999 ) );
			bar_bg.alpha = 0.55;
			pct = 1.0 - remaining / 60000.0;
			if ( pct < 0 )
				pct = 0;
			if ( pct > 1 )
				pct = 1;
			height = int( 60.0 * pct + 0.5 );
			if ( height < 1 )
				height = 1;
			if ( height != last_height )
			{
				bar_fill setShader( "progress_bar_fill", 6, height );
				last_height = height;
			}
			bar_fill.alpha = 0.85;
		}
		else
		{
			if ( !announced )
			{
				announced = true;
				self showHudSplash( ultimate_ready_row( ult ), 0 );
			}
			label.alpha = 0;
			bar_bg.alpha = 0;
			bar_fill.alpha = 0;
			last_height = -1;
		}
		wait( 0.25 );
	}
}

watch_ultimate_input()
{
	self notify( "col_ult_watch_replaced" );
	self endon( "col_ult_watch_replaced" );
	self endon( "disconnect" );
	level endon( "zarena_end_game" );

	self notifyOnPlayerCommand( "zarena_ultimate_pressed", "+actionslot 1" );
	for ( ;; )
	{
		self waittill( "zarena_ultimate_pressed" );
		if ( level.gameEnded || !isAlive( self ) || maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( self ) )
			continue;
		ult = self ready_ultimate();
		if ( !isDefined( ult ) )
			continue;
		if ( !isDefined( self.col_ult_ready_at ) )
			self.col_ult_ready_at = 0;
		if ( getTime() < self.col_ult_ready_at )
			continue;
		// Matches native C CODOL_ZA_QUAD_COOLDOWN_MS = 60000 so Sniper 207 never drifts.
		self.col_ult_ready_at = getTime() + 60000;
		self showHudSplash( "za_pwup_ult", 0 );
		if ( ult == 207 )
		{
			self thread temp_quad_damage( 15 );
			self iPrintLnBold( "终极技激活：15 秒狂暴四倍伤害！" );
		}
		else if ( ult == 107 )
		{
			if ( soundExists( "heal_all" ) )
				self playLocalSound( "heal_all" );
			if ( isDefined( level.col_fx_skill_sup_aura ) && level.col_fx_skill_sup_aura > 0 )
				level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_skill_sup_aura, self.origin + ( 0, 0, 12 ), ( 0, 0, 0 ), 2.5 );
			foreach ( ally in common_scripts\_pve_companion::rescueTargets() )
			{
				if ( !isDefined( ally ) )
					continue;
				if ( isDefined( level.col_fx_skill_heal ) && level.col_fx_skill_heal > 0 )
					playFx( level.col_fx_skill_heal, ally.origin + ( 0, 0, 32 ) );
				if ( isDefined( level.col_fx_skill_heal_burst ) && level.col_fx_skill_heal_burst > 0 )
					playFx( level.col_fx_skill_heal_burst, ally.origin + ( 0, 0, 24 ) );
				if ( isAlive( ally ) && !maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( ally ) )
					ally.health = ally.maxhealth;
				else if ( maps\mp\gametypes\_zarena_coliseum::coliseum_is_in_laststand( ally ) )
					ally maps\mp\gametypes\_zarena_coliseum_revive::revive_in_place( ally.downs, false, false );
			}
			self iPrintLnBold( "终极技激活：全队满血复活！" );
		}
		else if ( ult == 7 )
		{
			if ( isDefined( level.col_fx_skill_tank_aura ) && level.col_fx_skill_tank_aura > 0 )
				level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_skill_tank_aura, self.origin + ( 0, 0, 12 ), ( 0, 0, 0 ), 2.5 );
			self thread temp_tank_absorb( 15 );
			self trigger_shock_nova();
			self iPrintLnBold( "终极技激活：15 秒自我牺牲承伤护盾！" );
		}
		else
		{
			self thread exec_carpet_bomb();
			self refill_player_ammo();
			self iPrintLnBold( "终极技激活：正前方地毯式轰炸！" );
		}
		wait( 0.25 );
	}
}

ready_ultimate()
{
	if ( self has_skill( 207 ) )
		return 207;
	if ( self has_skill( 107 ) )
		return 107;
	if ( self has_skill( 7 ) )
		return 7;
	if ( self has_skill( 307 ) )
		return 307;
	return undefined;
}
