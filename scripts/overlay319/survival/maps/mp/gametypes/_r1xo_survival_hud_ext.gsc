// Clean-room Survival Body Armor HUD, Enemy Radar Blips, and Scavenger Drops.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	precacheShader( "specialty_armorvest" );
	precacheShader( "compassping_enemyfiring" );
	level.r1xo_scavenger_model = "";
	if ( codol_isModelMounted( "weapon_scavenger_grenadebag" ) )
	{
		precacheModel( "weapon_scavenger_grenadebag" );
		level.r1xo_scavenger_model = "weapon_scavenger_grenadebag";
	}
	else if ( codol_isModelMounted( "com_plasticcase_friendly" ) )
	{
		precacheModel( "com_plasticcase_friendly" );
		level.r1xo_scavenger_model = "com_plasticcase_friendly";
	}
	level thread radarSweepLoop();
}

initArmorHud()
{
	if ( !isDefined( self.survival_armor ) )
		self.survival_armor = 0;
	if ( isDefined( self.isbot ) && self.isbot )
		return;

	if ( !isDefined( self.r1xo_armor_icon ) )
	{
		icon = newClientHudElem( self );
		icon.horzAlign = "left";
		icon.vertAlign = "bottom";
		icon.alignX = "left";
		icon.alignY = "bottom";
		icon.x = 18;
		icon.y = -62;
		icon.archived = false;
		icon.hidewheninmenu = true;
		icon.foreground = true;
		icon.color = ( 0.45, 0.85, 1.0 );
		icon setShader( "specialty_armorvest", 18, 18 );
		icon.alpha = 0;
		self.r1xo_armor_icon = icon;
	}
	if ( !isDefined( self.r1xo_armor_val ) )
	{
		val = newClientHudElem( self );
		val.horzAlign = "left";
		val.vertAlign = "bottom";
		val.alignX = "left";
		val.alignY = "bottom";
		val.x = 40;
		val.y = -64;
		val.font = "hudsmall";
		val.fontScale = 1.0;
		val.color = ( 0.45, 0.85, 1.0 );
		val.archived = false;
		val.hidewheninmenu = true;
		val.foreground = true;
		val.alpha = 0;
		val setValue( 0 );
		self.r1xo_armor_val = val;
	}
	self updateArmorHud();
}

updateArmorHud()
{
	if ( !isDefined( self.survival_armor ) )
		self.survival_armor = 0;
	amt = int( max( 0, self.survival_armor ) );
	if ( isDefined( self.r1xo_armor_icon ) )
	{
		if ( amt > 0 )
			self.r1xo_armor_icon.alpha = 0.95;
		else
			self.r1xo_armor_icon.alpha = 0;
	}
	if ( isDefined( self.r1xo_armor_val ) )
	{
		self.r1xo_armor_val setValue( amt );
		if ( amt > 0 )
			self.r1xo_armor_val.alpha = 0.95;
		else
			self.r1xo_armor_val.alpha = 0;
	}
}

// Absorbs incoming damage into self.survival_armor before health.
// Returns the remaining unabsorbed damage.
absorbArmorDamage( iDamage )
{
	if ( !isDefined( iDamage ) || iDamage <= 0 )
		return 0;
	if ( !isDefined( self.survival_armor ) || self.survival_armor <= 0 )
		return iDamage;
	absorbed = int( min( self.survival_armor, iDamage ) );
	self.survival_armor -= absorbed;
	if ( self.survival_armor < 0 )
		self.survival_armor = 0;
	self updateArmorHud();
	return iDamage - absorbed;
}

radarSweepLoop()
{
	level endon( "game_ended" );
	level endon( "survival_over" );

	for ( ;; )
	{
		wait( 4.0 );
		if ( !isDefined( level.survival_live ) || level.survival_remaining <= 0 )
			continue;
		alwaysShow = ( level.survival_remaining <= 4 ) || ( isDefined( level.survival_plus_radar ) && level.survival_plus_radar );
		foreach ( enemy in level.survival_live )
		{
			if ( !isDefined( enemy ) || !isAlive( enemy ) )
				continue;
			if ( isDefined( enemy.survival_is_aircraft ) && enemy.survival_is_aircraft )
				continue;
			if ( alwaysShow )
			{
				enemy maps\mp\gametypes\_survival::addRadar( "compassping_enemyfiring", false );
			}
			else
			{
				enemy thread pulseEnemyRadar( 1.5 );
			}
		}
	}
}

revealOnShot()
{
	if ( !isDefined( self ) || !isAlive( self ) )
		return;
	self thread pulseEnemyRadar( 2.5 );
}

pulseEnemyRadar( duration )
{
	self notify( "r1xo_radar_pulse" );
	self endon( "r1xo_radar_pulse" );
	self endon( "death" );
	level endon( "game_ended" );
	level endon( "survival_over" );

	self maps\mp\gametypes\_survival::addRadar( "compassping_enemyfiring", false );
	wait( duration );
	if ( isDefined( self ) && isAlive( self ) && level.survival_remaining > 4 && !( isDefined( level.survival_plus_radar ) && level.survival_plus_radar ) )
		self maps\mp\gametypes\_survival::removeRadar();
}

maybeDropScavenger( origin, attacker )
{
	if ( !isDefined( origin ) || level.r1xo_scavenger_model == "" )
		return;
	chance = 4;
	if ( isDefined( attacker ) && isPlayer( attacker ) && attacker hasPerk( "specialty_scavenger" ) )
		chance = 2;
	if ( randomInt( chance ) != 0 )
		return;

	dropPos = origin + ( 0, 0, 8 );
	trace = bulletTrace( origin + ( 0, 0, 24 ), origin - ( 0, 0, 64 ), false, undefined );
	if ( trace[ "fraction" ] < 1 )
		dropPos = trace[ "position" ] + ( 0, 0, 4 );

	bag = spawn( "script_model", dropPos );
	bag setModel( level.r1xo_scavenger_model );
	bag thread watchScavengerPickup();
}

findScavengerPicker()
{
	if ( !isDefined( level.players ) )
		return undefined;
	for ( i = 0; i < level.players.size; i++ )
	{
		p = level.players[ i ];
		if ( !isDefined( p ) || !p maps\mp\gametypes\_survival::combatStanding() )
			continue;
		if ( distanceSquared( p.origin, self.origin ) <= 52 * 52 )
			return p;
	}
	return undefined;
}

watchScavengerPickup()
{
	level endon( "game_ended" );
	level endon( "survival_over" );

	deadline = getTime() + 25000;
	while ( isDefined( self ) && getTime() < deadline )
	{
		picker = self findScavengerPicker();
		if ( isDefined( picker ) )
		{
			picker refillScavengerAmmo();
			self delete();
			return;
		}
		wait( 0.15 );
	}
	if ( isDefined( self ) )
		self delete();
}

refillScavengerAmmo()
{
	weapons = self getWeaponsListPrimaries();
	if ( !isDefined( weapons ) )
		return;
	refilled = false;
	for ( i = 0; i < weapons.size; i++ )
	{
		w = weapons[ i ];
		if ( !isDefined( w ) || w == "" || w == "none" )
			continue;
		clip = weaponClipSize( w );
		if ( !isDefined( clip ) || clip <= 0 )
			clip = 30;
		cur = self getWeaponAmmoStock( w );
		maxStock = weaponMaxAmmo( w );
		if ( !isDefined( maxStock ) || maxStock <= 0 )
			maxStock = clip * 4;
		nextStock = int( min( maxStock, cur + clip ) );
		if ( nextStock > cur )
		{
			self setWeaponAmmoStock( w, nextStock );
			refilled = true;
		}
	}
	if ( refilled )
		self playLocalSound( "scavenger_pack_pickup" );
}
