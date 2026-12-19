// Build 1649370 Zarena TANK/SUPPORT effects. Selection and action cooldowns
// belong to _zarena_skills; damage commit and true-death spawn belong to their
// existing callbacks. This module never writes player health to apply damage.

init()
{
	if ( isDefined( level.zarena_team_skills_running ) && level.zarena_team_skills_running )
		return;

	// Local tuning candidates, not retail data. All radii are engine units,
	// timestamps are ms and periodic health values are HP per regen tick.
	cfg = spawnStruct();
	cfg.armor_reward = 15;
	cfg.armor_cap = 100;
	cfg.assist_ms = 5000;
	cfg.melee_scale = 1.25;
	cfg.aura_radius = 180;
	cfg.aura_damage = 8;
	cfg.aura_tick = 1.0;
	cfg.priority_square_scale = 0.36;
	cfg.tactical_ms = 12000;
	cfg.special_damage_scale = 0.75;
	cfg.absorb_radius = 600;
	cfg.absorb_ms = 15000; // Requested duration, not a tuning candidate.
	cfg.support_radius = 400;
	cfg.kill_heal = 15;
	cfg.ally_damage_scale = 1.15;
	cfg.enemy_damage_scale = 0.85;
	cfg.move_scale = 1.10;
	cfg.jump_scale = 1.15;
	cfg.jump_base = int( getDvarFloat( "jump_height" ) + 0.5 );
	if ( cfg.jump_base <= 0 )
		cfg.jump_base = 39;
	cfg.regen_delay_ms = 3500;
	cfg.regen_hp = 15;

	level.zarena_team_skills_cfg = cfg;
	level.zarena_team_skills_running = true;
	level thread aura_think();
}

stop()
{
	if ( !isDefined( level.zarena_team_skills_running ) || !level.zarena_team_skills_running )
		return;
	level.zarena_team_skills_running = false;
	level notify( "zarena_team_skills_stop" );
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
		players[ i ] player_inactive();
}

running()
{
	return isDefined( level.zarena_team_skills_running ) && level.zarena_team_skills_running &&
	       ( !isDefined( level.gameEnded ) || !level.gameEnded );
}

usable( player )
{
	return running() && isDefined( player ) && maps\mp\gametypes\_zarena_skills::active_player( player ) &&
	       player.sessionteam == "allies" && player.sessionstate == "playing" &&
	       ( !isDefined( player.zarena_spawn_in_progress ) || !player.zarena_spawn_in_progress );
}

// Start once per connection. Query perks each tick so bag changes also take
// effect while staying alive. No per-effect threads outlive the player.
player_watch()
{
	self endon( "disconnect" );
	if ( !isDefined( level.zarena_team_skills_cfg ) )
		return;
	if ( isDefined( self.zarena_team_watching ) )
		return;
	self.zarena_team_watching = true;

	while ( running() )
	{
		wait( 0.1 );
		if ( !running() )
			break;
		if ( !usable( self ) )
			self player_inactive();
		else
		{
			self ensure_life();
			self maps\mp\gametypes\_zarena_skill_fx::update( true );
			self update_mobility( self maps\mp\gametypes\_zarena_skills::has( 104 ) );
			self update_recoil( self maps\mp\gametypes\_zarena_skills::has( 203 ) );
			self replenish_tactical();
			self maps\mp\gametypes\_zarena_area_skills::replenish_grenade();
			if ( !self maps\mp\gametypes\_zarena_skills::has( 7 ) )
				self.zarena_team_absorb_until = undefined;
		}
		wait( 0.1 );
	}
}

// Also call at the actual down/death transitions. Without that call polling
// can miss a very fast skill revive of a tank that went down between ticks.
player_inactive()
{
	self maps\mp\gametypes\_zarena_skill_fx::update( false );
	self.zarena_team_absorb_until = undefined;
	self.zarena_team_next_tactical = undefined;
	self.zarena_team_assist_life = undefined;
	self.zarena_team_rewarded = undefined;
	self update_mobility( false );
	self update_recoil( false );
	self.zarena_rampage_grenade_at = undefined;
}

update_recoil( enabled )
{
	if ( enabled && !isDefined( self.zarena_recoil_active ) )
	{
		self player_recoilScaleOn( 80 );
		self.zarena_recoil_active = true;
	}
	else if ( !enabled && isDefined( self.zarena_recoil_active ) )
	{
		self player_recoilScaleOff();
		self.zarena_recoil_active = undefined;
	}
}

// Called when a player leaves, dies, goes down or changes the backpack. This is
// deliberately idempotent; callers may issue it on several native transitions.
on_life_end()
{
	self player_inactive();
}

ensure_life()
{
	if ( !isDefined( self.zarena_team_assist_life ) )
		self.zarena_team_assist_life = spawnStruct();
}

on_spawn()
{
	self.zarena_team_assist_life = spawnStruct();
	self.zarena_team_absorb_until = undefined;
	self.zarena_team_next_tactical = undefined;
	self.zarena_team_rewarded = undefined;
}

update_mobility( enabled )
{
	if ( enabled == isDefined( self.zarena_team_mobile ) )
		return;
	cfg = level.zarena_team_skills_cfg;
	if ( enabled )
	{
		self setMoveSpeedScale( cfg.move_scale );
		self setJumpHeight( int( cfg.jump_base * cfg.jump_scale + 0.5 ) );
		self.zarena_team_mobile = true;
	}
	else if ( isDefined( self.zarena_team_mobile ) )
	{
		self.zarena_team_mobile = undefined;
		self setMoveSpeedScale( 1.0 );
		self setJumpHeight( cfg.jump_base );
	}
}

// Only refill the native tactical slot, and only if the player still owns
// its weapon. An empty slot is not an equipment grant.
replenish_tactical()
{
	if ( !self maps\mp\gametypes\_zarena_skills::has( 5 ) )
	{
		self.zarena_team_next_tactical = undefined;
		return;
	}
	cfg = level.zarena_team_skills_cfg;
	now = getTime();
	if ( !isDefined( self.zarena_team_next_tactical ) )
		self.zarena_team_next_tactical = now + cfg.tactical_ms;
	if ( now < self.zarena_team_next_tactical )
		return;
	self.zarena_team_next_tactical = now + cfg.tactical_ms;

	weapon = self getOffhandEquipment( 1 );
	if ( weapon != "none" && self hasWeapon( weapon ) )
	{
		clip = self getWeaponAmmoClip( weapon );
		if ( clip < weaponClipSize( weapon ) )
		{
			self setWeaponAmmoClip( weapon, clip + 1 );
			self maps\mp\gametypes\_zarena_skill_fx::proc( 5, self.origin );
		}
	}
}

arena_enemy( enemy )
{
	return isDefined( enemy ) && !isPlayer( enemy ) && isDefined( enemy.is_zombie ) && enemy.is_zombie;
}

special_enemy( enemy )
{
	if ( isDefined( enemy.zarena_is_elite ) && enemy.zarena_is_elite )
		return true;
	if ( !isDefined( enemy.zarena_species ) )
		return isDefined( enemy.zarena_wraith ) && enemy.zarena_wraith;
	species = enemy.zarena_species;
	return species == "dog" || species == "heavy" || species == "crab" || species == "suicide" ||
	       species == "bugger" || species == "cannon" || species == "wraith";
}

near( point, source, radius )
{
	return distanceSquared( point, source ) <= radius * radius;
}

// At most one bonus per kind: two nearby supports do not multiply the same
// effect. 102 is for teammates other than the aura holder; 103 is centered
// on the enemy, not the ally who happened to take the hit.
nearby_support( point, skill, exclude )
{
	cfg = level.zarena_team_skills_cfg;
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( !usable( player ) || ( isDefined( exclude ) && player == exclude ) )
			continue;
		if ( player maps\mp\gametypes\_zarena_skills::has( skill ) && near( point, player.origin, cfg.support_radius ) )
			return true;
	}
	return false;
}

outgoing_damage( victim, damage, means )
{
	if ( damage <= 0 || !usable( self ) || !arena_enemy( victim ) )
		return damage;
	cfg = level.zarena_team_skills_cfg;
	scale = 1.0;
	if ( means == "MOD_MELEE" && self maps\mp\gametypes\_zarena_skills::has( 2 ) )
		scale *= cfg.melee_scale;
	if ( nearby_support( self.origin, 102, self ) )
		scale *= cfg.ally_damage_scale;
	return scaled_damage( damage, scale );
}

incoming_damage( attacker, damage, means )
{
	if ( damage <= 0 || !usable( self ) || !arena_enemy( attacker ) )
		return damage;
	cfg = level.zarena_team_skills_cfg;
	scale = 1.0;
	if ( self maps\mp\gametypes\_zarena_skills::has( 6 ) && special_enemy( attacker ) )
	{
		scale *= cfg.special_damage_scale;
		self maps\mp\gametypes\_zarena_skill_fx::proc( 6, self.origin );
	}
	if ( nearby_support( attacker.origin, 103, undefined ) )
		scale *= cfg.enemy_damage_scale;
	return scaled_damage( damage, scale );
}

scaled_damage( damage, scale )
{
	// Exact identity for unaffected hits, without a float round trip.
	if ( scale == 1.0 )
		return damage;
	adjusted = int( damage * scale + 0.5 );
	if ( adjusted < 1 )
		return 1;
	return adjusted;
}

// The caller owns attacker eligibility and chooses the final recipient once.
// No recursion, armor or damage side effects here.
absorber()
{
	if ( !usable( self ) )
		return undefined;
	cfg = level.zarena_team_skills_cfg;
	now = getTime();
	players = getPlayers();
	best = undefined;
	best_dist = cfg.absorb_radius * cfg.absorb_radius;
	for ( i = 0; i < players.size; i++ )
	{
		tank = players[ i ];
		if ( tank == self || !usable( tank ) || !isDefined( tank.zarena_team_absorb_until ) ||
		     now >= tank.zarena_team_absorb_until || !tank maps\mp\gametypes\_zarena_skills::has( 7 ) )
			continue;
		dist = distanceSquared( tank.origin, self.origin );
		if ( dist > best_dist )
			continue;
		if ( isDefined( best ) && dist == best_dist && tank getEntityNumber() > best getEntityNumber() )
			continue;
		best = tank;
		best_dist = dist;
	}
	return best;
}

priority_distance( player, dist )
{
	if ( usable( player ) && player maps\mp\gametypes\_zarena_skills::has( 4 ) )
		return dist * level.zarena_team_skills_cfg.priority_square_scale;
	return dist;
}

regen_delay()
{
	if ( usable( self ) && self maps\mp\gametypes\_zarena_skills::has( 105 ) )
		return level.zarena_team_skills_cfg.regen_delay_ms;
	return 5000;
}

regen_amount()
{
	if ( usable( self ) && self maps\mp\gametypes\_zarena_skills::has( 105 ) )
		return level.zarena_team_skills_cfg.regen_hp;
	return 10;
}

instant_revive()
{
	return usable( self ) && self maps\mp\gametypes\_zarena_skills::has( 106 );
}

// Called only for accepted positive enemy hits, before lethal dispatch. The
// slot key bounds storage; a lifetime token invalidates old contributions.
record_enemy_hit( victim, damage )
{
	if ( damage <= 0 || !usable( self ) || !arena_enemy( victim ) ||
	     !self maps\mp\gametypes\_zarena_skills::has( 1 ) )
		return;
	if ( !isDefined( victim.zarena_team_assists ) )
		victim.zarena_team_assists = [];
	if ( !isDefined( self.zarena_team_assist_life ) )
		self.zarena_team_assist_life = spawnStruct();
	mark = spawnStruct();
	mark.life = self.zarena_team_assist_life;
	mark.time = getTime();
	victim.zarena_team_assists[ self getEntityNumber() ] = mark;
}

// Called once per actor death. A support kill heals the holder and nearby allies.
on_kill( victim )
{
	if ( !running() || !arena_enemy( victim ) || isDefined( victim.zarena_team_rewarded ) )
		return;
	victim.zarena_team_rewarded = true;
	cfg = level.zarena_team_skills_cfg;
	if ( usable( self ) )
		self reward_armor();

	players = getPlayers();
	if ( usable( self ) && self maps\mp\gametypes\_zarena_skills::has( 101 ) )
	{
		foreach ( ally in players )
		{
			if ( usable( ally ) && near( self.origin, ally.origin, cfg.support_radius ) )
			{
				before = ally.health;
				ally heal( cfg.kill_heal );
				if ( ally.health > before )
					ally maps\mp\gametypes\_zarena_skill_fx::proc( 101, ally.origin );
			}
		}
	}

	if ( !isDefined( victim.zarena_team_assists ) )
		return;

	now = getTime();
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( player == self || !usable( player ) )
			continue;
		mark = victim.zarena_team_assists[ player getEntityNumber() ];
		if ( isDefined( mark ) && isDefined( player.zarena_team_assist_life ) &&
		     mark.life == player.zarena_team_assist_life && now - mark.time <= cfg.assist_ms )
			player reward_armor();
	}
	victim.zarena_team_assists = undefined;
}

reward_armor()
{
	if ( !self maps\mp\gametypes\_zarena_skills::has( 1 ) )
		return;
	cfg = level.zarena_team_skills_cfg;
	armor = self codol_getarmor();
	if ( armor >= cfg.armor_cap )
		return;
	armor += cfg.armor_reward;
	if ( armor > cfg.armor_cap )
		armor = cfg.armor_cap;
	self codol_setarmor( armor );
	self maps\mp\gametypes\_zarena_skill_fx::proc( 1, self.origin );
}

heal( amount )
{
	if ( self.health <= 0 || self.health >= self.maxhealth )
		return;
	self.health += amount;
	if ( self.health > self.maxhealth )
		self.health = self.maxhealth;
}

aura_think()
{
	level endon( "zarena_team_skills_stop" );
	level endon( "zarena_end_game" );
	cfg = level.zarena_team_skills_cfg;
	while ( running() )
	{
		wait( cfg.aura_tick );
		if ( !running() || !isDefined( level.zarena_enemies ) )
			continue;
		players = getPlayers();
		for ( i = 0; i < players.size; i++ )
		{
			tank = players[ i ];
			if ( usable( tank ) && tank maps\mp\gametypes\_zarena_skills::has( 3 ) )
				tank damage_aura( cfg );
		}
	}
}

damage_aura( cfg )
{
	enemies = level.zarena_enemies;
	for ( i = 0; i < enemies.size; i++ )
	{
		enemy = enemies[ i ];
		if ( !arena_enemy( enemy ) || !isDefined( enemy.health ) || enemy.health <= 0 ||
		     !near( self.origin, enemy.origin, cfg.aura_radius ) )
			continue;
		maps\mp\gametypes\_zarena_area_skills::proc_damage( enemy, self, cfg.aura_damage );
	}
}

activate( id )
{
	if ( ( id != 7 && id != 107 ) || !usable( self ) || !self maps\mp\gametypes\_zarena_skills::has( id ) )
		return false;
	if ( id == 7 )
	{
		now = getTime();
		if ( isDefined( self.zarena_team_absorb_until ) && now < self.zarena_team_absorb_until )
			return false;
		self.zarena_team_absorb_until = now + level.zarena_team_skills_cfg.absorb_ms;
		self maps\mp\gametypes\_zarena_skill_fx::update( true );
		return true;
	}
	return self revive_team();
}

revive_team()
{
	players = getPlayers();
	changed = false;
	for ( i = 0; i < players.size; i++ )
	{
		ally = players[ i ];
		if ( !isDefined( ally ) || !isPlayer( ally ) || ally.sessionteam != self.sessionteam )
			continue;
		if ( !isAlive( ally ) )
		{
			ally.zarena_skill_revive_fx = true;
			if ( ally maps\mp\gametypes\_zarena::za_revive_dead() )
			{
				changed = true;
			}
			else
				ally.zarena_skill_revive_fx = undefined;
		}
		else if ( ally maps\mp\gametypes\_zarena_laststand::revive_from_skill( self ) )
		{
			ally maps\mp\gametypes\_zarena_skill_fx::proc( 107, ally.origin );
			changed = true;
		}
		else if ( usable( ally ) && ally.health > 0 && ally.health < ally.maxhealth )
		{
			ally heal( ally.maxhealth - ally.health );
			ally maps\mp\gametypes\_zarena_skill_fx::proc( 107, ally.origin );
			changed = true;
		}
	}
	return changed;
}
