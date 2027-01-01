// Modified for r1xo-server (2026-12-31): align _scrambler::init / deploy(owner, weapon) arity and drop optional _pulse_radar init.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.survival_equipment = [];
	if ( maps\mp\equipment\_wildfire::precacheMolotov() )
		level.survival_equipment["molotovcocktail_mp"] = maps\mp\equipment\_wildfire::survivalThrow;
	if ( maps\mp\equipment\_wildfire::precache() )
		level.survival_equipment["molotovtdreward_mp"] = maps\mp\equipment\_wildfire::survivalThrow;
	if ( registerWeapons( "scrambler_mp", ::deployScrambler ) )
		maps\mp\equipment\_scrambler::init();
	blackHat = strTok( "pda_hack_mp pda_hack_silver_mp pda_hack_pink_mp", " " );
	foreach ( weapon in blackHat )
		if ( codol_isWeaponMounted( weapon ) )
			precacheItem( weapon );
	precacheString( &"WEAPON_PDA_HACK" );
	precacheString( &"SPLASHES_PDA_HACK" );
	if ( registerWeapons( "bouncingbetty bouncingbetty_mp bouncingbetty_mooncake_mp bouncingbetty_pink_mp bouncingbetty_silver_mp concussion_betty_mp", ::deployMine ) )
		maps\mp\equipment\_betty_projectile::precache();
	if ( registerWeapons( "claymore claymore_mp claymoresilver_mp claymorebluing_mp claymorenavyblue_mp", ::deployMine ) )
		precacheString( &"WEAPON_CLAYMORE_PICKUP" );
	standardTrophy = registerWeapons( "trophy_mp trophysd_mp", ::deployTrophy );
	silverTrophy = registerWeapons( "silver_trophy_mp", ::deployTrophy );
	bluingTrophy = registerWeapons( "trophybluing_mp", ::deployTrophy );
	discoTrophy = registerWeapons( "trophydisco_mp", ::deployTrophy );
	if ( standardTrophy )
		precacheModel( "mp_trophy_system" );
	if ( silverTrophy )
		precacheModel( "mp_trophy_system_silver" );
	if ( bluingTrophy )
		precacheModel( "mp_trophy_system_bluing" );
	if ( discoTrophy )
		precacheModel( "mp_trophydisco_system" );
	if ( standardTrophy || silverTrophy || bluingTrophy || discoTrophy )
	{
		level.survival_trophy_flash = loadFX( "code/trophy_flash" );
		level.survival_trophy_explosion = loadFX( "code/trophy_explosion" );
	}
	if ( registerWeapons( "tabun_gas_mp tabun_gas_silver_mp tabun_gas_zhunt_mp tabun_gas_bluing_mp", ::waitForGas ) )
	{
		level.survival_gas_fx = loadFX( "weapon/grenade/fx_gas_poison_mp" );
		level.survival_gas_duration = maps\mp\equipment\_tabun::setting( "scr_tabunGasDuration", 8 );
		level.survival_gas_radius = maps\mp\equipment\_tabun::setting( "scr_tabun_effect_radius", 185 );
		level.survival_gas_damage = maps\mp\equipment\_tabun::setting( "scr_poisonDamage", 13 );
	}
	registerWeapons( "flash_grenade_mp flash_grenade_bluing_mp flash_grenade_navyblue_mp flash_grenade_zhunt_mp flashzombie_grenade_mp silver_flashgrenade_mp concussion_grenade_mp pink_concussion_grenade_mp silver_concussion_grenade_mp", ::waitForStun );
	if ( registerWeapons( "flash_trap_mp", ::deployFlashTrap ) )
		level.survival_flash_trap_fx = loadFX( "explosions/flashbang" );
	level.survival_pve_chain_fx = loadFX( "weapon/tesla/fx_tesla_death" );
	// Optional _pulse_radar deferred.
}

isPveChainHit( attacker, weapon, mod )
{
	if ( !isDefined( attacker ) || !isPlayer( attacker ) || !isDefined( weapon ) || weapon == "none" )
		return false;
	base = codol_getWeaponBaseName( weapon );
	if ( !isDefined( level.codolPveChainTraits ) )
		level.codolPveChainTraits = [];
	if ( !isDefined( level.codolPveChainTraits[ base ] ) )
	{
		matched = ( base == "famasss_mp" || base == "famassscny_mp" ||
		            base == "acrrekcol_mp" || base == "veprrekcol_mp" || base == "warhammer_mp" );
		if ( !matched )
		{
			for ( column = 58; column <= 66; column++ )
			{
				if ( tableLookup( "mp/coweapitemswea.csv", 0, base, column ) == "special_pvechain" )
				{
					matched = true;
					break;
				}
			}
		}
		level.codolPveChainTraits[ base ] = matched;
	}
	if ( !level.codolPveChainTraits[ base ] )
		return false;
	if ( mod == "MOD_RIFLE_BULLET" || mod == "MOD_PISTOL_BULLET" || mod == "MOD_HEAD_SHOT" )
		return true;
	if ( mod == "MOD_MELEE" && weaponType( weapon ) == "melee" )
		return true;
	return false;
}

tryPveChain( attacker, weapon, amount, origin, sourceNumber )
{
	if ( !isDefined( attacker ) || !isPlayer( attacker ) || !isAlive( attacker ) ||
	     level.gameEnded || amount <= 0 || !isDefined( level.survival_live ) )
		return;
	if ( randomInt( 100 ) >= 20 )
		return;
	damage = int( amount * 0.5 );
	if ( damage < 1 ) damage = 1;
	if ( damage > 250 ) damage = 250;
	used = [];
	used[ 0 ] = sourceNumber;
	from = origin;
	for ( hop = 0; hop < 3; hop++ )
	{
		best = undefined;
		bestDistSq = 240 * 240;
		foreach ( candidate in level.survival_live )
		{
			if ( !isDefined( candidate ) || !isAlive( candidate ) )
				continue;
			num = candidate getEntityNumber();
			seen = false;
			for ( j = 0; j < used.size; j++ )
				if ( used[ j ] == num ) { seen = true; break; }
			if ( seen )
				continue;
			pos = candidate.origin + ( 0, 0, 40 );
			d = distanceSquared( from, pos );
			if ( d > bestDistSq || !bulletTracePassed( from, pos, false, undefined ) )
				continue;
			best = candidate;
			bestDistSq = d;
		}
		if ( !isDefined( best ) )
			break;
		used[ used.size ] = best getEntityNumber();
		to = best.origin + ( 0, 0, 40 );
		if ( isDefined( level.survival_pve_chain_fx ) )
			playFX( level.survival_pve_chain_fx, to );
		best doDamage( damage, from, attacker, attacker, 0, "MOD_PROJECTILE", 0, weapon );
		from = to;
	}
}

registerWeapons( names, callback )
{
	found = false;
	foreach ( weapon in strTok( names, " " ) )
	{
		if ( !codol_isWeaponMounted( weapon ) )
			continue;
		precacheItem( weapon );
		level.survival_equipment[weapon] = callback;
		found = true;
	}
	return found;
}

watchThrows()
{
	self endon( "disconnect" );
	if ( !isPlayer( self ) )
		self endon( "death" );
	level endon( "game_ended" );
	if ( isPlayer( self ) )
		self thread watchBlackHat();
	for ( ;; )
	{
		self waittill( "grenade_fire", missile, weapon );
		if ( isDefined( missile ) )
		{
			if ( isDefined( level.survival_equipment[weapon] ) )
				missile thread [[level.survival_equipment[weapon]]]( self, weapon );
			else
			{
				info = codol_getEquipmentInfo( weapon );
				if ( isDefined( info ) && ( info["family"] == "claymore_mp" || info["family"] == "bouncingbetty_mp" ) )
					missile thread deployMine( self, weapon );
			}
		}
	}
}

deployScrambler( owner, weapon )
{
	self maps\mp\equipment\_scrambler::deploy( owner, weapon );
}

watchBlackHat()
{
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill( "grenade_pullback", weapon );
		if ( self codol_blackHat() == weapon )
			self holdBlackHat( weapon );
		if ( level.gameEnded )
			return;
	}
}

holdBlackHat( weapon )
{
	previous = undefined;
	hud = undefined;
	start = 0;
	while ( !level.gameEnded && self maps\mp\gametypes\_survival_laststand::standing() &&
		self codol_blackHat() == weapon )
	{
		target = self findBlackHatTarget();
		if ( isDefined( target ) )
		{
			duration = 1200;
			if ( target.survival_type == "chopper" )
				duration = 2500;
			else if ( target.survival_type != "scrambler" )
				duration = 3500;
			if ( !isDefined( previous ) || previous != target )
			{
				maps\mp\gametypes\_survival_laststand::destroyReviveProgress( hud );
				hud = self maps\mp\gametypes\_survival_laststand::createReviveProgress( duration, false, &"WEAPON_PDA_HACK" );
				start = getTime();
			}
			else if ( getTime() - start >= duration && self codol_blackHat( 1 ) == weapon )
			{
				if ( target.survival_type == "scrambler" )
					target.survival_plus_electronics_until = getTime() + 10000;
				else
					target doDamage( 350, target.origin, self, self, 0, "MOD_EXPLOSIVE", 0, weapon );
				self iPrintLnBold( &"SPLASHES_PDA_HACK" );
				break;
			}
		}
		else if ( isDefined( hud ) )
		{
			maps\mp\gametypes\_survival_laststand::destroyReviveProgress( hud );
			hud = undefined;
		}
		previous = target;
		wait 0.05;
	}
	maps\mp\gametypes\_survival_laststand::destroyReviveProgress( hud );
}

findBlackHatTarget()
{
	eye = self getEye();
	forward = anglesToForward( self getPlayerAngles() );
	best = undefined;
	bestScore = 0.99;
	targets = [];
	foreach ( heli in level.helis )
		targets[targets.size] = heli;
	if ( level.coop_survival_plus )
		foreach ( actor in level.survival_live )
			if ( isDefined( actor ) && isDefined( actor.survival_plus_jammer ) )
				targets[targets.size] = actor;
	foreach ( target in targets )
	{
		if ( !isDefined( target ) || target.health <= 0 )
			continue;
		point = target.origin;
		range = 4500;
		if ( target.survival_type == "scrambler" )
		{
			if ( !isDefined( target.survival_plus_jammer ) ||
				( isDefined( target.survival_plus_electronics_until ) && target.survival_plus_electronics_until > getTime() ) )
				continue;
			point = target.survival_plus_jammer.origin;
			range = 900;
		}
		if ( distanceSquared( eye, point ) > range * range )
			continue;
		score = vectorDot( vectorNormalize( point - eye ), forward );
		if ( score <= bestScore )
			continue;
		trace = bulletTrace( eye, point, false, self );
		if ( trace["fraction"] < 1 && ( !isDefined( trace["entity"] ) || trace["entity"] != target ) )
			continue;
		best = target;
		bestScore = score;
	}
	return best;
}

deployTrophy( owner, weapon )
{
	self endon( "death" );
	level endon( "game_ended" );
	self waittill( "stationary" );
	if ( !isDefined( owner ) || level.gameEnded )
	{
		self delete();
		return;
	}

	model = "mp_trophy_system";
	charges = 2;
	if ( weapon == "trophydisco_mp" )
	{
		model = "mp_trophydisco_system";
		charges = 3;
	}
	else if ( weapon == "silver_trophy_mp" )
		model = "mp_trophy_system_silver";
	else if ( weapon == "trophybluing_mp" )
		model = "mp_trophy_system_bluing";

	device = spawn( "script_model", self.origin );
	device.angles = ( 0, self.angles[1], 0 );
	device setModel( model );
	if ( !device codol_armSurvivalTrophy( owner, charges ) )
	{
		device delete();
		self delete();
		return;
	}
	if ( isDefined( owner.survival_trophy ) )
		owner.survival_trophy delete();
	owner.survival_trophy = device;
	device thread watchTrophyInterceptions();
	device thread removeTrophyOnEnd();
	owner thread removeTrophyOnDisconnect( device );
	self delete();
}

watchTrophyInterceptions()
{
	self endon( "death" );
	for ( ;; )
	{
		self waittill( "survival_trophy_intercept", position, charges );
		playFX( level.survival_trophy_flash, self.origin + ( 0, 0, 24 ) );
		playFX( level.survival_trophy_explosion, position );
		self playSound( "trophy_fire" );
		if ( charges == 0 )
		{
			self delete();
			return;
		}
	}
}

removeTrophyOnEnd()
{
	self endon( "death" );
	level waittill( "game_ended" );
	self delete();
}

removeTrophyOnDisconnect( device )
{
	device endon( "death" );
	self waittill( "disconnect" );
	device delete();
}

groundEnemy( enemy )
{
	return isDefined( enemy ) && isAlive( enemy ) && !isDefined( enemy.survival_air_goal );
}

deployMine( owner, weapon )
{
	self endon( "death" );
	self.owner = owner;
	self.weaponName = weapon;
	self.health = 100000;
	self setCanDamage( true );
	self waittill( "stationary" );
	if ( !isDefined( owner ) || level.gameEnded )
	{
		self delete();
		return;
	}
	betty = isSubStr( weapon, "bouncingbetty" ) || isSubStr( weapon, "concussion_betty" );
	mine = self;
	if ( betty )
		mine = self maps\mp\equipment\_betty_projectile::spawnMine();
	mine.owner = owner;
	mine.weaponName = weapon;
	mine.health = 100000;
	mine setCanDamage( true );
	mine thread watchMineDamage();
	mine thread watchMine( betty );
	if ( !betty )
		mine thread maps\mp\equipment\_pickup::missilePickup( owner, weapon, &"WEAPON_CLAYMORE_PICKUP" );
	if ( betty )
		self delete();
}

watchMineDamage()
{
	self endon( "death" );
	self endon( "survival_mine_triggered" );
	self waittill( "damage", amount, attacker );
	self.survival_mine_shot = true;
	if ( isDefined( attacker ) && isPlayer( attacker ) )
		self.survival_mine_attacker = attacker;
}

watchMine( betty )
{
	self endon( "death" );
	armedAt = getTime();
	if ( betty )
		armedAt += 2000;
	while ( !level.gameEnded && isDefined( self.owner ) )
	{
		if ( isDefined( self.survival_mine_shot ) || ( getTime() >= armedAt && self enemyInMineRange( betty ) ) )
		{
			self notify( "survival_mine_triggered" );
			if ( !isDefined( self.survival_mine_shot ) )
			{
				if ( betty )
				{
					self playSound( "mine_betty_click" );
					wait 0.3;
					self maps\mp\equipment\_betty_projectile::jump();
				}
				else
				{
					self playSound( "claymore_activated" );
					wait 0.75;
				}
			}
			if ( !level.gameEnded && isDefined( self.owner ) )
			{
				attacker = self.owner;
				if ( isDefined( self.survival_mine_attacker ) )
					attacker = self.survival_mine_attacker;
				self setCanDamage( false );
				if ( !betty )
				{
					self detonate( attacker );
					return;
				}
				self maps\mp\equipment\_betty_projectile::blast( attacker );
				wait 0.2;
			}
			break;
		}
		wait 0.05;
	}
	self delete();
}

enemyInMineRange( betty )
{
	origin = self.origin;
	forward = anglesToForward( ( 0, self.angles[1], 0 ) );
	foreach ( enemy in level.survival_live )
	{
		if ( !groundEnemy( enemy ) )
			continue;
		offset = enemy.origin - origin;
		if ( betty )
		{
			if ( abs( offset[2] ) > 20 || lengthSquared( ( offset[0], offset[1], 0 ) ) > 100 * 100 )
				continue;
		}
		else
		{
			torso = offset + ( 0, 0, 32 );
			ahead = vectorDot( torso, forward );
			if ( lengthSquared( offset ) > 192 * 192 || ahead < 20 || ahead <= cos( 70 ) * length( torso ) )
				continue;
		}
		if ( enemy damageConeTrace( origin + ( 0, 0, 4 ), self ) > 0 )
			return true;
	}
	return false;
}

waitForGas( owner, weapon )
{
	// Native detonation frees the projectile in the same frame as its explode notify.
	level thread gasDetonation( self, owner, weapon );
}

watchActorGas()
{
	self endon( "death" );
	level endon( "game_ended" );
	for ( ;; )
	{
		self waittill( "survival_special_grenade", missile, weapon );
		if ( isDefined( missile ) && weapon == "tabun_gas_mp" && isDefined( level.survival_gas_fx ) )
			level thread gasDetonation( missile, self, weapon );
	}
}

gasDetonation( missile, owner, weapon )
{
	level endon( "game_ended" );
	missile waittill( "explode", position );
	if ( isDefined( position ) && isDefined( owner ) && !level.gameEnded && !codol_isPointInWater( position ) )
		level thread poisonCloud( owner, position, weapon );
}

poisonCloud( owner, position, weapon )
{
	fx = spawnFX( level.survival_gas_fx, position );
	triggerFX( fx );
	radiusSquared = level.survival_gas_radius * level.survival_gas_radius;
	hostile = !isPlayer( owner );
	for ( tick = 0; tick < level.survival_gas_duration && !level.gameEnded && isDefined( owner ); tick++ )
	{
		if ( hostile )
		{
			foreach ( player in level.players )
			{
				if ( !( player maps\mp\gametypes\_survival_laststand::standing() ) ||
					distanceSquared( player.origin, position ) > radiusSquared ||
					!bulletTracePassed( position + ( 0, 0, 8 ), player.origin + ( 0, 0, 40 ), false, player ) )
					continue;
				player doDamage( level.survival_gas_damage, position, owner, owner, 0, "MOD_GAS", level.iDFLAGS_NO_KNOCKBACK, weapon );
				if ( player maps\mp\gametypes\_survival_laststand::standing() && player codol_mayApplyScreenEffect() )
					player shellShock( "tabun_gas_mp", 1 );
			}
			wait 1;
			continue;
		}
		foreach ( enemy in level.survival_live )
		{
			if ( !groundEnemy( enemy ) || distanceSquared( enemy.origin, position ) > radiusSquared ||
				!bulletTracePassed( position + ( 0, 0, 8 ), enemy.origin + ( 0, 0, 40 ), false, enemy ) )
				continue;
			enemy doDamage( level.survival_gas_damage, enemy.origin, owner, owner, 0, "MOD_GAS", 0, weapon );
		}
		wait 1;
	}
	if ( isDefined( fx ) )
		fx delete();
}

waitForStun( owner, weapon )
{
	level thread stunDetonation( self, owner, weapon );
}

stunDetonation( missile, owner, weapon )
{
	level endon( "game_ended" );
	missile waittill( "explode", position );
	if ( !isDefined( position ) || level.gameEnded || !isDefined( level.survival_live ) )
		return;
	radius = 420;
	if ( isSubStr( weapon, "concussion" ) )
		radius = 380;
	radiusSquared = radius * radius;
	foreach ( enemy in level.survival_live )
	{
		if ( !groundEnemy( enemy ) )
			continue;
		if ( distanceSquared( enemy.origin, position ) > radiusSquared )
			continue;
		if ( !bulletTracePassed( position + ( 0, 0, 12 ), enemy.origin + ( 0, 0, 44 ), false, enemy ) )
			continue;
		enemy setFlashBanged( true );
		if ( isDefined( owner ) && isPlayer( owner ) )
			owner maps\mp\gametypes\_damagefeedback::updateDamageFeedback( "standard" );
	}
}

deployFlashTrap( owner, weapon )
{
	level thread watchSurvivalFlashTrap( self, owner, weapon );
}

markSurvivalFlashTrapStationary()
{
	self endon( "death" );
	self waittill( "stationary" );
	self.survival_flash_trap_stationary = true;
}

watchSurvivalFlashTrap( grenade, owner, weapon )
{
	level endon( "game_ended" );
	origin = grenade.origin;
	grenade thread markSurvivalFlashTrapStationary();
	for ( tick = 0; tick < 40; tick++ )
	{
		if ( !isDefined( grenade ) )
			return;
		origin = grenade.origin;
		if ( isDefined( grenade.survival_flash_trap_stationary ) && grenade.survival_flash_trap_stationary )
			break;
		wait 0.1;
	}
	for ( tick = 0; tick < 300; tick++ )
	{
		if ( !isDefined( grenade ) )
			return;
		if ( isDefined( level.survival_live ) )
		{
			foreach ( enemy in level.survival_live )
			{
				if ( !groundEnemy( enemy ) )
					continue;
				if ( abs( enemy.origin[2] - origin[2] ) > 100 ||
				     distanceSquared( enemy.origin, origin ) > 128 * 128 )
					continue;
				if ( isDefined( level.survival_flash_trap_fx ) )
					playFx( level.survival_flash_trap_fx, origin );
				foreach ( victim in level.survival_live )
				{
					if ( !groundEnemy( victim ) )
						continue;
					if ( distanceSquared( victim.origin, origin ) > 512 * 512 )
						continue;
					if ( !bulletTracePassed( origin + ( 0, 0, 12 ), victim.origin + ( 0, 0, 44 ), false, victim ) )
						continue;
					victim setFlashBanged( true );
					if ( isDefined( owner ) && isPlayer( owner ) )
						owner maps\mp\gametypes\_damagefeedback::updateDamageFeedback( "standard" );
				}
				grenade delete();
				return;
			}
		}
		wait 0.1;
	}
	if ( isDefined( grenade ) )
		grenade delete();
}
