// CHA respawn shield: five seconds of protection after a spawn, independent of
// perks. The shipped painkiller icon and combat-high screen tint are reused;
// no combat-high stat is granted.
//
// Independent overlay implementation from the mode's observable rules.
// SPDX-License-Identifier: AGPL-3.0-or-later
init()
{
	precacheShader( "specialty_painkiller" );
	precacheShader( "combathigh_overlay" );
	level.chaGuardPreviousDamage = level.callbackPlayerDamage;
	level.callbackPlayerDamage = ::onGuardDamage;
	level thread watchSpawns();
}

watchSpawns()
{
	for ( ;; )
	{
		level waittill( "player_spawned", player );
		player beginGuard();
	}
}

beginGuard()
{
	self stopGuard();
	if ( self.sessionstate != "playing" || game["state"] == "postgame" )
		return;
	self.chaGuardEnd = getTime() + 5000;

	top = 112;
	iconSize = 32;
	if ( level.splitscreen )
	{
		top = 56;
		iconSize = 21;
	}
	// Own these elements on the player: repeated respawns replace them instead
	// of accumulating children under a shared HUD parent.
	self.chaGuardTimer = self guardHud( top );
	self.chaGuardTimer.font = "hudsmall";
	self.chaGuardTimer.fontScale = 1;
	self.chaGuardTimer setTimer( 5 );
	self.chaGuardTimer.archived = false;
	self.chaGuardTimer.foreground = true;

	self.chaGuardIcon = self guardHud( top - level.fontHeight / 2 - iconSize / 2 );
	self.chaGuardIcon setShader( "specialty_painkiller", iconSize, iconSize );
	self.chaGuardIcon.shader = "specialty_painkiller";
	self.chaGuardIcon.archived = true;
	self.chaGuardIcon.foreground = true;
	self.chaGuardIcon.sort = 1;

	self.chaGuardOverlay = newClientHudElem( self );
	self.chaGuardOverlay.horzAlign = "fullscreen";
	self.chaGuardOverlay.vertAlign = "fullscreen";
	self.chaGuardOverlay.alignX = "left";
	self.chaGuardOverlay.alignY = "top";
	self.chaGuardOverlay setShader( "combathigh_overlay", 640, 480 );
	self.chaGuardOverlay.sort = -10;
	self.chaGuardOverlay.archived = true;
	self thread watchGuard( self.chaGuardEnd );
}

guardHud( y )
{
	elem = newClientHudElem( self );
	elem.horzAlign = "center_adjustable";
	elem.vertAlign = "middle";
	elem.alignX = "center";
	elem.alignY = "middle";
	elem.y = y;
	return elem;
}

watchGuard( endTime )
{
	self endon( "disconnect" );
	self endon( "cha_protection_cleared" );
	fadeStarted = false;
	while ( isDefined( self.chaGuardEnd ) && self.chaGuardEnd == endTime )
	{
		left = endTime - getTime();
		if ( left <= 0 || self.health <= 0 || self.sessionstate != "playing" || game["state"] == "postgame" )
		{
			self stopGuard();
			return;
		}
		if ( !fadeStarted && left <= 2000 )
		{
			fadeStarted = true;
			self.chaGuardTimer fadeOverTime( left / 1000.0 );
			self.chaGuardTimer.alpha = 0;
			self.chaGuardIcon fadeOverTime( left / 1000.0 );
			self.chaGuardIcon.alpha = 0;
			self.chaGuardOverlay fadeOverTime( left / 1000.0 );
			self.chaGuardOverlay.alpha = 0;
		}
		wait 0.05;
	}
}

stopGuard()
{
	self.chaGuardEnd = undefined;
	if ( isDefined( self.chaGuardIcon ) )
		self.chaGuardIcon destroy();
	if ( isDefined( self.chaGuardTimer ) )
		self.chaGuardTimer destroy();
	if ( isDefined( self.chaGuardOverlay ) )
		self.chaGuardOverlay destroy();
	self.chaGuardIcon = undefined;
	self.chaGuardTimer = undefined;
	self.chaGuardOverlay = undefined;
	self notify( "cha_protection_cleared" );
}

isGuarded()
{
	return isDefined( self.chaGuardEnd ) && getTime() < self.chaGuardEnd &&
		self.health > 0 && self.sessionstate == "playing" && game["state"] != "postgame";
}

onGuardDamage( inflictor, attacker, damage, flags, meansOfDeath, weapon, point, direction, hitLoc, timeOffset )
{
	// Suicides stay functional; other incoming damage during the shield is
	// discarded without health loss or hit/kill credit.
	if ( meansOfDeath != "MOD_SUICIDE" && self isGuarded() )
	{
		source = attacker;
		if ( isDefined( attacker ) && isDefined( attacker.gunner ) )
			source = attacker.gunner;
		if ( damage > 0 && isDefined( source ) && isPlayer( source ) && source != self && source.team != self.team )
		{
			if ( getDvarInt( "codol_developmentTools" ) )
				codolprintln( "CHA;protection;blocked;" + self getEntityNumber() + ";" + source getEntityNumber() + ";" + getTime() + ";" + damage + ";" + ( self.chaGuardEnd - getTime() ) );
			if ( isDefined( source.hud_damagefeedback ) )
				source maps\mp\gametypes\_damagefeedback::updateDamageFeedback( "hitEndGame" );
		}
		return;
	}
	self [[ level.chaGuardPreviousDamage ]]( inflictor, attacker, damage, flags, meansOfDeath, weapon, point, direction, hitLoc, timeOffset );
}
