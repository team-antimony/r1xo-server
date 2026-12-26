// Modified for r1xo-server (2026-12): guard chapter-specific melee prop models with codol_isModelMounted.
// SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree( "generic_human" );

precacheRunner()
{
	if ( !isDefined( level.zhunt_elite_fx ) )
		level.zhunt_elite_fx = [];
	level.zhunt_elite_fx["burn"] = loadFx( "maps/zombie_temple/fx_ztem_napalm_zombie_torso" );
	level.zhunt_elite_fx["burst"] = loadFx( "zombie/arena/napalm_impact" );
}

precache()
{
	map = getDvar( "mapname" );
	if ( map != "mp_deathmarch_chap1" && map != "mp_deathmarch_chap1_b" )
		return;
	if ( !isDefined( level.zhunt_elite_fx ) )
		level.zhunt_elite_fx = [];
	level.zhunt_elite_fx["haze"] = loadFx( "maps/zombie/fx_zombie_quad_trail" );
	level.zhunt_elite_fx["smoke"] = loadFx( "maps/zombie_arena/fx_za_toxic_zombie_death" );
	level.zhunt_elite_fx["smash"] = loadFx( "maps/zombie_arena/fx_za_goliath_stomp" );
	if ( map == "mp_deathmarch_chap1" )
	{
		if ( codol_isModelMounted( "c_zom_goliath_melee_beach_sign" ) )
			precacheModel( "c_zom_goliath_melee_beach_sign" );
	}
	else
	{
		if ( codol_isModelMounted( "c_zom_goliath_melee_hammer" ) )
			precacheModel( "c_zom_goliath_melee_hammer" );
		precacheModel( "tag_origin" );
		level.zhunt_elite_fx["hammer"] = loadFx( "maps/zombie_arena/fx_za_fire_head" );
		level.zhunt_elite_fx["spit"] = loadFx( "zombie/zombie_puker_puke" );
		level.zhunt_elite_fx["glob"] = loadFx( "weapon/grenade/fx_gas_puker_projectile" );
		level.zhunt_elite_fx["puker_death"] = loadFx( "explosions/zombie_puker_death_mp" );
		level.zhunt_elite_fx["spitter_spawn"] = loadFx( "zombie/fx_boss_portal_target" );
		precacheShader( "white" );
		precacheShader( "combathigh_overlay" );
		level.zhunt_elite_fx["breath"] = loadFx( "maps/zombie_arena/fx_za_hellhound_flamethrower" );
	}
}

// The aitype identifies every BombRunner. Its spawn row supplies health and damage.
initRunner()
{
	self.zhunt_elite_next = 0;
	self.zhunt_run = %evac_dm_suicide_cyborg_run_1;
	self startTag( "burn", "j_spineupper" );
	self thread runnerVoice();
}

initActor()
{
	if ( !isDefined( level.zhunt_elite_fx ) || isDefined( self.zhunt_elite ) )
		return;
	switch ( self.zhunt_id )
	{
	case "2013":
	case "2113":
	case "2023":
		self.zhunt_elite = "smoker";
		self startTag( "haze", "j_spineupper" );
		break;
	case "2022":
		if ( !isDefined( level.zhunt_elite_vomit ) )
			return;
		self.zhunt_elite = "spitter";
		self.zhunt_death = level.zhunt_elite_vomit_death[randomInt( 2 )];
		level thread maps\mp\animscripts\zhunt_boss_actions::pulse(
			self, level.zhunt_elite_fx["spitter_spawn"], self.origin, 1 );
		break;
	case "2024":
		self.zhunt_elite = "hound";
		self.zhunt_breath_anim = maps\mp\gametypes\_zhunt_ch1_elites_dog::breath();
		break;
	case "3011":
	case "3111":
	case "3021":
		self.zhunt_elite = "goliath";
		self.zhunt_idle = %zom_engineer_idle_a;
		self.zhunt_run = %zom_engineer_walk_01;
		self.zhunt_death = %zom_engineer_death_b_coast;
		self.zhunt_elite_swing = 0;
		if ( self.zhunt_id == "3021" )
		{
			self attach( "c_zom_goliath_melee_hammer", "tag_weapon_right", true );
			self startTag( "hammer", "tag_fx" );
			self.zhunt_elite_swing = 1;
			self.zhunt_goliath_half_shield = false;
			self goliathShield();
		}
		else
			self attach( "c_zom_goliath_melee_beach_sign", "tag_weapon_right", true );
		break;
	default:
		return;
	}
	self.zhunt_elite_next = 0;
}

// The city hammer carrier has one protection window on arrival and one
// when its body HP reaches half. Set the deadline synchronously so a second
// damage callback in the same frame already sees the active window.
goliathShield()
{
	self.zhunt_goliath_shield_until = getTime() + 3000;
	self codol_setZhuntShield( true );
	self thread goliathShieldEnd( self.zhunt_goliath_shield_until );
}

goliathShieldEnd( deadline )
{
	while ( isDefined( self ) && self.health > 0 && active() && getTime() < deadline )
		wait( 0.05 );
	if ( isDefined( self ) && self.zhunt_goliath_shield_until == deadline )
		self codol_setZhuntShield( false );
}

filterDamage( amount )
{
	if ( self.zhunt_id != "3021" || amount <= 0 )
		return amount;
	if ( isDefined( self.zhunt_goliath_shield_until ) && getTime() < self.zhunt_goliath_shield_until )
		return 0;
	half = int( self.zhunt_maxhp * 0.5 );
	if ( ( !isDefined( self.zhunt_goliath_half_shield ) || !self.zhunt_goliath_half_shield ) &&
		self.health - amount <= half )
	{
		self.zhunt_goliath_half_shield = true;
		amount = int( max( 0, self.health - half ) );
		self goliathShield();
	}
	return amount;
}

// The scream is a looping 3D alias. Let the actor carry it so each listener
// hears the approaching runner from its current position.
runnerVoice()
{
	self endon( "death" );
	screaming = false;
	idleSpoken = false;
	lastActive = getTime();
	while ( active() && self.health > 0 )
	{
		if ( isDefined( self.zhunt_anim ) && ( self.zhunt_anim == self.zhunt_run ||
			self.zhunt_anim == %ai_zombie_napalm_attack_01 ) )
		{
			if ( !screaming )
				self playLoopSound( "flaming_sprinter_scream" );
			screaming = true;
			idleSpoken = false;
			lastActive = getTime();
		}
		else if ( isDefined( self.zhunt_anim ) && self.zhunt_anim == self.zhunt_idle &&
			!idleSpoken && getTime() - lastActive >= 500 )
		{
			if ( screaming )
				self stopLoopSound();
			screaming = false;
			self playSound( "zmb_sprinter_vox_idle" );
			idleSpoken = true;
		}
		wait( 0.1 );
	}
	if ( screaming )
		self stopLoopSound();
}

startTag( key, tag )
{
	if ( codol_hasTag( self, tag ) )
		playFxOnTag( level.zhunt_elite_fx[key], self, tag );
}

stopTag( key, tag )
{
	if ( codol_hasTag( self, tag ) )
		stopFxOnTag( level.zhunt_elite_fx[key], self, tag );
}

active()
{
	return !level.gameEnded && !level.zhunt_travelling && !level.zhunt_stage_finished;
}

aimPoint( victim )
{
	if ( isPlayer( victim ) )
		return ( victim.origin + ( victim getEye() ) ) * 0.5;
	return victim.origin;
}

sourcePoint( tag, height )
{
	if ( codol_hasTag( self, tag ) )
		return self getTagOrigin( tag );
	return self.origin + ( 0, 0, height );
}

canHit( victim, origin, forward, reach, dotLimit )
{
	if ( !maps\mp\gametypes\_zhunt_ch1_melee::validTarget( victim ) )
		return false;
	point = aimPoint( victim );
	delta = point - origin;
	dist = length( delta );
	if ( dist > reach || vectorDot( delta, forward ) < dotLimit * dist )
		return false;
	return bulletTracePassed( origin, point, false, self );
}

hitGroup( origin, forward, reach, dotLimit, amount, means, response )
{
	foreach ( player in level.players )
	{
		if ( !self canHit( player, origin, forward, reach, dotLimit ) )
			continue;
		health = player.health;
		self maps\mp\gametypes\_zhunt_ch1_melee::dealHit( player, amount, means, origin );
		if ( isDefined( response ) && isAlive( player ) && player.health < health )
			player eliteHitResponse( response, origin, forward );
	}
	if ( isDefined( level.zhunt_defend_target ) && !isPlayer( level.zhunt_defend_target ) &&
		self canHit( level.zhunt_defend_target, origin, forward, reach, dotLimit ) )
		self maps\mp\gametypes\_zhunt_ch1_melee::dealHit( level.zhunt_defend_target, amount, means );
}

eliteHitResponse( response, origin, fallback )
{
	if ( response == "spit" )
	{
		self thread showSpitHit();
		return;
	}
	if ( response == "burn" )
	{
		self thread showBurnHit();
		return;
	}
	away = self.origin - origin;
	away = ( away[0], away[1], 0 );
	if ( lengthSquared( away ) > 1 )
		away = vectorNormalize( away );
	else
		away = fallback;

	// The falling hammer has a stronger launch than its sweeping strike.
	if ( response == "smash" )
		self setVelocity( away * 380 + ( 0, 0, 390 ) );
	else
		self setVelocity( away * 280 + ( 0, 0, 180 ) );
}

showSpitHit()
{
	self notify( "zhunt_spit_screen" );
	self endon( "zhunt_spit_screen" );
	if ( !isDefined( self.zhunt_spit_overlay ) )
	{
		overlay = newClientHudElem( self );
		overlay.horzAlign = "fullscreen";
		overlay.vertAlign = "fullscreen";
		overlay.alignX = "left";
		overlay.alignY = "top";
		overlay.x = 0;
		overlay.y = 0;
		overlay.sort = -2;
		overlay.archived = false;
		overlay.hideWhenInMenu = true;
		overlay.color = ( 0.06, 0.63, 0.7 );
		overlay setShader( "white", 640, 480 );
		self.zhunt_spit_overlay = overlay;
	}
	overlay = self.zhunt_spit_overlay;
	overlay.alpha = 0.24;
	overlay fadeOverTime( 0.9 );
	overlay.alpha = 0;
	wait( 0.9 );
	overlay destroy();
	self.zhunt_spit_overlay = undefined;
}

showBurnHit()
{
	self notify( "zhunt_burn_screen" );
	self endon( "zhunt_burn_screen" );
	self endon( "disconnect" );
	if ( !isDefined( self.zhunt_burn_overlay ) )
	{
		overlay = newClientHudElem( self );
		overlay.horzAlign = "fullscreen";
		overlay.vertAlign = "fullscreen";
		overlay.alignX = "left";
		overlay.alignY = "top";
		overlay.x = 0;
		overlay.y = 0;
		overlay.sort = -2;
		overlay.archived = false;
		overlay.hideWhenInMenu = true;
		overlay.color = ( 1.0, 0.36, 0.08 );
		overlay setShader( "combathigh_overlay", 640, 480 );
		self.zhunt_burn_overlay = overlay;
	}
	overlay = self.zhunt_burn_overlay;
	overlay.alpha = 0.85;
	holdEnd = getTime() + 800;
	while ( getTime() < holdEnd && isAlive( self ) && active() )
		wait( 0.1 );
	if ( isAlive( self ) && active() )
	{
		overlay fadeOverTime( 1.2 );
		overlay.alpha = 0;
		fadeEnd = getTime() + 1200;
		while ( getTime() < fadeEnd && isAlive( self ) && active() )
			wait( 0.1 );
	}
	if ( isDefined( self.zhunt_burn_overlay ) )
	{
		self.zhunt_burn_overlay destroy();
		self.zhunt_burn_overlay = undefined;
	}
}

noteFraction( clip, note )
{
	times = getNotetrackTimes( clip, note );
	return times[0];
}

// The mounted XAnim's first release note owns damage. Two adjacent "smash"
// notes describe a single ground contact. Range, angle and cooldown are tuning.
combat( victim )
{
	if ( !isDefined( self.zhunt_elite ) || !maps\mp\gametypes\_zhunt_ch1_melee::validTarget( victim ) ||
		getTime() < self.zhunt_elite_next || self.zhunt_elite == "smoker" )
		return false;
	point = aimPoint( victim );
	start = self.origin + ( 0, 0, 36 );
	dist = distance( start, point );
	kind = self.zhunt_elite;
	note = "fire";
	postDelay = 0;
	switch ( kind )
	{
	case "runner":
		if ( isDefined( self.zhunt_elite_burst ) || dist > 88 )
			return false;
		clip = %ai_zombie_napalm_attack_01;
		break;
	case "spitter":
		if ( dist < 96 || dist > 520 )
			return false;
		clip = level.zhunt_elite_vomit;
		note = "vomit";
		postDelay = 1600;
		break;
	case "hound":
		if ( dist < 88 || dist > 245 )
			return false;
		clip = self.zhunt_breath_anim;
		postDelay = 2200;
		break;
	case "goliath":
		if ( dist > 145 )
			return false;
		if ( self.zhunt_elite_swing == 1 )
		{
			clip = %zom_engineer_ground_smash;
			note = "smash";
		}
		else
			clip = %zom_engineer_atk_single_01;
		break;
	default:
		return false;
	}
	if ( !bulletTracePassed( start, point, false, self ) )
		return false;
	self.safeToChangeScript = false;
	direction = vectorNormalize( point - start );
	angles = vectorToAngles( direction );
	self orientMode( "face angle", angles[1] );
	self maps\mp\gametypes\_zhunt_ch1_melee::playClip( clip );
	duration = getAnimLength( clip );
	release = duration * noteFraction( clip, note );
	wait( max( 0.05, release ) );
	if ( active() && self.health > 0 )
	{
		switch ( kind )
		{
		case "runner":
			// The fire note commits one blast at the actor even if its target escaped.
			self.zhunt_elite_burst = true;
			self stopLoopSound();
			blast = self.origin + ( 0, 0, 34 );
			playFx( level.zhunt_elite_fx["burst"], blast );
			playSoundAtPosition( "zmb_dog_explosion", blast );
			self hitGroup( blast, direction, 118, -1, self.zhunt_attack_damage * 10, "MOD_EXPLOSIVE" );
			self doDamage( self.health, blast, self, self, 0, "MOD_SUICIDE" );
			return true;
		case "spitter":
			if ( maps\mp\gametypes\_zhunt_ch1_melee::validTarget( victim ) )
			{
				mouth = self sourcePoint( "tag_mouth", 60 );
				// The windup set the facing. A target crossing behind the mouth
				// during the vomit animation cannot redirect a shot backwards.
				level thread spitFlight( self, mouth, point, self.zhunt_attack_damage );
			}
			break;
		case "hound":
			mouth = self sourcePoint( "tag_mouth_fx", 26 );
			self startTag( "breath", "tag_mouth_fx" );
			// Aim in elevation at the target selected at windup. Current body
			// yaw governs horizontal direction; dodging the cone avoids the hit.
			facing = anglesToForward( ( angles[0], self.angles[1], 0 ) );
			self hitGroup( mouth, facing, 245, 0.91, self.zhunt_attack_damage, "MOD_PROJECTILE", "burn" );
			break;
		case "goliath":
			self.zhunt_elite_swing = 1 - self.zhunt_elite_swing;
			facing = anglesToForward( ( 0, self.angles[1], 0 ) );
			response = undefined;
			if ( note == "smash" || self.zhunt_id == "3021" )
				response = note;
			if ( note == "smash" )
			{
				playFx( level.zhunt_elite_fx["smash"], self.origin + facing * 70 );
				self hitGroup( self.origin + ( 0, 0, 38 ), facing, 148, 0.46, self.zhunt_attack_damage, "MOD_MELEE", response );
			}
			else
				self hitGroup( self.origin + ( 0, 0, 38 ), facing, 150, 0.20, self.zhunt_attack_damage, "MOD_MELEE", response );
			break;
		}
	}
	wait( max( 0.05, duration - release ) );
	if ( kind == "hound" && self.health > 0 )
		self stopTag( "breath", "tag_mouth_fx" );
	self.zhunt_elite_next = getTime() + postDelay;
	self.safeToChangeScript = true;
	return true;
}

// A released glob travels independently of the caster's animation and does
// not home. Trace successive segments so a moving player can cross its path.
spitFlight( caster, start, aim, damage )
{
	dir = vectorNormalize( aim - start );
	playFx( level.zhunt_elite_fx["spit"], start, dir );
	glob = spawn( "script_model", start );
	glob setModel( "tag_origin" );
	glob.angles = vectorToAngles( dir );
	playFxOnTag( level.zhunt_elite_fx["glob"], glob, "tag_origin" );
	pos = start;
	struck = false;
	for ( step = 0; step < 25 && active() && isDefined( caster ); step++ )
	{
		next = pos + dir * 24;
		trace = bulletTrace( pos, next, true, caster );
		next = trace["position"];
		struck = trace["fraction"] < 1;
		// A chapter defense goal can be a non-solid scripted entity.
		if ( !struck && maps\mp\gametypes\_zhunt_ch1_melee::validTarget( level.zhunt_defend_target ) &&
			distanceSquared( next, level.zhunt_defend_target.origin ) < 24 * 24 )
			struck = true;
		glob moveTo( next, 0.05 );
		wait( 0.05 );
		pos = next;
		if ( struck )
			break;
	}
	stopFxOnTag( level.zhunt_elite_fx["glob"], glob, "tag_origin" );
	glob delete();
	if ( struck && active() && isDefined( caster ) )
	{
		// Offset toward the incident side before checking splash occlusion.
		impact = pos - dir * 3;
		playFx( level.zhunt_elite_fx["spit"], impact, dir * -1 );
		caster hitGroup( impact, dir, 52, -1, damage, "MOD_PROJECTILE_SPLASH", "spit" );
	}
}

onDeath()
{
	if ( !isDefined( self.zhunt_elite ) || isDefined( self.zhunt_elite_dead ) )
		return;
	self.zhunt_elite_dead = true;
	switch ( self.zhunt_elite )
	{
	case "runner":
		self stopLoopSound();
		self stopTag( "burn", "j_spineupper" );
		if ( active() && !isDefined( self.zhunt_elite_burst ) )
			playFx( level.zhunt_elite_fx["burst"], self.origin + ( 0, 0, 24 ) );
		break;
	case "smoker":
		self stopTag( "haze", "j_spineupper" );
		if ( active() )
			level thread deathSmoke( self.origin + ( 0, 0, 14 ) );
		break;
	case "spitter":
		level thread pukerDeath( self.origin, getAnimLength( self.zhunt_death ) * noteFraction( self.zhunt_death, "cloud" ) );
		break;
	case "hound":
		self stopTag( "breath", "tag_mouth_fx" );
		break;
	case "goliath":
		if ( self.zhunt_id == "3021" )
			self stopTag( "hammer", "tag_fx" );
		break;
	}
}

deathSmoke( origin )
{
	smoke = spawnFx( level.zhunt_elite_fx["smoke"], origin );
	codol_fxKillOnDelete( smoke );
	triggerFx( smoke );
	expire = getTime() + 4500;
	while ( active() && getTime() < expire )
	{
		foreach ( player in level.players )
		{
			if ( isDefined( player.zhunt_smoke_due ) && player.zhunt_smoke_due > getTime() )
				continue;
			if ( !smoke canHit( player, origin, ( 1, 0, 0 ), 128, -1 ) )
				continue;
			player.zhunt_smoke_due = getTime() + 1000;
			smoke maps\mp\gametypes\_zhunt_ch1_melee::dealHit( player, 5, "MOD_GAS", origin );
		}
		wait( 0.1 );
	}
	smoke delete();
}

pukerDeath( origin, delay )
{
	wait( delay );
	if ( active() )
		playFx( level.zhunt_elite_fx["puker_death"], origin );
}
