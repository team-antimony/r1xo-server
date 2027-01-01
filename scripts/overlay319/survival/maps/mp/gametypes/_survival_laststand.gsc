// Clean-room Survival Last Stand, Self-Revive, Co-op Revive, Downed VFX, and Bleedout.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.survival_bleedout_time = 30.0;
	level.survival_revive_time = 3.5;
	level.survival_self_revive_time = 0.75;
	level.survival_self_revive_cost = 1000;
	level.survival_revive_radius = 96;

	// Precompose downed pistols at level init so their 3.19 composed slots are
	// already announced in the initial gamestate before any player goes down.
	level.survival_downed_pistol = "";
	if ( codol_isWeaponMounted( "usp_mp" ) )
		level.survival_downed_pistol = codol_getDefaultWeapon( "usp_mp" );
	else if ( codol_isWeaponMounted( "beretta_mp" ) )
		level.survival_downed_pistol = codol_getDefaultWeapon( "beretta_mp" );
	if ( level.survival_downed_pistol != "" )
		precacheItem( level.survival_downed_pistol );

	precacheShellShock( "damage_mp" );
	precacheShader( "specialty_painkiller" );
	precacheMenu( "respawnpopupmenurevive" );
	precacheString( &"SPLASHES_DOWNED" );
	precacheString( &"MPUI_BLEEDING_OUT" );
	precacheString( &"MPUI_BEING_REVIVED" );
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
	elem.hidewheninmenu = false;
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
	if ( !isDefined( self.survival_tokens_spent ) )
		self.survival_tokens_spent = 0;
	if ( !isDefined( self.survival_self_revives ) )
		self.survival_self_revives = 1;
	self.survival_self_revive = ( self.survival_self_revives > 0 );
	self thread watchCoopRevive();
}

reviveTokenCount()
{
	count = self codol_getTokenCount( 50000 );
	if ( !isDefined( count ) || count < 0 )
		return 0;
	return int( count );
}

pushReviveTokenUi()
{
	if ( isDefined( self.isbot ) && self.isbot )
		return;
	spent = 0;
	if ( isDefined( self.survival_tokens_spent ) )
		spent = self.survival_tokens_spent;
	ordinary = self reviveTokenCount();
	if ( isDefined( self.survival_self_revives ) && self.survival_self_revives > 0 )
		ordinary += self.survival_self_revives;
	tokInfo = spent + "," + ordinary + ",0,99,1,1,1";
	self setClientDvar( "ui_tok_info", tokInfo );
}

canSelfRevive()
{
	if ( isDefined( self.survival_self_revives ) && self.survival_self_revives > 0 )
		return true;
	if ( self reviveTokenCount() > 0 )
		return true;
	if ( isDefined( self.survival_cash ) && self.survival_cash >= level.survival_self_revive_cost )
		return true;
	return false;
}

consumeSelfRevive()
{
	if ( isDefined( self.survival_self_revives ) && self.survival_self_revives > 0 )
	{
		self.survival_self_revives--;
		self.survival_self_revive = ( self.survival_self_revives > 0 );
		self pushReviveTokenUi();
		return true;
	}
	if ( self reviveTokenCount() > 0 && self maps\mp\gametypes\_survival::survival_try_consume_respawn_token() )
	{
		if ( !isDefined( self.survival_tokens_spent ) )
			self.survival_tokens_spent = 0;
		self.survival_tokens_spent++;
		self pushReviveTokenUi();
		return true;
	}
	if ( isDefined( self.survival_cash ) && self.survival_cash >= level.survival_self_revive_cost )
	{
		self.survival_cash -= level.survival_self_revive_cost;
		self codol_publishSurvivalWallet( self.survival_cash, -1 );
		self maps\mp\gametypes\_survival::updateCornerCash();
		return true;
	}
	return false;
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
		if ( isDefined( p.survival_downed ) && p.survival_downed && p canSelfRevive() )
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

saveInventory()
{
	inv = spawnStruct();
	inv.current = self getCurrentWeapon();
	inv.weapons = [];
	inv.clips = [];
	inv.stocks = [];
	list = self getWeaponsListAll();
	if ( !isDefined( list ) )
		return inv;
	for ( i = 0; i < list.size; i++ )
	{
		w = list[ i ];
		if ( !isDefined( w ) || w == "" || w == "none" )
			continue;
		idx = inv.weapons.size;
		inv.weapons[ idx ] = w;
		inv.clips[ idx ] = self getWeaponAmmoClip( w );
		inv.stocks[ idx ] = self getWeaponAmmoStock( w );
	}
	return inv;
}

restoreInventory( inv )
{
	self takeAllWeapons();
	if ( !isDefined( inv ) || !isDefined( inv.weapons ) || inv.weapons.size == 0 )
		return;
	firstPrimary = undefined;
	for ( i = 0; i < inv.weapons.size; i++ )
	{
		w = inv.weapons[ i ];
		if ( !isDefined( w ) || w == "" || w == "none" )
			continue;
		self giveWeapon( w );
		if ( isDefined( inv.clips[ i ] ) )
			self setWeaponAmmoClip( w, inv.clips[ i ] );
		if ( isDefined( inv.stocks[ i ] ) )
			self setWeaponAmmoStock( w, inv.stocks[ i ] );
		if ( !isDefined( firstPrimary ) )
			firstPrimary = w;
	}
	target = inv.current;
	if ( !isDefined( target ) || target == "" || target == "none" || !self hasWeapon( target ) )
		target = firstPrimary;
	if ( isDefined( target ) && target != "" && self hasWeapon( target ) )
	{
		self setSpawnWeapon( target );
		self switchToWeapon( target );
	}
}

applyDownedVfx()
{
	self visionSetNakedForPlayer( "cheat_bw", 0.35 );
	self setBlurForPlayer( 3.5, 0.35 );
	self shellShock( "damage_mp", 1.2 );

	if ( isDefined( self.survival_downed_vignette ) )
		self.survival_downed_vignette destroy();
	vig = newClientHudElem( self );
	vig.horzAlign = "fullscreen";
	vig.vertAlign = "fullscreen";
	vig.x = 0;
	vig.y = 0;
	vig.sort = 1;
	vig.archived = false;
	vig.hidewheninmenu = true;
	vig.foreground = false;
	vig.color = ( 0.72, 0.06, 0.06 );
	vig.alpha = 0.22;
	vig setShader( "white", 640, 480 );
	self.survival_downed_vignette = vig;
}

clearDownedVfx()
{
	restoreVision = getDvar( "mapname" );
	if ( isDefined( level.coop_vision ) && level.coop_vision != "" )
		restoreVision = level.coop_vision;
	self visionSetNakedForPlayer( restoreVision, 0.25 );
	self setBlurForPlayer( 0, 0.25 );
	if ( isDefined( self.survival_downed_vignette ) )
	{
		self.survival_downed_vignette destroy();
		self.survival_downed_vignette = undefined;
	}
}

pickBackpackPistol( inv )
{
	if ( !isDefined( inv ) || !isDefined( inv.weapons ) )
		return "";
	for ( i = 0; i < inv.weapons.size; i++ )
	{
		w = inv.weapons[ i ];
		if ( !isDefined( w ) || w == "" || w == "none" )
			continue;
		base = codol_getWeaponBaseName( w );
		if ( !isDefined( base ) || base == "" )
			base = w;
		if ( base == "usp_mp" || base == "beretta_mp" || base == "m9_mp" ||
			base == "deserteagle_mp" || base == "coltanaconda_mp" ||
			base == "fnfiveseven_mp" || base == "glock_mp" || base == "magnumncm_mp" )
			return w;
	}
	return "";
}

enterDowned( eInflictor, eAttacker, sMeansOfDeath, sWeapon )
{
	if ( level.gameEnded || ( isDefined( self.survival_downed ) && self.survival_downed ) )
		return;

	self clearReviveProtection();
	self.survival_downed = true;
	self.ignoreme = true;
	self setDontTarget( true );
	self.health = 100;
	self.survival_saved_inv = self saveInventory();

	// Enter true native PM_LASTSTAND (pm_type 7, eye height 22, ground crawl).
	self codol_enterLastStand();
	self disableOffhandWeapons();
	self allowAds( false );
	self allowSprint( false );
	self allowJump( false );
	self setMoveSpeedScale( 0.25 );

	self takeAllWeapons();
	pistol = pickBackpackPistol( self.survival_saved_inv );
	if ( pistol == "" )
	{
		if ( isDefined( level.survival_downed_pistol ) && level.survival_downed_pistol != "" )
			pistol = level.survival_downed_pistol;
		else if ( codol_isWeaponMounted( "usp_mp" ) )
			pistol = codol_getDefaultWeapon( "usp_mp" );
		else if ( codol_isWeaponMounted( "beretta_mp" ) )
			pistol = codol_getDefaultWeapon( "beretta_mp" );
	}

	if ( pistol != "" )
	{
		self giveWeapon( pistol );
		self setWeaponAmmoClip( pistol, 12 );
		self giveMaxAmmo( pistol );
		self setSpawnWeapon( pistol );
		self switchToWeapon( pistol );
	}

	self applyDownedVfx();
	self thread bleedoutLoop();
	self thread cleanupOnMatchEnd();
	checkTeamWipe();
}

cleanupOnMatchEnd()
{
	self endon( "disconnect" );
	self endon( "survival_revived" );
	level waittill( "game_ended" );
	self clearDownedHud();
	self clearDownedVfx();
}

clearDownedHud()
{
	self closeMenu( "respawnpopupmenurevive" );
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

startReviveProtection( isRampage )
{
	self clearReviveProtection();
	durMs = 5000;
	if ( isDefined( isRampage ) && isRampage )
		durMs = 15000;
	self.survival_revive_grace_until = getTime() + durMs;
	if ( isDefined( self.isbot ) && self.isbot )
		return;

	icon = self reviveProgressElem( 0, 148 );
	icon.hidewheninmenu = true;
	icon setShader( "specialty_painkiller", 28, 28 );
	self.r1xo_revive_prot_icon = icon;

	tmr = self reviveProgressElem( 0, 174 );
	tmr.hidewheninmenu = true;
	tmr.font = "hudbig";
	tmr.fontScale = 0.6;
	tmr.color = ( 0.35, 0.90, 1.0 );
	tmr setTimer( durMs / 1000.0 );
	self.r1xo_revive_prot_timer = tmr;

	self thread watchReviveProtectionExpiry();
}

watchReviveProtectionExpiry()
{
	self endon( "disconnect" );
	self endon( "r1xo_revive_prot_cleared" );
	while ( !level.gameEnded && isDefined( self.survival_revive_grace_until ) && getTime() < self.survival_revive_grace_until )
		wait( 0.1 );
	self clearReviveProtection();
}

clearReviveProtection()
{
	self notify( "r1xo_revive_prot_cleared" );
	self.survival_revive_grace_until = undefined;
	if ( isDefined( self.r1xo_revive_prot_icon ) )
	{
		self.r1xo_revive_prot_icon destroy();
		self.r1xo_revive_prot_icon = undefined;
	}
	if ( isDefined( self.r1xo_revive_prot_timer ) )
	{
		self.r1xo_revive_prot_timer destroy();
		self.r1xo_revive_prot_timer = undefined;
	}
}

revivePlayer( reviver, isRampage )
{
	if ( !isDefined( self.survival_downed ) || !self.survival_downed )
		return;
	self.survival_downed = false;
	self.ignoreme = false;
	self setDontTarget( false );
	self notify( "survival_revived" );
	self clearDownedHud();
	self clearDownedVfx();
	self laststandrevive();
	self startReviveProtection( isRampage );
	self.maxhealth = level.coop_player_health;
	self.health = self.maxhealth;
	self enableOffhandWeapons();
	self allowAds( true );
	self allowSprint( true );
	self allowJump( true );
	self setMoveSpeedScale( 1.0 );
	if ( isDefined( self.survival_saved_inv ) )
	{
		self restoreInventory( self.survival_saved_inv );
		self.survival_saved_inv = undefined;
	}
	if ( isDefined( isRampage ) && isRampage )
	{
		weapons = self getWeaponsListAll();
		if ( isDefined( weapons ) )
		{
			for ( i = 0; i < weapons.size; i++ )
				if ( isDefined( weapons[ i ] ) && weapons[ i ] != "" && weapons[ i ] != "none" )
					self giveMaxAmmo( weapons[ i ] );
		}
	}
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
	self.survival_downed_label.fontScale = 1.6;
	self.survival_downed_label.color = ( 1, 0.25, 0.2 );
	self.survival_downed_label setText( &"SPLASHES_DOWNED" );

	self.survival_downed_timer = self reviveProgressElem( 0, 44 );
	self.survival_downed_timer.font = "objective";
	self.survival_downed_timer.fontScale = 1.45;
	self.survival_downed_timer.color = ( 1.0, 0.85, 0.20 );
	self.survival_downed_timer.label = &"MPUI_BLEEDING_OUT";
	self.survival_downed_timer setValue( int( level.survival_bleedout_time ) );

	if ( !( isDefined( self.isbot ) && self.isbot ) )
	{
		self pushReviveTokenUi();
		self openMenuNoMouse( "respawnpopupmenurevive" );
	}
}

finishBleedout()
{
	self.survival_downed = false;
	self.ignoreme = false;
	self setDontTarget( false );
	self.survival_bled_out = true;
	self clearDownedHud();
	self clearDownedVfx();
	self laststandrevive();
	self.deaths++;
	self.health = 0;
	self enableOffhandWeapons();
	self allowAds( true );
	self allowSprint( true );
	self allowJump( true );
	self setMoveSpeedScale( 1.0 );
	if ( anyPlayerRevivable() )
	{
		self.sessionstate = "spectator";
		self iprintlnbold( "You bled out!" );
		self thread watchSpectatorTokenRedeploy();
	}
	checkTeamWipe();
}

watchSpectatorTokenRedeploy()
{
	self endon( "disconnect" );
	self endon( "spawned_player" );
	level endon( "survival_over" );
	level endon( "game_ended" );

	if ( isDefined( self.isbot ) && self.isbot )
		return;

	self pushReviveTokenUi();
	self openMenuNoMouse( "respawnpopupmenurevive" );
	self thread watchSpectatorTokenMenu();

	hold = 0.0;
	while ( !level.gameEnded && isDefined( self.survival_bled_out ) && self.survival_bled_out )
	{
		req = isDefined( self.r1xo_spec_redeploy_req ) && self.r1xo_spec_redeploy_req;
		if ( !req && self canSelfRevive() && self useButtonPressed() )
		{
			hold += 0.05;
			if ( hold >= level.survival_self_revive_time )
				req = true;
		}
		else if ( !req )
		{
			hold = 0.0;
		}
		if ( req && self canSelfRevive() && self consumeSelfRevive() )
		{
			self.r1xo_spec_redeploy_req = false;
			self.survival_bled_out = false;
			self closeMenu( "respawnpopupmenurevive" );
			self maps\mp\gametypes\_coopmode::spawnPlayer();
			if ( isDefined( self.survival_saved_inv ) )
			{
				self restoreInventory( self.survival_saved_inv );
				self.survival_saved_inv = undefined;
			}
			self startReviveProtection( false );
			return;
		}
		self.r1xo_spec_redeploy_req = false;
		wait( 0.05 );
	}
	self closeMenu( "respawnpopupmenurevive" );
}

watchSpectatorTokenMenu()
{
	self endon( "disconnect" );
	self endon( "spawned_player" );
	level endon( "survival_over" );
	level endon( "game_ended" );
	for ( ;; )
	{
		self waittill( "menuresponse", menu, response );
		if ( !( isDefined( self.survival_bled_out ) && self.survival_bled_out ) )
			return;
		if ( isDefined( response ) && ( response == "use_token" || response == "use_rampage_token" ) )
			self.r1xo_spec_redeploy_req = true;
	}
}

pulseDownedVignette( pulseTick )
{
	if ( !isDefined( self.survival_downed_vignette ) )
		return;
	if ( pulseTick % 16 == 0 )
	{
		self.survival_downed_vignette fadeOverTime( 0.4 );
		self.survival_downed_vignette.alpha = 0.28;
	}
	else if ( pulseTick % 16 == 8 )
	{
		self.survival_downed_vignette fadeOverTime( 0.4 );
		self.survival_downed_vignette.alpha = 0.14;
	}
}

watchReviveTokenMenuResponse()
{
	self endon( "disconnect" );
	self endon( "survival_revived" );
	self endon( "survival_bleedout_done" );
	level endon( "survival_over" );
	level endon( "game_ended" );

	for ( ;; )
	{
		self waittill( "menuresponse", menu, response );
		if ( !isDefined( self.survival_downed ) || !self.survival_downed )
			return;
		if ( isDefined( response ) && ( response == "use_token" || response == "use_rampage_token" ) )
		{
			self.survival_token_menu_requested = true;
			self.survival_token_menu_rampage = ( response == "use_rampage_token" );
		}
	}
}

tryMenuRevive( hud )
{
	if ( !self canSelfRevive() || !( isDefined( self.survival_token_menu_requested ) && self.survival_token_menu_requested ) )
		return false;
	isRampage = isDefined( self.survival_token_menu_rampage ) && self.survival_token_menu_rampage;
	self.survival_token_menu_requested = false;
	self.survival_token_menu_rampage = false;
	if ( !self consumeSelfRevive() )
		return false;
	destroyReviveProgress( hud );
	self notify( "survival_bleedout_done" );
	self revivePlayer( self, isRampage );
	return true;
}

bleedoutLoop()
{
	self endon( "disconnect" );
	self endon( "survival_revived" );
	level endon( "survival_over" );
	level endon( "game_ended" );

	self.survival_token_menu_requested = false;
	self setupDownedHud();
	self thread watchReviveTokenMenuResponse();
	remaining = level.survival_bleedout_time;
	lastSec = int( remaining );
	pulseTick = 0;
	hold = 0.0;
	hud = undefined;
	while ( remaining > 0 && isDefined( self.survival_downed ) && self.survival_downed && !level.gameEnded )
	{
		pulseTick++;
		self pulseDownedVignette( pulseTick );
		if ( self tryMenuRevive( hud ) )
			return;
		if ( self canSelfRevive() && self useButtonPressed() )
		{
			if ( !isDefined( hud ) )
				hud = self createReviveProgress( int( level.survival_self_revive_time * 1000 ), true, &"MPUI_BEING_REVIVED" );
			hold += 0.05;
			if ( hold >= level.survival_self_revive_time && self consumeSelfRevive() )
			{
				destroyReviveProgress( hud );
				self notify( "survival_bleedout_done" );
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
			sec = int( remaining + 0.99 );
			if ( sec != lastSec && isDefined( self.survival_downed_timer ) )
			{
				lastSec = sec;
				self.survival_downed_timer setValue( sec );
			}
		}
		wait( 0.05 );
	}
	destroyReviveProgress( hud );
	self clearDownedHud();
	self notify( "survival_bleedout_done" );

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
