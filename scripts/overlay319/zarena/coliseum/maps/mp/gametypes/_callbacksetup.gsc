// za_coliseum callback setup (resolved via zarena/coliseum/ overlay).
// Binds all engine callbacks directly to _zarena_coliseum without compiling
// za_island's _zarena.gsc / _zarena_pve.gsc island-only animscripts.
// Modified for r1xo-server (2026-12): guard level.gameEnded before init in escortArena().
// SPDX-License-Identifier: AGPL-3.0-or-later

CodeCallback_StartGameType()
{
	if ( !isDefined( level.zarena_gametypestarted ) || !level.zarena_gametypestarted )
	{
		[[ level.callbackStartGameType ]]();
		level.zarena_gametypestarted = true;
	}
}

CodeCallback_PlayerConnect()
{
	if ( self codol_pveCompanionSeat() )
		return;
	self endon( "disconnect" );
	self thread escortArena();
	[[ level.callbackPlayerConnect ]]();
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
	[[ level.callbackPlayerDisconnect ]]();
}

CodeCallback_PlayerDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( isDefined( self.pveOwner ) && ( isDefined( self.pveRecovery ) ||
	     ( isDefined( self.pveProtectedUntil ) && getTime() < self.pveProtectedUntil ) ) )
		return;
	if ( isDefined( self.pveTransit ) )
		return;
	if ( isDefined( eAttacker ) && isPlayer( eAttacker ) && isDefined( eAttacker.pveOwner ) )
		return;
	if ( isDefined( self.pveOwner ) && isPlayer( eAttacker ) )
		return;
	self endon( "disconnect" );
	if ( !isAlive( self ) || self.sessionstate != "playing" )
		return;
	[[ level.callbackPlayerDamage ]]( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

CodeCallback_ActorDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	self maps\mp\gametypes\_zarena_coliseum::actor_damage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

CodeCallback_ActorKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset )
{
}

CodeCallback_PlayerKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	if ( isDefined( self.pveOwner ) )
	{
		self escortFall( true );
		return;
	}
	self endon( "disconnect" );
	[[ level.callbackPlayerKilled ]]( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration );
}

CodeCallback_PlayerLastStand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	if ( isDefined( self.pveOwner ) )
	{
		self escortFall( false );
		return;
	}
	self endon( "disconnect" );
	[[ level.callbackPlayerLastStand ]]( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration );
}

CodeCallback_CodeEndGame()
{
	self endon( "disconnect" );
	[[ level.callbackCodeEndGame ]]();
}

SetupDamageFlags()
{
	level.iDFLAGS_RADIUS						= 1;
	level.iDFLAGS_NO_ARMOR						= 2;
	level.iDFLAGS_NO_KNOCKBACK					= 4;
	level.iDFLAGS_PENETRATION					= 8;
	level.iDFLAGS_STUN							= 16;
	level.iDFLAGS_SHIELD_EXPLOSIVE_IMPACT		= 32;
	level.iDFLAGS_SHIELD_EXPLOSIVE_IMPACT_HUGE	= 64;
	level.iDFLAGS_SHIELD_EXPLOSIVE_SPLASH		= 128;

	level.iDFLAGS_NO_TEAM_PROTECTION			= 256;
	level.iDFLAGS_NO_PROTECTION					= 512;
	level.iDFLAGS_PASSTHRU						= 1024;
}

SetupCallbacks()
{
	SetDefaultCallbacks();
	SetupDamageFlags();
}

SetDefaultCallbacks()
{
	level.callbackStartGameType		= maps\mp\gametypes\_zarena_coliseum::start_gametype;
	level.callbackPlayerConnect		= maps\mp\gametypes\_zarena_coliseum::player_connect;
	level.callbackPlayerDisconnect	= maps\mp\gametypes\_zarena_coliseum::player_disconnect;
	level.callbackPlayerDamage		= maps\mp\gametypes\_zarena_coliseum::player_damage;
	level.callbackPlayerKilled		= maps\mp\gametypes\_zarena_coliseum::player_killed;
	level.callbackPlayerLastStand	= maps\mp\gametypes\_zarena_coliseum::player_laststand;
	level.callbackCodeEndGame		= maps\mp\gametypes\_zarena_coliseum::code_end_game;
}

callbackVoid()
{
}

AbortLevel()
{
	println( "Aborting level - gametype is not supported (za_coliseum)" );

	level.callbackStartGameType		= ::callbackVoid;
	level.callbackPlayerConnect		= ::callbackVoid;
	level.callbackPlayerDisconnect	= ::callbackVoid;
	level.callbackPlayerDamage		= ::callbackVoid;
	level.callbackPlayerKilled		= ::callbackVoid;
	level.callbackPlayerLastStand	= ::callbackVoid;
	level.callbackActorDamage		= ::callbackVoid;
	level.callbackActorKilled		= ::callbackVoid;
	level.callbackCodeEndGame		= ::callbackVoid;

	exitLevel( false );
}

// The Coliseum overlay must not import the island's animscripts, pod,
// revive trigger or skill menus. Use this arena's own wave and down serial.
escortArena()
{
	self endon( "disconnect" );
	self.pveFallHandler = ::escortFall;
	self.pveOffers = ::escortOffers;
	self.pveHandler = ::escortCommit;
	self.pveOrderReady = false;
	while ( !isDefined( level.gameEnded ) || !level.gameEnded )
	{
		wait( 0.1 );
		if ( isDefined( level.gameEnded ) && level.gameEnded )
		{
			self common_scripts\_pve_companion::stopOrders();
			return;
		}
		down = isDefined( self.laststand ) && self.laststand;
		ready = isDefined( level.col_intro_done ) && level.col_intro_done &&
		        isDefined( self.zarena_insertion_done ) && self.zarena_insertion_done &&
		        !self.zarena_spawn_in_progress && !( isDefined( self.col_cam_locked ) && self.col_cam_locked );
		bot = self common_scripts\_pve_companion::companion( ready, down, "specialty_scavenger" );
		if ( !isDefined( bot ) )
			continue;
		if ( bot.pveNewLife )
		{
			bot.zarenaLastDamageTime = getTime();
			bot thread maps\mp\gametypes\_zarena_coliseum::coliseum_health_regen();
			bot.zarena_selected_skills = [];
			bot.colSupportWave = 0;
		}
		if ( isDefined( level.pveSupportWave ) && bot.colSupportWave < level.pveSupportWave )
			bot escortSkills();
		if ( bot escortHealReady() )
		{
			now = getTime();
			urgent = down && self escortRescueAvailable();
			if ( !urgent && ( !isDefined( level.pveSupportScanAt ) || now >= level.pveSupportScanAt ) )
			{
				level.pveSupportScanAt = now + 100;
				foreach ( ally in getPlayers() )
				{
					if ( !isDefined( ally ) || ally.sessionteam != bot.sessionteam )
						continue;
					if ( ally escortRescueAvailable() ||
					     ( ally.sessionstate == "playing" && isAlive( ally ) &&
					       !( isDefined( ally.laststand ) && ally.laststand ) &&
					       ally.health < ally.maxhealth * 0.5 ) )
					{
						urgent = true;
						break;
					}
				}
			}
			if ( urgent && bot escortHeal() )
				down = isDefined( self.laststand ) && self.laststand;
		}
		bot common_scripts\_pve_companion::gaiaReserve();
		self common_scripts\_pve_companion::orders( bot, down, level.zarena_current_wave );
		target = self maps\mp\gametypes\_zarena_escort::selectTarget( bot, down );
		spacing = 85;
		if ( bot.pveBossVisible )
			spacing = 120;
		if ( isDefined( bot.pveGoal ) )
			spacing = 24;
		hold = 0;
		canHold = false;
		if ( down && self escortRescueAvailable() )
		{
			spacing = int( level.zombie_vars["zombie_revive_trigger_radius"] );
			hold = int( 1000 * level.zombie_vars["zombie_revive_time"] );
			if ( bot maps\mp\gametypes\_zarena_coliseum_progression::has_skill( 106 ) )
				hold = 1;
			canHold = distanceSquared( self.origin, bot.origin ) <= spacing * spacing &&
			          sightTracePassed( bot getEye(), self getEye(), false, bot ) &&
			          bulletTracePassed( bot getEye(), self getEye(), false, bot );
		}
		rescued = bot codol_pveEscort( self, spacing, hold, target, bot.pveGoal, self.downs, canHold );
		if ( rescued && down && canHold && self escortRescueAvailable() )
			self maps\mp\gametypes\_zarena_coliseum_revive::revive_in_place( self.downs, false, false );
	}
}

escortRescueAvailable()
{
	now = getTime();
	return !level.gameEnded && self.sessionstate == "playing" && isAlive( self ) &&
	       isDefined( self.laststand ) && self.laststand && isDefined( self.downs ) &&
	       !self.zarena_laststand_resolved && !self.colHumanReviving &&
	       !( isDefined( self.pveTokenBusy ) && self.pveTokenBusy ) &&
	       !isDefined( self.zarena_coin_pending ) &&
	       !( isDefined( self.zarena_purchase_pending ) && self.zarena_purchase_pending &&
	          ( !isDefined( self.zarena_purchase_deadline ) || now < self.zarena_purchase_deadline ) ) &&
	       !( isDefined( self.zarena_coin_checkout ) &&
	          ( !isDefined( self.zarena_purchase_pending ) || !isDefined( self.zarena_purchase_deadline ) ||
	            now < self.zarena_purchase_deadline ) ) &&
	       ( !isDefined( level.zarena_wipe_deadline ) || now < level.zarena_wipe_deadline );
}

escortSkills()
{
	while ( self.colSupportWave < level.pveSupportWave )
	{
		self.colSupportWave++;
		wave = self.colSupportWave;
		// can_pick_skill checks the rank, not whether a choice was offered.
		if ( !maps\mp\gametypes\_zarena_coliseum_progression::is_skill_wave( wave, level.zarena_total_waves, level.col_mode_key ) )
			continue;
		// Pick rescue early, including on short tables with fewer skill waves.
		id = 101;
		if ( self.zarena_selected_skills.size == 1 )
			id = 106;
		else if ( self.zarena_selected_skills.size > 1 )
			id = 100 + self.zarena_selected_skills.size;
		if ( maps\mp\gametypes\_zarena_coliseum_progression::is_ultimate_wave( wave, level.zarena_total_waves, level.col_mode_key ) )
			id = 107;
		if ( !self maps\mp\gametypes\_zarena_coliseum_progression::can_pick_skill( id, wave, level.zarena_total_waves, level.col_mode_key ) )
			continue;
		slot = self.zarena_selected_skills.size;
		self setzarenaskill( id, slot );
		self.zarena_selected_skills[slot] = id;
		if ( id == 104 )
			self maps\mp\gametypes\_zarena_coliseum_progression::reapply_move_speed();
	}
}

escortOffers( menu )
{
	maps\mp\gametypes\_zarena_escort::focus( menu );
	bot = menu.bot;
	targets = undefined;
	if ( bot maps\mp\gametypes\_zarena_coliseum_progression::has_skill( 106 ) )
	{
		targets = common_scripts\_pve_companion::rescueTargets();
		best = -1;
		foreach ( ally in targets )
		{
			if ( !isDefined( ally ) || ally == self || ally.sessionteam != self.sessionteam || !ally escortRescueAvailable() )
				continue;
			// Humans precede companions in the rescue roster.
			if ( best >= 0 && isDefined( ally.pveOwner ) && !isDefined( menu.interact.ally.pveOwner ) )
				break;
			aim = self common_scripts\_pve_companion::aimCost( menu, ally.origin + ( 0, 0, 22 ), 54 );
			if ( aim < 0 || ( best >= 0 && aim >= best ) )
				continue;
			best = aim;
			job = common_scripts\_pve_companion::offer( "救援倒地队友", ally.origin, 52 );
			job.ally = ally;
			job.downId = ally.downs;
			job.rescueCurrent = ::escortRescueCurrent;
			menu.interact = job;
		}
	}
	if ( !isDefined( menu.interact ) && bot escortHealReady() )
	{
		if ( !isDefined( targets ) )
			targets = common_scripts\_pve_companion::rescueTargets();
		foreach ( ally in targets )
		{
			if ( !isDefined( ally ) || ally.sessionteam != self.sessionteam ||
			     ally.sessionstate != "playing" || !isAlive( ally ) )
				continue;
			downed = isDefined( ally.laststand ) && ally.laststand;
			if ( ( downed && ally escortRescueAvailable() ) || ( !downed && ally.health < ally.maxhealth ) )
			{
				if ( self common_scripts\_pve_companion::aimCost( menu, ally.origin + ( 0, 0, 22 ), 96 ) < 0 )
					continue;
				common_scripts\_pve_companion::teamHealOffer( menu, ally );
				break;
			}
		}
	}
}

escortHealReady()
{
	now = getTime();
	return self maps\mp\gametypes\_zarena_coliseum_progression::has_skill( 107 ) &&
	       ( !isDefined( level.pveSupportUltAt ) || now >= level.pveSupportUltAt ) &&
	       ( !isDefined( self.col_ult_ready_at ) || now >= self.col_ult_ready_at );
}

escortRescueCurrent( job )
{
	ally = job.ally;
	return isDefined( ally ) && ally != self && ally.sessionteam == self.sessionteam &&
	       ally escortRescueAvailable() && ally.downs == job.downId;
}

escortCommit( job, bot )
{
	if ( job.code != 21 )
		return false;
	if ( isDefined( job.teamHeal ) )
	{
		if ( !self common_scripts\_pve_companion::teamHealCurrent( job ) || !bot escortHealReady() )
			return false;
		ally = job.ally;
		if ( ally.sessionstate != "playing" || !isAlive( ally ) ||
		     ( job.wasDown && !ally escortRescueAvailable() ) || ( !job.wasDown && ally.health >= ally.maxhealth ) )
			return false;
		return bot escortHeal();
	}
	// A stale 106 offer must never consume 107, even if the original
	// teammate left the map or was revived and downed again.
	ally = job.ally;
	radius = level.zombie_vars["zombie_revive_trigger_radius"];
	if ( !self escortRescueCurrent( job ) ||
	     !bot maps\mp\gametypes\_zarena_coliseum_progression::has_skill( 106 ) ||
	     distanceSquared( bot.origin, ally.origin ) > radius * radius ||
	     !sightTracePassed( bot getEye(), ally getEye(), false, bot ) ||
	     !bulletTracePassed( bot getEye(), ally getEye(), false, bot ) )
		return false;
	ally maps\mp\gametypes\_zarena_coliseum_revive::revive_in_place( job.downId, false, false );
	return !ally.laststand;
}

escortHeal()
{
	now = getTime();
	if ( isDefined( level.pveSupportUltAt ) && now < level.pveSupportUltAt )
		return false;
	used = false;
	foreach ( ally in common_scripts\_pve_companion::rescueTargets() )
	{
		if ( !isDefined( ally ) || ally.sessionteam != self.sessionteam || !isAlive( ally ) || ally.sessionstate != "playing" )
			continue;
		if ( isDefined( ally.laststand ) && ally.laststand )
		{
			if ( !ally escortRescueAvailable() )
				continue;
			ally maps\mp\gametypes\_zarena_coliseum_revive::revive_in_place( ally.downs, false, false );
			if ( ally.laststand )
				continue;
		}
		else if ( ally.health < ally.maxhealth )
			ally.health = ally.maxhealth;
		else
			continue;
		if ( isDefined( level.col_fx_skill_heal ) && level.col_fx_skill_heal > 0 )
			playFx( level.col_fx_skill_heal, ally.origin + ( 0, 0, 32 ) );
		if ( isDefined( level.col_fx_skill_heal_burst ) && level.col_fx_skill_heal_burst > 0 )
			playFx( level.col_fx_skill_heal_burst, ally.origin + ( 0, 0, 24 ) );
		used = true;
	}
	if ( used )
	{
		level.pveSupportUltAt = now + 1500;
		self.col_ult_ready_at = now + 60000;
		if ( soundExists( "heal_all" ) )
			playSoundAtPosition( "heal_all", self.origin );
		if ( isDefined( level.col_fx_skill_sup_aura ) && level.col_fx_skill_sup_aura > 0 )
			level thread maps\mp\gametypes\_zarena_coliseum::coliseum_play_timed_fx( level.col_fx_skill_sup_aura, self.origin + ( 0, 0, 12 ), ( 0, 0, 0 ), 2.5 );
	}
	return used;
}

escortFall( dead )
{
	if ( isDefined( self.pveRecovery ) || level.gameEnded )
		return;
	self.pveReturnProtection = 4000;
	if ( !dead )
	{
		self maps\mp\gametypes\_zarena_coliseum_revive::on_player_laststand();
		return;
	}
	self common_scripts\_pve_companion::fall( true, 650, level.zarena_revive_token_limit, 45000, undefined, undefined, ::escortReturn );
}

escortRevive()
{
	self maps\mp\gametypes\_zarena_coliseum_revive::revive_in_place( self.downs, true, false );
}

escortAssist()
{
	self thread maps\mp\gametypes\_zarena_coliseum_revive::coop_revive_watch( self.downs );
}

escortReturn( start )
{
	if ( self.pveDeathWave == level.pveRedeploySerial )
		level waittill( "pve_arena_redeploy" );
}
