// SPDX-License-Identifier: AGPL-3.0-or-later
// Native offhands supply movement, direct impacts and timed blasts. Register
// only the additional chapter effects here, once per map and connection.
init()
{
	level.zhunt_gas_fx = loadFX( "weapon/grenade/fx_gas_nova_mp" );
	level.zhunt_flash_fx = loadFX( "explosions/flashbang" );
	level.zhunt_molotov_fx = loadFX( "weapon/grenade/fx_molotov_mp" );
	maps\mp\equipment\_wildfire::precache();
	maps\mp\equipment\_betty_projectile::precache();
	maps\mp\equipment\_codol_c4::precache();
	level.zhunt_effect = [];
	maps\mp\gametypes\_zhunt_devices::init();
	register( "decoy_mp monkeybomb_mp", "lure" );
	register( "trophy_mp trophysd_mp silver_trophy_mp trophybluing_mp trophydisco_mp", "trophy" );
	register( "scrambler_mp scrambler_reward_mp silver_scrambler_mp bluing_scrambler_mp navyblue_scrambler_mp", "jammer" );
	register( "bouncingbetty_mp bouncingbetty_silver_mp bouncingbetty_mooncake_mp bouncingbetty_pink_mp", "betty" );
	register( "claymore_mp claymoresilver_mp claymorebluing_mp claymorenavyblue_mp", "claymore" );
	register( "c4_mp c4bluing_mp c4bomber_mp c4bombermr18zhunt_mp", "charge" );
	register( "tabun_gas_mp tabun_gas_silver_mp tabun_gas_zhunt_mp tabun_gas_bluing_mp", "gas" );
	register( "flash_grenade_mp flashzombie_grenade_mp silver_flashgrenade_mp flash_grenade_zhunt_mp flash_grenade_bluing_mp flash_grenade_navyblue_mp", "flash" );
	register( "concussion_grenade_mp silver_concussion_grenade_mp pink_concussion_grenade_mp", "concussion" );
	register( "emp_grenade_mp emp_grenade_silver_mp emp_grenade_bluing_mp", "emp" );
	register( "flash_trap_mp concussion_betty_mp", "sensor" );
	register( "molotovcocktail_mp", "fire" );
	register( "molotovtdreward_mp", "wildfire" );
}

register( names, effect )
{
	foreach ( weapon in strTok( names, " " ) )
	{
		if ( !codol_isWeaponMounted( weapon ) ) continue;
		precacheItem( weapon );
		level.zhunt_effect[weapon] = effect;
	}
}

grant( items )
{
	equipment = [];
	for ( slot = 0; slot < 3; slot++ )
	{
		weapon = items[slot];
		equipment[slot] = "none";
		if ( !isDefined( weapon ) || weapon == "none" || weapon == "" || weapon == "specialty_null" ) continue;
		if ( !isSubStr( weapon, "_mp" ) && !codol_isWeaponMounted( weapon ) ) weapon += "_mp";
		if ( codol_isWeaponMounted( weapon ) && codol_weaponInventoryType( weapon ) == "offhand" )
			equipment[slot] = weapon;
	}
	self.zhunt.equipment = equipment;
	// Normalize the two profile encodings to a single capacity per weapon.
	// Button order is lethal, special, tactical. Special has no double flag.
	limits = [];
	foreach ( weapon in equipment )
	{
		if ( weapon == "none" ) continue;
		if ( !isDefined( limits[weapon] ) ) limits[weapon] = 0;
		limits[weapon]++;
	}
	if ( equipment[0] != "none" && isDefined( items[3] ) && items[3] == 2 && limits[equipment[0]] < 2 )
		limits[equipment[0]] = 2;
	if ( equipment[2] != "none" && isDefined( items[4] ) && items[4] == 2 && limits[equipment[2]] < 2 )
		limits[equipment[2]] = 2;
	self.zhunt.equipment_limits = limits;
	self fill( true );
	// The caller binds all three buttons through _zhunt_consumables::equip.
}

fill( fresh )
{
	counts = self.zhunt.equipment_limits;
	if ( !isDefined( counts ) ) return false;
	changed = false;
	foreach ( weapon in getArrayKeys( counts ) )
	{
		owned = self hasWeapon( weapon );
		before = 0;
		if ( owned ) before = self getWeaponAmmoClip( weapon );
		if ( !fresh && before >= counts[weapon] ) continue;
		if ( !owned )
		{
			if ( !codol_isWeaponMounted( weapon ) ) continue;
			self giveWeapon( weapon );
			if ( !self hasWeapon( weapon ) ) continue;
		}
		self setWeaponAmmoStock( weapon, 0 );
		self setWeaponAmmoClip( weapon, counts[weapon] );
		if ( self getWeaponAmmoClip( weapon ) > before ) changed = true;
	}
	return changed;
}

active()
{
	return !level.gameEnded && !level.zhunt_travelling && !level.zhunt_stage_finished;
}

targets()
{
	if ( !active() ) return [];
	return level.zhunt_enemies;
}

watchThrows()
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	self.codol_coop_c4 = [];
	self thread watchDetonator();
	self thread maps\mp\equipment\_codol_c4::cleanupOnDisconnect();
	for ( ;; )
	{
		self waittill( "grenade_fire", missile, weapon );
		if ( !isDefined( missile ) || !isDefined( level.zhunt_effect[weapon] ) ) continue;
		effect = level.zhunt_effect[weapon];
		if ( effect == "lure" || effect == "trophy" || effect == "jammer" )
			missile thread maps\mp\gametypes\_zhunt_devices::deploy( self, weapon, effect );
		else if ( effect == "wildfire" )
			level thread maps\mp\equipment\_wildfire::waitForImpact( missile, self, weapon, ::targets );
		else if ( effect == "charge" )
			self trackCharge( missile, weapon );
		else if ( effect == "betty" || effect == "claymore" || effect == "sensor" )
			missile thread placeMine( self, weapon, effect );
		else
			level thread impact( missile, self, weapon, effect );
	}
}

trackCharge( charge, weapon )
{
	if ( !self.codol_coop_c4.size )
		self thread maps\mp\equipment\_codol_c4::watchDoubleUse();
	charges = [];
	foreach ( placed in self.codol_coop_c4 )
		if ( isDefined( placed ) ) charges[charges.size] = placed;
	charge.codol_coop_c4_weapon = weapon;
	charges[charges.size] = charge;
	self.codol_coop_c4 = charges;
}

watchDetonator()
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	for ( ;; )
	{
		self waittill( "detonate", weapon );
		if ( isDefined( weapon ) && isDefined( level.zhunt_effect[weapon] ) && level.zhunt_effect[weapon] == "charge" )
			self maps\mp\equipment\_codol_c4::detonateCharges( weapon );
	}
}

impact( missile, owner, weapon, effect )
{
	level endon( "game_ended" );
	// The projectile is freed on the same frame as this notify.
	missile waittill( "explode", position );
	if ( !isDefined( position ) || !isDefined( owner ) || !active() ) return;
	if ( effect == "gas" || effect == "fire" )
	{
		if ( codol_isPointInWater( position ) ) return;
		// Use the existing PvE tuning until chapter-specific values are known.
		if ( effect == "gas" )
			area( owner, weapon, position, level.zhunt_gas_fx, 185, 96, 8, 13, "MOD_GAS" );
		else
			area( owner, weapon, position, level.zhunt_molotov_fx, 150, 72, 6, 25, "MOD_EXPLOSIVE" );
	}
	else
		stun( position, effect );
}

visible( target, position, radius )
{
	return isDefined( target ) && isAlive( target ) &&
		distanceSquared( target.origin, position ) <= radius * radius &&
		bulletTracePassed( position + ( 0, 0, 8 ), target.origin + ( 0, 0, 40 ), false, target );
}

area( owner, weapon, position, effect, radius, height, duration, damage, means )
{
	fx = spawnFX( effect, position );
	triggerFX( fx );
	for ( tick = 0; tick < duration && active() && isDefined( owner ); tick++ )
	{
		foreach ( target in targets() )
		{
			if ( !visible( target, position, radius ) || abs( target.origin[2] - position[2] ) > height ) continue;
			target doDamage( damage, position, owner, owner, 0, means, 0, weapon );
		}
		wait 1;
	}
	if ( isDefined( fx ) ) fx delete();
}

stun( position, effect, contact )
{
	duration = 2000;
	if ( effect == "flash" ) duration = 3000;
	foreach ( actor in targets() )
	{
		// A placed sensor already tested the triggering actor with damageConeTrace.
		if ( !isDefined( actor ) || !isAlive( actor ) || actor.zhunt_parts.size ) continue;
		if ( ( !isDefined( contact ) || actor != contact ) && !visible( actor, position, 512 ) ) continue;
		deadline = getTime() + duration;
		if ( !isDefined( actor.zhunt_flash_until ) || actor.zhunt_flash_until < deadline )
			actor.zhunt_flash_until = deadline;
		actor setFlashBanged( true );
		if ( !isDefined( actor.zhunt_flash_active ) ) actor thread clearFlash();
	}
}

clearFlash()
{
	self endon( "death" );
	self.zhunt_flash_active = true;
	// Chapter-one actors clear the flag at animation end. Also bound the
	// duration on actors whose flashed script only stops locomotion.
	while ( active() && getTime() < self.zhunt_flash_until ) wait 0.1;
	self setFlashBanged( false );
	self.zhunt_flash_active = undefined;
}

// Keep the original missile for directional explosions and sensors. Only
// Betty needs a movable model for the common launch and spin sequence.
placeMine( owner, weapon, effect )
{
	self endon( "death" );
	self waittill( "stationary" );
	if ( !active() || !isDefined( owner ) )
	{
		self delete();
		return;
	}
	mine = self;
	if ( effect == "betty" ) mine = self maps\mp\equipment\_betty_projectile::spawnMine();
	mine.owner = owner;
	mine.weaponName = weapon;
	mine.health = 100000;
	mine setCanDamage( true );
	mine thread mineDamage();
	mine thread watchMine( effect );
	if ( effect == "betty" ) self delete();
}

mineDamage()
{
	self endon( "death" );
	self endon( "mine_triggered" );
	self waittill( "damage", amount, attacker );
	self.zhunt_shot = true;
	if ( isDefined( attacker ) && isPlayer( attacker ) ) self.zhunt_shooter = attacker;
}

inRange( effect )
{
	forward = anglesToForward( ( 0, self.angles[1], 0 ) );
	foreach ( actor in targets() )
	{
		if ( !isDefined( actor ) || !isAlive( actor ) ) continue;
		delta = actor.origin - self.origin;
		if ( effect == "claymore" )
		{
			torso = delta + ( 0, 0, 32 );
			ahead = vectorDot( torso, forward );
			if ( lengthSquared( delta ) > 192 * 192 || ahead < 20 || ahead <= cos( 70 ) * length( torso ) ) continue;
		}
		else if ( effect == "betty" )
		{
			if ( abs( delta[2] ) > 20 || lengthSquared( ( delta[0], delta[1], 0 ) ) > 100 * 100 ) continue;
		}
		else if ( lengthSquared( delta ) > 128 * 128 ) continue;
		if ( actor damageConeTrace( self.origin + ( 0, 0, 4 ), self ) > 0 ) return actor;
	}
	return undefined;
}

watchMine( effect )
{
	self endon( "death" );
	armed = getTime();
	if ( effect == "betty" ) armed += 2000;
	while ( active() && isDefined( self.owner ) )
	{
		contact = undefined;
		if ( getTime() >= armed ) contact = self inRange( effect );
		if ( !isDefined( self.zhunt_shot ) && !isDefined( contact ) )
		{
			wait 0.05;
			continue;
		}
		self notify( "mine_triggered" );
		self setCanDamage( false );
		if ( !isDefined( self.zhunt_shot ) )
		{
			if ( effect == "betty" )
			{
				self playSound( "mine_betty_click" );
				wait 0.3;
				self maps\mp\equipment\_betty_projectile::jump();
			}
			else if ( effect == "claymore" )
			{
				self playSound( "claymore_activated" );
				wait 0.75;
			}
		}
		if ( !active() || !isDefined( self.owner ) ) break;
		attacker = self.owner;
		if ( isDefined( self.zhunt_shooter ) ) attacker = self.zhunt_shooter;
		if ( effect == "claymore" )
		{
			self detonate( attacker );
			return;
		}
		if ( effect == "betty" )
		{
			self maps\mp\equipment\_betty_projectile::blast( attacker );
			wait 0.2;
		}
		else
		{
			playFX( level.zhunt_flash_fx, self.origin );
			if ( self.weaponName == "flash_trap_mp" ) stun( self.origin, "flash", contact );
			else stun( self.origin, "concussion", contact );
		}
		break;
	}
	self delete();
}
