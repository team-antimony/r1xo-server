// Clean-room Survival Last Stand, Self-Revive, Co-op Revive, and Bleedout.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.survival_bleedout_time = 30.0;
	level.survival_revive_time = 3.5;
	level.survival_self_revive_time = 4.0;
	level.survival_revive_radius = 96;
}

standing()
{
	if ( !isDefined( self ) || !isAlive( self ) )
		return false;
	if ( isDefined( self.sessionstate ) && self.sessionstate != "playing" )
		return false;
	if ( isDefined( self.survival_downed ) && self.survival_downed )
		return false;
	return true;
}

nearby()
{
	if ( !self standing() || !isDefined( level.players ) )
		return undefined;
	best = undefined;
	bestDistSq = level.survival_revive_radius * level.survival_revive_radius;
	for ( i = 0; i < level.players.size; i++ )
	{
		p = level.players[ i ];
		if ( !isDefined( p ) || p == self )
			continue;
		if ( !isDefined( p.survival_downed ) || !p.survival_downed )
			continue;
		d = distanceSquared( self.origin, p.origin );
		if ( d <= bestDistSq )
		{
			bestDistSq = d;
			best = p;
		}
	}
	return best;
}

reviveProgressElem( x, y )
{
	elem = newClientHudElem( self );
	elem.horzAlign = "center";
	elem.vertAlign = "middle";
	elem.alignX = "center";
	elem.alignY = "middle";
	elem.x = x;
	elem.y = y;
	elem.archived = false;
	elem.hidewheninmenu = true;
	elem.foreground = true;
	return elem;
}

createReviveProgress( durationMs, isRevive, labelText )
{
	hud = spawnStruct();
	hud.bg = self reviveProgressElem( 0, 74 );
	hud.bg.sort = 10;
	hud.bg.color = ( 0, 0, 0 );
	hud.bg.alpha = 0.65;
	hud.bg setShader( "white", 124, 12 );

	hud.bar = self reviveProgressElem( -60, 74 );
	hud.bar.alignX = "left";
	hud.bar.sort = 11;
	hud.bar.color = ( 0.95, 0.85, 0.2 );
	if ( isDefined( isRevive ) && isRevive )
		hud.bar.color = ( 0.25, 0.9, 0.45 );
	hud.bar.alpha = 0.95;
	hud.bar setShader( "white", 1, 8 );
	durSec = durationMs / 1000.0;
	if ( durSec < 0.05 )
		durSec = 0.05;
	hud.bar scaleOverTime( durSec, 120, 8 );

	if ( isDefined( labelText ) )
	{
		hud.text = self reviveProgressElem( 0, 58 );
		hud.text.sort = 12;
		hud.text.font = "objective";
		hud.text.fontScale = 1.25;
		hud.text.color = ( 1, 1, 1 );
		hud.text.alpha = 1;
		hud.text setText( labelText );
	}
	return hud;
}

destroyReviveProgress( hud )
{
	if ( !isDefined( hud ) )
		return;
	if ( isDefined( hud.bg ) )
		hud.bg destroy();
	if ( isDefined( hud.bar ) )
		hud.bar destroy();
	if ( isDefined( hud.text ) )
		hud.text destroy();
}

playerReady()
{
	self.survival_downed = false;
	self.survival_bled_out = false;
	if ( !isDefined( self.survival_self_revive ) )
		self.survival_self_revive = true;
	self thread watchCoopRevive();
}

anyPlayerStanding()
{
	if ( !isDefined( level.players ) )
		return false;
	for ( i = 0; i < level.players.size; i++ )
	{
		p = level.players[ i ];
		if ( isDefined( p ) && p standing() )
			return true;
	}
	return false;
}

anyPlayerRevivable()
{
	if ( !isDefined( level.players ) )
		return false;
	for ( i = 0; i < level.players.size; i++ )
	{
		p = level.players[ i ];
		if ( !isDefined( p ) )
			continue;
		if ( p standing() )
			return true;
		if ( isDefined( p.survival_downed ) && p.survival_downed &&
			isDefined( p.survival_self_revive ) && p.survival_self_revive )
			return true;
	}
	return false;
}

checkTeamWipe()
{
	if ( level.gameEnded )
		return;
	if ( !anyPlayerRevivable() )
		level thread maps\mp\gametypes\_survival_match::endMatch( false );
}

enterDowned( eInflictor, eAttacker, sMeansOfDeath, sWeapon )
{
	if ( level.gameEnded || ( isDefined( self.survival_downed ) && self.survival_downed ) )
		return;

	self.survival_downed = true;
	self.health = 100;
	self.survival_saved_weapon = self getCurrentWeapon();
	self allowSprint( false );
	self allowJump( false );
	self setStance( "prone" );
	self setMoveSpeedScale( 0.25 );

	pistol = undefined;
	if ( codol_isWeaponMounted( "usp_mp" ) )
		pistol = "usp_mp";
	else if ( codol_isWeaponMounted( "beretta_mp" ) )
		pistol = "beretta_mp";
	if ( isDefined( pistol ) )
	{
		if ( !self hasWeapon( pistol ) )
			self giveWeapon( pistol );
		self giveMaxAmmo( pistol );
		self switchToWeapon( pistol );
	}

	self iprintlnbold( "DOWNED! Hold [F] to Self-Revive or wait for a teammate." );
	self thread bleedoutLoop();
	checkTeamWipe();
}

clearDownedHud()
{
	if ( isDefined( self.survival_downed_label ) )
	{
		self.survival_downed_label destroy();
		self.survival_downed_label = undefined;
	}
	if ( isDefined( self.survival_downed_timer ) )
	{
		self.survival_downed_timer destroy();
		self.survival_downed_timer = undefined;
	}
}

revivePlayer( reviver )
{
	if ( !isDefined( self.survival_downed ) || !self.survival_downed )
		return;
	self.survival_downed = false;
	self notify( "survival_revived" );
	self clearDownedHud();
	self.maxhealth = level.coop_player_health;
	self.health = self.maxhealth;
	self allowSprint( true );
	self allowJump( true );
	self setMoveSpeedScale( 1.0 );
	if ( isDefined( self.survival_saved_weapon ) && self.survival_saved_weapon != "" &&
		self hasWeapon( self.survival_saved_weapon ) )
		self switchToWeapon( self.survival_saved_weapon );
	if ( isDefined( reviver ) && reviver == self )
		self iprintlnbold( "Self-Revive complete!" );
	else
		self iprintlnbold( "Revived!" );
}

setupDownedHud()
{
	self clearDownedHud();
	self.survival_downed_label = self reviveProgressElem( 0, 26 );
	self.survival_downed_label.font = "objective";
	self.survival_downed_label.fontScale = 1.4;
	self.survival_downed_label.color = ( 1, 0.25, 0.2 );
	if ( isDefined( self.survival_self_revive ) && self.survival_self_revive )
		self.survival_downed_label setText( "DOWNED - HOLD [F] TO SELF-REVIVE" );
	else
		self.survival_downed_label setText( "DOWNED - BLEEDING OUT" );

	self.survival_downed_timer = self reviveProgressElem( 0, 44 );
	self.survival_downed_timer.font = "bigfixed";
	self.survival_downed_timer.fontScale = 1.25;
	self.survival_downed_timer.color = ( 1, 0.85, 0.25 );
	self.survival_downed_timer setValue( int( level.survival_bleedout_time ) );
}

finishBleedout()
{
	self.survival_downed = false;
	self.survival_bled_out = true;
	self.deaths++;
	self.sessionstate = "spectator";
	self.health = 0;
	self allowSprint( true );
	self allowJump( true );
	self setMoveSpeedScale( 1.0 );
	self iprintlnbold( "You bled out!" );
	checkTeamWipe();
}

bleedoutLoop()
{
	self endon( "disconnect" );
	self endon( "survival_revived" );
	level endon( "survival_over" );
	level endon( "game_ended" );

	self setupDownedHud();
	remaining = level.survival_bleedout_time;
	hold = 0.0;
	hud = undefined;
	while ( remaining > 0 && isDefined( self.survival_downed ) && self.survival_downed && !level.gameEnded )
	{
		if ( isDefined( self.survival_self_revive ) && self.survival_self_revive && self useButtonPressed() )
		{
			if ( !isDefined( hud ) )
				hud = self createReviveProgress( int( level.survival_self_revive_time * 1000 ), true );
			hold += 0.05;
			if ( hold >= level.survival_self_revive_time )
			{
				destroyReviveProgress( hud );
				self.survival_self_revive = false;
				self revivePlayer( self );
				return;
			}
		}
		else
		{
			destroyReviveProgress( hud );
			hud = undefined;
			hold = 0.0;
			remaining -= 0.05;
			if ( isDefined( self.survival_downed_timer ) )
				self.survival_downed_timer setValue( int( remaining + 0.99 ) );
		}
		wait( 0.05 );
	}
	destroyReviveProgress( hud );
	self clearDownedHud();

	if ( !level.gameEnded && isDefined( self.survival_downed ) && self.survival_downed )
		self finishBleedout();
}

watchCoopRevive()
{
	self endon( "disconnect" );
	level endon( "survival_over" );
	level endon( "game_ended" );

	hud = undefined;
	target = undefined;
	hold = 0.0;
	for ( ;; )
	{
		cand = self nearby();
		if ( isDefined( cand ) && self useButtonPressed() )
		{
			if ( !isDefined( target ) || target != cand )
			{
				destroyReviveProgress( hud );
				target = cand;
				hold = 0.0;
				dur = level.survival_revive_time;
				if ( self hasPerk( "specialty_medic" ) )
					dur = dur * 0.5;
				hud = self createReviveProgress( int( dur * 1000 ), true );
			}
			dur = level.survival_revive_time;
			if ( self hasPerk( "specialty_medic" ) )
				dur = dur * 0.5;
			hold += 0.05;
			if ( hold >= dur )
			{
				destroyReviveProgress( hud );
				hud = undefined;
				cand revivePlayer( self );
				target = undefined;
				hold = 0.0;
			}
		}
		else if ( isDefined( hud ) )
		{
			destroyReviveProgress( hud );
			hud = undefined;
			target = undefined;
			hold = 0.0;
		}
		wait( 0.05 );
	}
}
