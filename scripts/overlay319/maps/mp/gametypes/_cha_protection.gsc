// From Ember Forge (EmberForge\managed\program\native\native-scripts.zip, maps/mp/gametypes/_cha_protection.gsc).
// Ember Forge project licence: LicenseRef-CODOL-Ember-NonCommercial-1.0 (this file carries no SPDX tag of its own);
// kept with attribution per the r1 Ember Forge reuse decision. Copied unchanged 2026-11-27.
// Spawn protection used by cha.gsc.
// CHA's respawn protection is independent of the selected perks. Use the
// shipped painkiller ring and endgame hit feedback, without granting combat-high.
init()
{
	precacheShader( "specialty_painkiller" );
	precacheShader( "combathigh_overlay" );
	level.chaDamageCallback = level.callbackPlayerDamage;
	level.callbackPlayerDamage = ::playerDamage;
	level thread onSpawn();
}

onSpawn()
{
	for ( ;; )
	{
		level waittill( "player_spawned", player );
		player startProtection();
	}
}

startProtection()
{
	self clearProtection();
	if ( self.sessionstate != "playing" || game["state"] == "postgame" )
		return;
	self.chaProtectionEnd = getTime() + 5000;

	yOffset = 112;
	iconSize = 32;
	if ( level.splitscreen )
	{
		yOffset = 56;
		iconSize = 21;
	}
	// These fixed-position elements need no _hud_util parent/children arrays.
	// Keep ownership on the player so repeated respawns do not grow uiParent.
	self.chaProtectionTimer = self centeredHud( yOffset );
	self.chaProtectionTimer.font = "hudsmall";
	self.chaProtectionTimer.fontScale = 1;
	self.chaProtectionTimer setTimer( 5 );
	self.chaProtectionTimer.archived = false;
	self.chaProtectionTimer.foreground = true;
	self.chaProtectionIcon = self centeredHud( yOffset - level.fontHeight / 2 - iconSize / 2 );
	self.chaProtectionIcon setShader( "specialty_painkiller", iconSize, iconSize );
	self.chaProtectionIcon.shader = "specialty_painkiller";
	self.chaProtectionIcon.archived = true;
	self.chaProtectionIcon.foreground = true;
	self.chaProtectionIcon.sort = 1;
	self.chaProtectionOverlay = newClientHudElem( self );
	self.chaProtectionOverlay.horzAlign = "fullscreen";
	self.chaProtectionOverlay.vertAlign = "fullscreen";
	self.chaProtectionOverlay.alignX = "left";
	self.chaProtectionOverlay.alignY = "top";
	self.chaProtectionOverlay setShader( "combathigh_overlay", 640, 480 );
	self.chaProtectionOverlay.sort = -10;
	self.chaProtectionOverlay.archived = true;
	self thread watchProtection( self.chaProtectionEnd );
}

centeredHud( y )
{
	elem = newClientHudElem( self );
	elem.horzAlign = "center_adjustable";
	elem.vertAlign = "middle";
	elem.alignX = "center";
	elem.alignY = "middle";
	elem.y = y;
	return elem;
}

watchProtection( endTime )
{
	self endon( "disconnect" ); // The engine releases this client's HUD on disconnect.
	self endon( "cha_protection_cleared" );
	fading = false;
	while ( isDefined( self.chaProtectionEnd ) && self.chaProtectionEnd == endTime )
	{
		remaining = endTime - getTime();
		if ( remaining <= 0 || self.health <= 0 || self.sessionstate != "playing" || game["state"] == "postgame" )
		{
			self clearProtection();
			return;
		}
		if ( !fading && remaining <= 2000 )
		{
			fading = true;
			self.chaProtectionTimer fadeOverTime( remaining / 1000.0 );
			self.chaProtectionTimer.alpha = 0;
			self.chaProtectionIcon fadeOverTime( remaining / 1000.0 );
			self.chaProtectionIcon.alpha = 0;
			self.chaProtectionOverlay fadeOverTime( remaining / 1000.0 );
			self.chaProtectionOverlay.alpha = 0;
		}
		wait 0.05;
	}
}

clearProtection()
{
	self.chaProtectionEnd = undefined;
	if ( isDefined( self.chaProtectionIcon ) )
		self.chaProtectionIcon destroy();
	if ( isDefined( self.chaProtectionTimer ) )
		self.chaProtectionTimer destroy();
	if ( isDefined( self.chaProtectionOverlay ) )
		self.chaProtectionOverlay destroy();
	self.chaProtectionIcon = undefined;
	self.chaProtectionTimer = undefined;
	self.chaProtectionOverlay = undefined;
	self notify( "cha_protection_cleared" );
}

isProtected()
{
	return isDefined( self.chaProtectionEnd ) && getTime() < self.chaProtectionEnd && self.health > 0 && self.sessionstate == "playing" && game["state"] != "postgame";
}

playerDamage( inflictor, attacker, damage, flags, meansOfDeath, weapon, point, direction, hitLoc, timeOffset )
{
	// Keep explicit suicide functional; ordinary incoming damage cannot consume
	// health or award hit/kill credit during the protection window.
	if ( meansOfDeath != "MOD_SUICIDE" && self isProtected() )
	{
		damager = attacker;
		if ( isDefined( attacker ) && isDefined( attacker.gunner ) )
			damager = attacker.gunner;
		if ( damage > 0 && isDefined( damager ) && isPlayer( damager ) && damager != self && damager.team != self.team )
		{
			// A development worker can distinguish a real blocked hit from a
			// missed shot without writing health or awarding combat credit.
			if ( getDvarInt( "codol_developmentTools" ) )
				codolprintln( "CHA;protection;blocked;" + self getEntityNumber() + ";" + damager getEntityNumber() + ";" + getTime() + ";" + damage + ";" + ( self.chaProtectionEnd - getTime() ) );
			if ( isDefined( damager.hud_damagefeedback ) )
				damager maps\mp\gametypes\_damagefeedback::updateDamageFeedback( "hitEndGame" );
		}
		return;
	}
	self [[level.chaDamageCallback]]( inflictor, attacker, damage, flags, meansOfDeath, weapon, point, direction, hitLoc, timeOffset );
}
