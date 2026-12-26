// SPDX-License-Identifier: AGPL-3.0-or-later
// A category overlay: never load the MP, Siege or Survival gametype chain.
SetupCallbacks()
{
	level.iDFLAGS_RADIUS = 1;
	level.iDFLAGS_NO_ARMOR = 2;
	level.iDFLAGS_NO_KNOCKBACK = 4;
	level.iDFLAGS_PENETRATION = 8;
	level.iDFLAGS_STUN = 16;
	level.iDFLAGS_NO_TEAM_PROTECTION = 256;
	level.iDFLAGS_NO_PROTECTION = 512;
	level.iDFLAGS_PASSTHRU = 1024;
}
CodeCallback_StartGameType()
{
	if ( isDefined( level.gametypestarted ) && level.gametypestarted )
		return;
	level.gametypestarted = true;
	maps\mp\gametypes\_zhuntmode::start();
}
CodeCallback_PlayerConnect()
{
	if ( self codol_pveCompanionSeat() )
		return;
	self thread escortHunt();
	self endon( "disconnect" );
	self maps\mp\gametypes\_zhunt_player::connect();
}
CodeCallback_PlayerDisconnect()
{
	if ( self codol_pveCompanionSeat() )
	{
		self notify( "disconnect" );
		return;
	}
	self common_scripts\_pve_companion::stopOrders();
	self notify( "disconnect" );
	self maps\mp\gametypes\_zhunt_player::disconnect();
}
CodeCallback_PlayerDamage( inflictor, attacker, damage, flags, means, weapon, point, dir, hitloc, offset )
{
	if ( isDefined( self.pveOwner ) && ( isDefined( self.pveRecovery ) ||
	     ( isDefined( self.pveProtectedUntil ) && getTime() < self.pveProtectedUntil ) ) )
		return;
	if ( isDefined( self.pveTransit ) )
		return;
	if ( isDefined( attacker ) && isPlayer( attacker ) && isDefined( attacker.pveOwner ) )
		return;
	// Preserve the escort and boss support trucks' physical push and block their crush damage.
	if ( means == "MOD_CRUSH" && isDefined( inflictor ) &&
		( ( isDefined( level.zhunt_vehicle ) && inflictor == level.zhunt_vehicle ) ||
		  ( isDefined( level.zhunt_boss_support_vehicle ) && inflictor == level.zhunt_boss_support_vehicle ) ) )
		return;
	if ( isDefined( self.pveOwner ) )
	{
		if ( self.sessionstate == "playing" && isAlive( self ) && !isPlayer( attacker ) )
			self finishPlayerDamage( inflictor, attacker, damage, flags, means, weapon, point, dir, hitloc, offset );
		return;
	}
	if ( level.gameEnded || level.zhunt_travelling || level.zhunt_stage_finished || level.zhunt_cinematic || self.sessionstate != "playing" )
		return;
	if ( isDefined( self.zhunt.revive_protected_until ) && getTime() < self.zhunt.revive_protected_until )
		return;
	// The AA12SS projectile can detonate at its owner's feet.
	if ( isDefined( attacker ) && attacker == self && weapon == "zhunt_aa12ssspecial_mp" )
		return;
	if ( isDefined( attacker ) && isPlayer( attacker ) && attacker != self )
		return;
	damage = int( damage * ( self maps\mp\gametypes\_zhunt_consumables::receivedScale() ) *
		( self maps\mp\gametypes\_zhunt_weapons::receivedScale( attacker, point ) ) );
	self finishPlayerDamage( inflictor, attacker, damage, flags, means, weapon, point, dir, hitloc, offset );
}
CodeCallback_PlayerKilled( inflictor, attacker, damage, means, weapon, dir, hitloc, offset, animation )
{
	if ( isDefined( self.pveOwner ) )
	{
		self escortFall( true );
		return;
	}
	self maps\mp\gametypes\_zhunt_player::killed();
}
CodeCallback_PlayerLastStand( inflictor, attacker, damage, means, weapon, dir, hitloc, offset, animation )
{
	if ( isDefined( self.pveOwner ) )
	{
		self escortFall( false );
		return;
	}
	self maps\mp\gametypes\_zhunt_player::killed();
}
CodeCallback_ActorDamage( inflictor, attacker, damage, flags, means, weapon, point, dir, hitloc, offset )
{
	self maps\mp\gametypes\_zhunt_enemies::damage( inflictor, attacker, damage, flags, means, weapon, point, dir, hitloc, offset );
}
CodeCallback_ActorKilled( inflictor, attacker, damage, means, weapon, dir, hitloc, offset )
{
	self maps\mp\gametypes\_zhunt_enemies::killed( inflictor, attacker, damage, means, weapon, dir, hitloc, offset );
}
CodeCallback_CodeEndGame()
{
	maps\mp\gametypes\_zhuntmode::finish( false, "code_end" );
}
AbortLevel()
{
	codolPrintLn( "CoDOL zhunt: unsupported chapter or missing mission data" );
	exitLevel( false );
}

escortHunt()
{
	self endon( "disconnect" );
	self.pveFallHandler = ::escortFall;
	self.pveOffers = ::escortOffers;
	self.pveHandler = ::escortCommit;
	self.pveOrderReady = false;
	while ( !level.gameEnded )
	{
		wait( 0.1 );
		if ( level.gameEnded )
		{
			self common_scripts\_pve_companion::stopOrders();
			return;
		}
		down = false;
		if ( level.zhunt_cinematic && !level.zhunt_stage_finished && !level.zhunt_travelling )
		{
			self common_scripts\_pve_companion::beginTransfer();
			continue;
		}
		ready = level.zhunt_started && !level.zhunt_cinematic && !level.zhunt_travelling &&
		        !level.zhunt_stage_finished && isDefined( self.zhunt ) &&
		        isDefined( self.zhunt.spawned ) && self.zhunt.spawned && !self.zhunt.dead;
		bot = self common_scripts\_pve_companion::companion( ready, down, "specialty_fasthands specialty_toughness" );
		if ( !isDefined( bot ) )
			continue;
		if ( bot.pveNewLife )
		{
			bot maps\mp\gametypes\_zhunt_weapons::ensureState();
			bot.zhunt_weapon.set_pieces = bot.pvePieces;
			bot.zhunt_weapon.ammo_remainder = [];
		}
		if ( getTime() >= bot.pveAmmoAt )
		{
			bot.pveAmmoAt = getTime() + 1000;
			bot maps\mp\gametypes\_zhunt_weapons::setAmmoTick();
		}
		self common_scripts\_pve_companion::orders( bot, down, level.zhunt_stage );
		spacing = 85;
		hold = 0;
		// Chapter deaths belong to reviveWait. Escort the moving convoy only
		// while the owner is alongside it, then return to close protection.
		convoy = level.zhunt_vehicle_running && isDefined( level.zhunt_vehicle ) &&
		         distanceSquared( self.origin, level.zhunt_vehicle.origin ) < 450 * 450;
		if ( convoy )
			spacing = 135;
		if ( bot common_scripts\_pve_companion::scanDue( down ) )
		{
			target = undefined;
			best = 1200 * 1200;
			eye = bot getEye();
			anchor = self.origin;
			if ( isDefined( bot.pveOrder ) && bot.pveOrder.code == 12 )
				anchor = bot.pveOrder.point;
			previous = bot.pveTarget;
			blockedFocus = bot.pveFocus;
			vehicle = anchor;
			if ( convoy )
				vehicle = level.zhunt_vehicle.origin;
			foreach ( actor in level.zhunt_enemies )
			{
				if ( !isDefined( actor ) || actor.health <= 0 )
					continue;
				d = distanceSquared( anchor, actor.origin );
				if ( convoy && d > 180 * 180 )
					d = min( d, distanceSquared( actor.origin, vehicle ) + 180 * 180 );
				if ( !down && isDefined( previous ) && actor == previous && d < 1200 * 1200 )
					d *= 0.81;
				if ( d < best && ( !isDefined( blockedFocus ) || actor != blockedFocus ) &&
				     bulletTracePassed( eye, actor.origin + ( 0, 0, 28 ), false, bot ) )
				{
					target = actor;
					best = d;
				}
			}
			bot.pveTarget = target;
			bot.pveHadTarget = isDefined( target );
		}
		target = bot.pveTarget;
		if ( !isDefined( target ) && self.health < self.maxhealth * 0.5 &&
		     getTime() >= bot.pveSupply && distanceSquared( self.origin, bot.origin ) < 120 * 120 )
		{
			self.health = min( self.maxhealth, self.health + int( self.maxhealth * 0.25 ) );
			bot.pveSupply = getTime() + 30000;
		}
		if ( isDefined( bot.pveGoal ) )
			spacing = 24;
		bot codol_pveEscort( self, spacing, hold, target, bot.pveGoal );
	}
}

escortOffers( menu )
{
	menu.focusHeight = 28;
	common_scripts\_pve_companion::focusActor( menu, level.zhunt_enemies );
	self modeOffers( menu );
}

modeOffers( menu )
{
	self maps\mp\gametypes\_zhunt_shop::escortOffers( menu );
}

escortCommit( job, bot )
{
	return self maps\mp\gametypes\_zhunt_shop::escortCommit( job, bot );
}

escortFall( dead )
{
	if ( isDefined( self.pveRecovery ) || level.gameEnded )
		return;
	if ( level.zhunt_travelling || level.zhunt_stage_finished || level.zhunt_cinematic )
		return;
	self.pveReturnProtection = 3000;
	self.pveReturnSelector = ::escortReinforcement;
	self.pveSavedKit = spawnStruct();
	self maps\mp\gametypes\_zhunt_player::captureInventory( self.pveSavedKit, undefined );
	self common_scripts\_pve_companion::fall( true, 500, getDvarInt( "scr_zhunt_max_revives" ), 25000, undefined, undefined, ::escortReturn );
}

escortReinforcement()
{
	point = self maps\mp\gametypes\_zhunt_player::reinforcementPoint();
	if ( isDefined( point ) )
		return point.origin;
	if ( isDefined( level.zhunt_checkpoint ) )
		return level.zhunt_checkpoint.origin;
	return undefined;
}

escortReturn( start )
{
	self.pveSavedKit = undefined;
	while ( !level.gameEnded && !level.zhunt_travelling && !level.zhunt_stage_finished )
	{
		if ( getTime() >= start + 25000 && self.pveOwner.sessionstate == "playing" && isAlive( self.pveOwner ) )
			return;
		wait( 0.1 );
	}
}
