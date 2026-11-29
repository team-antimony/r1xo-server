// Backpack tactical throwables in Zombies. The engine supplies the projectile,
// detonation and client explosion event. The ZM actor effects live here because
// multiplayer's player-only flash/gas equipment scripts are not initialized.

#include maps\mp\gametypes\_zombiemode_utility;

init()
{
	flash = [];
	flash[ 0 ] = "flash_grenade_mp";
	flash[ 1 ] = "flashzombie_grenade_mp";
	flash[ 2 ] = "silver_flashgrenade_mp";
	flash[ 3 ] = "flash_grenade_zhunt_mp";
	flash[ 4 ] = "flash_grenade_bluing_mp";
	flash[ 5 ] = "flash_grenade_koa_mk3_mp";
	flash[ 6 ] = "flash_grenade_navyblue_mp";
	for ( i = 0; i < flash.size; i++ )
		maps\mp\gametypes\_zombiemode_equipment::register_equipment( flash[ i ], ::flash_fired );

	concussion = [];
	concussion[ 0 ] = "concussion_grenade_mp";
	concussion[ 1 ] = "silver_concussion_grenade_mp";
	concussion[ 2 ] = "pink_concussion_grenade_mp";
	for ( i = 0; i < concussion.size; i++ )
		maps\mp\gametypes\_zombiemode_equipment::register_equipment( concussion[ i ], ::concussion_fired );

	// ZM's zombies are robotic; the MP EMP only jams player equipment/radar.
	emp = [];
	emp[ 0 ] = "emp_grenade_mp";
	emp[ 1 ] = "emp_grenade_silver_mp";
	emp[ 2 ] = "emp_grenade_bluing_mp";
	for ( i = 0; i < emp.size; i++ )
		maps\mp\gametypes\_zombiemode_equipment::register_equipment( emp[ i ], ::emp_fired );

	gas = [];
	gas[ 0 ] = "tabun_gas_mp";
	gas[ 1 ] = "tabun_gas_silver_mp";
	gas[ 2 ] = "tabun_gas_zhunt_mp";
	gas[ 3 ] = "tabun_gas_bluing_mp";
	for ( i = 0; i < gas.size; i++ )
		maps\mp\gametypes\_zombiemode_equipment::register_equipment( gas[ i ], ::gas_fired );
	// Survival's poison FX is absent from the ZM client bank. The MP Nova
	// gas cloud is mounted here and marks the damaging area visibly.
	level.zombie_gas_fx = loadfx( "weapon/grenade/fx_gas_nova_mp" );
	level.zombie_molotov_fx = loadfx( "weapon/grenade/fx_molotov_mp" );
	maps\mp\gametypes\_zombiemode_equipment::register_equipment( "molotovcocktail_mp", ::molotov_fired );
	maps\mp\gametypes\_zombiemode_equipment::register_equipment( "molotovtdreward_mp", ::molotov_fired );

	maps\mp\gametypes\_zombiemode_equipment::register_equipment( "decoy_mp", ::decoy_fired );
	level.zombie_flash_trap_fx = loadfx( "explosions/flashbang" );
	maps\mp\gametypes\_zombiemode_equipment::register_equipment( "flash_trap_mp", ::flash_trap_fired );
}

flash_fired( player, weapon )
{
	self waittill( "explode", position );
	if ( isDefined( position ) )
	{
		codolprintln( "CoDOL zm tactical: " + weapon + " at " + position );
		stun_zombies( position, 512, 3000 );
	}
}

concussion_fired( player, weapon )
{
	self waittill( "explode", position );
	if ( isDefined( position ) )
	{
		codolprintln( "CoDOL zm tactical: " + weapon + " at " + position );
		stun_zombies( position, 512, 2000 );
	}
}

emp_fired( player, weapon )
{
	self waittill( "explode", position );
	if ( isDefined( position ) )
	{
		codolprintln( "CoDOL zm tactical: " + weapon + " at " + position );
		stun_zombies( position, 512, 2000 );
	}
}

stun_zombies( position, radius, duration )
{
	for ( i = 0; i < level.zombies.size; i++ )
	{
		zombie = level.zombies[ i ];
		if ( !isDefined( zombie ) || !isAlive( zombie ) || is_true( zombie.zm_spawning ) ||
		     distanceSquared( zombie.origin, position ) > radius * radius ||
		     !bulletTracePassed( position + ( 0, 0, 8 ), zombie.origin + ( 0, 0, 40 ), false, zombie ) )
			continue;
		until = getTime() + duration;
		if ( !isDefined( zombie.zm_tactical_stun_until ) || zombie.zm_tactical_stun_until < until )
			zombie.zm_tactical_stun_until = until;
		zombie setFlashBanged( true );
		if ( !is_true( zombie.zm_tactical_stun_active ) )
		{
			zombie.zm_tactical_stun_active = true;
			zombie thread finish_stun();
		}
	}
}

finish_stun()
{
	self endon( "death" );
	self endon( "zombie_delete" );
	while ( getTime() < self.zm_tactical_stun_until )
		wait( 0.1 );
	self setFlashBanged( false );
	self.zm_tactical_stun_active = false;
}

gas_fired( player, weapon )
{
	self waittill( "explode", position );
	if ( !isDefined( position ) || codol_isPointInWater( position ) )
		return;
	codolprintln( "CoDOL zm tactical: " + weapon + " at " + position );
	fx = spawnFx( level.zombie_gas_fx, position );
	triggerFx( fx );
	for ( tick = 0; tick < 8; tick++ )
	{
		if ( !isDefined( player ) )
			break;
		for ( i = 0; i < level.zombies.size; i++ )
		{
			zombie = level.zombies[ i ];
			if ( !isDefined( zombie ) || !isAlive( zombie ) ||
			     abs( zombie.origin[ 2 ] - position[ 2 ] ) > 96 ||
			     distanceSquared( zombie.origin, position ) > 185 * 185 ||
			     !bulletTracePassed( position + ( 0, 0, 8 ), zombie.origin + ( 0, 0, 40 ), false, zombie ) )
				continue;
			zombie doDamage( 13, zombie.origin, player, player, 0, "MOD_GAS", 0, weapon );
		}
		wait( 1 );
	}
	if ( isDefined( fx ) )
		fx delete();
}

molotov_fired( player, weapon )
{
	self waittill( "explode", position );
	if ( !isDefined( position ) || codol_isPointInWater( position ) )
		return;
	codolprintln( "CoDOL zm tactical: " + weapon + " at " + position );
	fx = spawnFx( level.zombie_molotov_fx, position );
	triggerFx( fx );
	for ( tick = 0; tick < 6; tick++ )
	{
		if ( !isDefined( player ) )
			break;
		for ( i = 0; i < level.zombies.size; i++ )
		{
			zombie = level.zombies[ i ];
			if ( !isDefined( zombie ) || !isAlive( zombie ) ||
			     abs( zombie.origin[ 2 ] - position[ 2 ] ) > 72 ||
			     distanceSquared( zombie.origin, position ) > 150 * 150 ||
			     !bulletTracePassed( position + ( 0, 0, 8 ), zombie.origin + ( 0, 0, 40 ), false, zombie ) )
				continue;
			zombie doDamage( 25, zombie.origin, player, player, 0, "MOD_EXPLOSIVE", 0, weapon );
		}
		wait( 1 );
	}
	if ( isDefined( fx ) )
		fx delete();
}

decoy_fired( player, weapon )
{
	self maps\mp\gametypes\_zombiemode_poi::create_zombie_point_of_interest( 1536, 12, 10000 );
	self.attract_to_origin = true;
	codolprintln( "CoDOL zm tactical: " + weapon + " deployed" );
	self waittill( "explode", position );
	codolprintln( "CoDOL zm tactical: " + weapon + " at " + position );
	self maps\mp\gametypes\_zombiemode_poi::deactivate_zombie_point_of_interest();
}

flash_trap_fired( player, weapon )
{
	// Keep the placed missile as the visible sensor and make a nearby zombie
	// trigger a single flash in ZM.
	level thread watch_flash_trap( self );
}

watch_flash_trap( grenade )
{
	origin = grenade.origin;
	grenade thread mark_flash_trap_stationary();
	for ( tick = 0; tick < 40; tick++ )
	{
		if ( !isDefined( grenade ) )
			return;
		origin = grenade.origin;
		if ( is_true( grenade.zm_flash_trap_stationary ) )
			break;
		wait( 0.1 );
	}
	for ( tick = 0; tick < 300; tick++ )
	{
		if ( !isDefined( grenade ) )
			return;
		for ( i = 0; i < level.zombies.size; i++ )
		{
			zombie = level.zombies[ i ];
			if ( !isDefined( zombie ) || !isAlive( zombie ) ||
			     abs( zombie.origin[ 2 ] - origin[ 2 ] ) > 100 ||
			     distanceSquared( zombie.origin, origin ) > 128 * 128 )
				continue;
			playFx( level.zombie_flash_trap_fx, origin );
			codolprintln( "CoDOL zm tactical: flash_trap_mp triggered at " + origin );
			stun_zombies( origin, 512, 3000 );
			grenade delete();
			return;
		}
		wait( 0.1 );
	}
	if ( isDefined( grenade ) )
		grenade delete();
}

mark_flash_trap_stationary()
{
	self endon( "death" );
	self waittill( "stationary" );
	self.zm_flash_trap_stationary = true;
}
