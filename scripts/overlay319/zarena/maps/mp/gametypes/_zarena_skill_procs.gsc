// Clean-room Zarena skill procs, weapon chain lightning, and active ultimates (+actionslot 1).
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;

watch_ultimate_and_summaries()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	self notify( "za_watch_ult_restart" );
	self endon( "za_watch_ult_restart" );

	for ( ;; )
	{
		wait( 0.05 );
		if ( !za_player_valid( self ) )
		{
			continue;
		}
		if ( self actionSlotOneButtonPressed() )
		{
			self try_activate_ultimate();
			wait( 0.4 );
		}
	}
}

try_activate_ultimate()
{
	now = getTime();
	if ( isDefined( self.za_ult_ready_at ) && now < self.za_ult_ready_at )
	{
		return;
	}
	if ( self maps\mp\gametypes\_zarena_skills::has_skill( 7 ) )
	{
		self activate_tank_ultimate();
	}
	else if ( self maps\mp\gametypes\_zarena_skills::has_skill( 107 ) )
	{
		self activate_support_ultimate();
	}
	else if ( self maps\mp\gametypes\_zarena_skills::has_skill( 207 ) )
	{
		self activate_sniper_ultimate();
	}
	else if ( self maps\mp\gametypes\_zarena_skills::has_skill( 307 ) )
	{
		self activate_rampager_ultimate();
	}
	else
	{
		return;
	}
	self.za_ult_ready_at = now + 60000;
}

activate_tank_ultimate()
{
	// Correct mapping: Tank (7) plays tank line, Sniper (207) plays sniper line.
	maps\mp\gametypes\_zarena_hud::announce_priority( "za_m1_ultimate_tank", false, 1000 );
	self.za_absorb_until = getTime() + 15000;
	self thread ultimate_flash_tint( ( 0.25, 0.55, 1.0 ) );
	self iprintlnbold( "Aegis Shield Active (15s)" );
}

activate_support_ultimate()
{
	maps\mp\gametypes\_zarena_hud::announce_priority( "za_m1_ultimate_support", false, 1000 );
	self thread ultimate_flash_tint( ( 0.25, 1.0, 0.45 ) );
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( isDefined( p.za_downed ) && p.za_downed )
		{
			p maps\mp\gametypes\_zarena_laststand::revive_success( self, 3.0 );
		}
		else if ( isAlive( p ) )
		{
			p.health = p.maxhealth;
		}
	}
	self iprintlnbold( "Mass Revival Activated!" );
}

activate_sniper_ultimate()
{
	// Correct mapping: Sniper (207) plays sniper line (never swapped with Tank 7).
	maps\mp\gametypes\_zarena_hud::announce_priority( "za_m1_ultimate_sniper", false, 1000 );
	self codol_zarenaQuad( true );
	self.za_quad_until = getTime() + 10000;
	self thread expire_quad_damage( 10.0 );
	self thread ultimate_flash_tint( ( 1.0, 0.25, 0.90 ) );
	self iprintlnbold( "Quad Damage Active (10s)!" );
}

expire_quad_damage( delaySec )
{
	self notify( "za_quad_expire_restart" );
	self endon( "za_quad_expire_restart" );
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	wait( delaySec );
	if ( isDefined( self ) )
	{
		self codol_zarenaQuad( false );
		self.za_quad_until = undefined;
	}
}

activate_rampager_ultimate()
{
	maps\mp\gametypes\_zarena_hud::announce_priority( "za_m1_ultimate_rampager", false, 1000 );
	self thread ultimate_flash_tint( ( 1.0, 0.45, 0.10 ) );
	self iprintlnbold( "Carpet Barrage Inbound!" );
	self thread run_carpet_barrage();
}

run_carpet_barrage()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	fwd = anglesToForward( self getPlayerAngles() );
	base = self.origin + fwd * 144;
	for ( s = 0; s < 4; s++ )
	{
		pos = za_safe_ground( base + fwd * ( s * 112 ) );
		if ( isDefined( level._effect[ "za_aerial_exp" ] ) )
		{
			playFX( level._effect[ "za_aerial_exp" ], pos );
		}
		damage_enemies_in_radius( pos, 16384, 80, 4, self, "MOD_EXPLOSIVE" );
		wait( 0.35 );
	}
}

ultimate_flash_tint( color )
{
	self endon( "disconnect" );
	hud = newClientHudElem( self );
	hud.horzAlign = "fullscreen";
	hud.vertAlign = "fullscreen";
	hud.foreground = false;
	hud.hidewheninmenu = true;
	hud.color = color;
	hud setShader( "white", 640, 480 );
	hud.alpha = 0.26;
	hud fadeOverTime( 0.95 );
	hud.alpha = 0;
	self thread destroy_hud_after( hud, 1.0 );
}

destroy_hud_after( hud, delaySec )
{
	self endon( "disconnect" );
	wait( delaySec );
	if ( isDefined( hud ) )
	{
		hud destroy();
	}
}

is_chain_weapon( weaponName )
{
	if ( !isDefined( weaponName ) || weaponName == "" )
	{
		return false;
	}
	return weaponName == "famasss_mp" || weaponName == "famassscny_mp" || weaponName == "acrrekcol_mp" || weaponName == "veprrekcol_mp" || weaponName == "warhammer_mp";
}

on_enemy_hit_procs( attacker, victim, dmg, mod, weaponName )
{
	if ( !isDefined( attacker ) || !isPlayer( attacker ) )
	{
		return dmg;
	}
	outDmg = dmg;
	if ( mod == "MOD_MELEE" && attacker maps\mp\gametypes\_zarena_skills::has_skill( 2 ) )
	{
		outDmg = int( outDmg * 1.25 );
	}
	if ( mod == "MOD_MELEE" && attacker maps\mp\gametypes\_zarena_skills::has_skill( 402 ) )
	{
		victim thread melee_burn_dot( attacker );
	}
	if ( isDefined( attacker.za_quad_until ) && getTime() < attacker.za_quad_until )
	{
		outDmg = outDmg * 4;
	}
	outDmg = apply_ally_inspire_bonus( attacker, outDmg );
	if ( is_chain_weapon( weaponName ) && randomInt( 100 ) < 20 )
	{
		level thread chain_lightning_proc( attacker, victim, int( outDmg * 0.5 ) );
	}
	if ( attacker maps\mp\gametypes\_zarena_skills::has_skill( 304 ) )
	{
		maybe_rampager_splash( attacker, victim, int( outDmg * 0.25 ) );
	}
	return outDmg;
}

apply_ally_inspire_bonus( attacker, dmg )
{
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( p != attacker && p maps\mp\gametypes\_zarena_skills::has_skill( 102 ) && distanceSquared( p.origin, attacker.origin ) <= 160000 )
		{
			return int( dmg * 1.15 );
		}
	}
	return dmg;
}

on_enemy_kill_procs( attacker, victim )
{
	if ( !isDefined( attacker ) || !isPlayer( attacker ) )
	{
		return;
	}
	if ( attacker maps\mp\gametypes\_zarena_skills::has_skill( 1 ) )
	{
		if ( !isDefined( attacker.za_armor ) )
		{
			attacker.za_armor = 0;
		}
		attacker.za_armor = attacker.za_armor + 15;
		if ( attacker.za_armor > 100 )
		{
			attacker.za_armor = 100;
		}
	}
	if ( attacker maps\mp\gametypes\_zarena_skills::has_skill( 101 ) )
	{
		heal_allies_in_radius( attacker.origin, 160000, 15 );
	}
	now = getTime();
	if ( attacker maps\mp\gametypes\_zarena_skills::has_skill( 306 ) )
	{
		if ( !isDefined( attacker.za_next_306_ms ) || now >= attacker.za_next_306_ms )
		{
			attacker.za_next_306_ms = now + 250;
			damage_enemies_in_radius( victim.origin, 25600, 45, 4, attacker, "MOD_EXPLOSIVE" );
		}
	}
	if ( attacker maps\mp\gametypes\_zarena_skills::has_skill( 404 ) )
	{
		if ( !isDefined( attacker.za_next_404_ms ) || now >= attacker.za_next_404_ms )
		{
			attacker.za_next_404_ms = now + 1200;
			damage_enemies_in_radius( victim.origin, 36864, 35, 3, attacker, "MOD_UNKNOWN" );
		}
	}
}

chain_lightning_proc( attacker, originActor, hopDmg )
{
	if ( hopDmg < 1 )
	{
		hopDmg = 1;
	}
	if ( hopDmg > 250 )
	{
		hopDmg = 250;
	}
	damage_enemies_in_radius( originActor.origin, 57600, hopDmg, 3, attacker, "MOD_PROJECTILE" );
	if ( isDefined( level._effect[ "za_shock" ] ) )
	{
		playFX( level._effect[ "za_shock" ], originActor.origin + ( 0, 0, 36 ) );
	}
}

maybe_rampager_splash( attacker, victim, splashDmg )
{
	now = getTime();
	if ( isDefined( attacker.za_splash_cd_until ) && now < attacker.za_splash_cd_until )
	{
		return;
	}
	attacker.za_splash_cd_until = now + 250;
	if ( splashDmg > 30 )
	{
		splashDmg = 30;
	}
	if ( splashDmg < 1 )
	{
		splashDmg = 1;
	}
	damage_enemies_in_radius( victim.origin, 12544, splashDmg, 3, attacker, "MOD_UNKNOWN" );
}

melee_burn_dot( attacker )
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	for ( i = 0; i < 3; i++ )
	{
		wait( 0.5 );
		if ( !isDefined( self ) || !isAlive( self ) )
		{
			return;
		}
		if ( isDefined( level._effect[ "za_fire_torso" ] ) )
		{
			playFX( level._effect[ "za_fire_torso" ], self.origin + ( 0, 0, 32 ) );
		}
		self doDamage( 12, self.origin, attacker, attacker, 0, "MOD_UNKNOWN" );
	}
}

damage_enemies_in_radius( center, radSq, dmg, maxHits, attacker, mod )
{
	if ( !isDefined( level.zarena_enemies ) )
	{
		return;
	}
	snap = za_copy_array( level.zarena_enemies );
	hits = 0;
	for ( i = 0; i < snap.size; i++ )
	{
		ai = snap[ i ];
		if ( !isDefined( ai ) || !isAlive( ai ) )
		{
			continue;
		}
		if ( distanceSquared( ai.origin, center ) <= radSq )
		{
			ai doDamage( dmg, center, attacker, attacker, 0, mod );
			hits = hits + 1;
			if ( hits >= maxHits )
			{
				return;
			}
		}
	}
}

heal_allies_in_radius( center, radSq, amount )
{
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( distanceSquared( p.origin, center ) <= radSq && p.health < p.maxhealth )
		{
			p.health = p.health + amount;
			if ( p.health > p.maxhealth )
			{
				p.health = p.maxhealth;
			}
		}
	}
}

redirect_tank_absorb( victim, attacker, dmg )
{
	players = za_get_alive_players();
	now = getTime();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( p != victim && isDefined( p.za_absorb_until ) && now < p.za_absorb_until && distanceSquared( p.origin, victim.origin ) <= 360000 )
		{
			p doDamage( dmg, p.origin, attacker, attacker, 0, "MOD_MELEE" );
			return true;
		}
	}
	return false;
}

absorb_player_armor( player, dmg )
{
	if ( !isDefined( player.za_armor ) || player.za_armor <= 0 )
	{
		return dmg;
	}
	if ( player.za_armor >= dmg )
	{
		player.za_armor = player.za_armor - dmg;
		return 0;
	}
	rem = dmg - player.za_armor;
	player.za_armor = 0;
	return rem;
}

tank_aura_loop()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	self notify( "za_tank_aura_restart" );
	self endon( "za_tank_aura_restart" );
	for ( ;; )
	{
		wait( 1.0 );
		if ( za_player_valid( self ) )
		{
			damage_enemies_in_radius( self.origin, 32400, 8, 4, self, "MOD_UNKNOWN" );
		}
	}
}

resupply_offhand_loop( slot, interval )
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	key = "za_resupply_restart_" + slot;
	self notify( key );
	self endon( key );
	for ( ;; )
	{
		wait( interval );
		if ( !za_player_valid( self ) )
		{
			continue;
		}
		offhands = self getWeaponsListOffhands();
		if ( slot < offhands.size )
		{
			w = offhands[ slot ];
			clip = self getWeaponAmmoClip( w );
			maxCap = weaponMaxAmmo( w );
			if ( !isDefined( maxCap ) || maxCap <= 0 )
			{
				maxCap = 2;
			}
			if ( isDefined( clip ) && clip < maxCap )
			{
				self setWeaponAmmoClip( w, clip + 1 );
			}
		}
	}
}

gambler_sprint_knockback_loop()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	self notify( "za_gambler_sprint_restart" );
	self endon( "za_gambler_sprint_restart" );
	for ( ;; )
	{
		wait( 0.2 );
		if ( !za_player_valid( self ) )
		{
			continue;
		}
		vel = self getVelocity();
		if ( !isDefined( vel ) || ( vel[ 0 ] * vel[ 0 ] + vel[ 1 ] * vel[ 1 ] ) < 48400 )
		{
			continue;
		}
		damage_enemies_in_radius( self.origin, 2704, 1, 1, self, "MOD_CRUSH" );
		wait( 3.5 );
	}
}

gambler_gun_loan_loop()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	self notify( "za_gambler_loan_restart" );
	self endon( "za_gambler_loan_restart" );
	pool = gambler_gun_pool();
	for ( ;; )
	{
		wait( 30.0 );
		if ( !za_player_valid( self ) )
		{
			self remove_gambler_loan_gun( false );
			continue;
		}
		self swap_gambler_loan_gun( pool );
	}
}

gambler_gun_pool()
{
	pool = [];
	pool[ 0 ] = "m4_mp";
	pool[ 1 ] = "ak47_mp";
	pool[ 2 ] = "mp5k_mp";
	pool[ 3 ] = "scar_mp";
	pool[ 4 ] = "m1014_mp";
	pool[ 5 ] = "rpd_mp";
	return pool;
}

swap_gambler_loan_gun( pool )
{
	if ( self hasWeapon( "supercutlass_mp" ) )
	{
		return;
	}
	last = self.za_gambler_gun;
	self remove_gambler_loan_gun( true );
	candidates = [];
	for ( i = 0; i < pool.size; i++ )
	{
		g = pool[ i ];
		composed = codol_getActorWeaponRecipe( g );
		if ( isDefined( composed ) && composed != "" && composed != "none" && composed != g )
		{
			g = composed;
		}
		if ( za_safe_weapon( g ) && codol_isWeaponPublished( g ) && !self hasWeapon( g ) )
		{
			candidates[ candidates.size ] = g;
		}
	}
	if ( candidates.size == 0 )
	{
		return;
	}
	gun = pick_non_repeating_gun( candidates, last );
	before = self getCurrentWeapon();
	self giveWeapon( gun );
	if ( !self hasWeapon( gun ) )
	{
		return;
	}
	self setWeaponAmmoClip( gun, weaponClipSize( gun ) );
	if ( self getWeaponAmmoClip( gun ) <= 0 )
	{
		self takeWeapon( gun );
		return;
	}
	self.za_gambler_gun = gun;
	self.za_gambler_before_gun = before;
	self switchToWeapon( gun );
}

pick_non_repeating_gun( candidates, last )
{
	if ( !isDefined( last ) || candidates.size <= 1 )
	{
		return candidates[ randomInt( candidates.size ) ];
	}
	filtered = [];
	for ( i = 0; i < candidates.size; i++ )
	{
		if ( candidates[ i ] != last )
		{
			filtered[ filtered.size ] = candidates[ i ];
		}
	}
	if ( filtered.size == 0 )
	{
		return candidates[ randomInt( candidates.size ) ];
	}
	return filtered[ randomInt( filtered.size ) ];
}

remove_gambler_loan_gun( restore )
{
	if ( !isDefined( self.za_gambler_gun ) )
	{
		return;
	}
	gun = self.za_gambler_gun;
	before = self.za_gambler_before_gun;
	self.za_gambler_gun = undefined;
	self.za_gambler_before_gun = undefined;
	if ( !self hasWeapon( gun ) )
	{
		return;
	}
	wasHolding = self getCurrentWeapon() == gun;
	self takeWeapon( gun );
	if ( !restore || !wasHolding )
	{
		return;
	}
	if ( isDefined( before ) && before != "none" && self hasWeapon( before ) )
	{
		self switchToWeapon( before );
		return;
	}
	weps = self getWeaponsListPrimaries();
	if ( weps.size > 0 )
	{
		self switchToWeapon( weps[ 0 ] );
	}
}
