// Modified for r1xo-server (2026-12-31): guard Kingpin composed weapons and nuke_mp with codol_isWeaponMounted so Survival Plus boots cleanly on all maps.
// Modified for r1xo-server (2026-12): guard optional survival models with codol_isModelMounted and drop MP-only killstreakTable lookup.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.killstreakFuncs["juggernaut_kingpin"] = ::useKingpin;
	level.killstreakFuncs["emp"] = ::useEmp;
	level.killstreakFuncs["nuke"] = ::useNuke;
	level.survival_kingpin_weapons = [];
	// Use mounted heavy weapons precomposed for 3.19 so Survival Plus boots cleanly on all maps.
	if ( codol_isWeaponMounted( "m240_mp" ) )
		level.survival_kingpin_weapons[level.survival_kingpin_weapons.size] = codol_getDefaultWeapon( "m240_mp" );
	if ( codol_isWeaponMounted( "mg4blops_mp" ) )
		level.survival_kingpin_weapons[level.survival_kingpin_weapons.size] = codol_getDefaultWeapon( "mg4blops_mp" );
	foreach ( weapon in level.survival_kingpin_weapons )
		precacheItem( weapon );
	if ( codol_isModelMounted( "c_kp_juggernaut_tf_00" ) )
		precacheModel( "c_kp_juggernaut_tf_00" );
	if ( codol_isModelMounted( "viewhands_player_kp_juggernaut_tf" ) )
		precacheModel( "viewhands_player_kp_juggernaut_tf" );
	precacheModel( "tag_origin" );
	precacheShader( "kingpin_overlay" );
	if ( codol_isWeaponMounted( "nuke_mp" ) )
		precacheItem( "nuke_mp" );
	level thread watchNukeCountdown();
	level thread cleanupSupportOnGameEnd();
	level.survival_plus_emp_flash = loadFX( "explosions/emp_flash_mp" );
	level.survival_plus_nuke_flash = loadFX( "explosions/player_death_nuke_flash" );
}

useKingpin( lifeId, kID )
{
	return self equipKingpin();
}

useEmp( lifeId, kID )
{
	if ( !self maps\mp\gametypes\_survival_laststand::standing() )
		return false;
	broadcastStreak( "used_emp", self );
	playSupportSound( "emp_activate" );
	level thread playSupportSound( "uk_1mc_use_emp", 0.2 );
	level thread empVision();
	flash( level.survival_plus_emp_flash, true );
	if ( isDefined( level.survival_plus_emp_devices ) )
		[[ level.survival_plus_emp_devices ]]();
	strike( self, true, "killstreak_emp_mp" );
	return true;
}

empVision()
{
	level endon( "game_ended" );
	level notify( "survival_plus_support_vision_replaced" );
	level endon( "survival_plus_support_vision_replaced" );
	level.survival_plus_support_vision = true;
	setSupportVision( "coup_sunblind", 0.1 );
	wait 0.2;
	// Publish the fully white preset before starting the fade, even in the same packet.
	setSupportVision( "coup_sunblind", 0 );
	restoreSupportVision( 3 );
}

useNuke( lifeId, kID )
{
	if ( isDefined( level.survival_plus_nuke_incoming ) ||
		!self maps\mp\gametypes\_survival_laststand::standing() )
		return false;
	level.survival_plus_nuke_incoming = true;
	broadcastStreak( "used_nuke", self );
	level thread countdownNuke( self );
	return true;
}

broadcastStreak( splash, source )
{
	foreach ( player in level.players )
		if ( isDefined( player.survival_cash ) && !player.isbot )
		{
			// Survival does not run the MP notification panel initializer.
			// Keep the native player-card consumer and queue its action slot.
			if ( !isDefined( player.doingSplash ) )
				player.doingSplash = [];
			if ( !isDefined( player.splashQueue ) )
				player.splashQueue = [];
			if ( !isDefined( player.splashQueue[2] ) )
				player.splashQueue[2] = [];
			player thread maps\mp\gametypes\_hud_message::playerCardSplashNotify( splash, source );
		}
}

countdownNuke( attacker )
{
	level endon( "game_ended" );
	countdown = 10;
	setNukeCountdown( getTime() + countdown * 1000 );
	level thread playNukeIncoming();
	for ( second = 0; second < countdown; second++ )
	{
		playSupportSound( "nuke_countdown_timer" );
		wait 1;
	}
	setNukeCountdown( 0 );

	level notify( "survival_plus_support_vision_replaced" );
	level.survival_plus_nuke_slow = true;
	setSlowMotion( 1.0, 0.25, 0.5 );
	wait 0.25;
	level.survival_plus_support_vision = true;
	setSupportVision( "mpnuke", 3 );
	// At quarter speed, the 1.7 seconds of game time from zero to damage
	// take about six seconds in the reference recording.
	wait 1.45;

	setSlowMotion( 0.25, 1.0, 0.05 );
	level.survival_plus_nuke_slow = undefined;
	playSupportSound( "nuke_explosion" );
	playSupportSound( "nuke_wave" );
	flash( level.survival_plus_nuke_flash, false );
	level notify( "survival_plus_support_vision_replaced" );
	startSupportAftermath( 5 );
	strike( attacker, false, "nuke_mp" );
	level.survival_plus_nuke_incoming = undefined;
}

setNukeCountdown( deadline )
{
	level.survival_plus_nuke_deadline = deadline;
	foreach ( player in level.players )
		player sendNukeCountdown( deadline );
}

// The compiled hud_720 menu draws the radiation icon and tenths beside the compass.
sendNukeCountdown( deadline )
{
	self setClientDvars( "ui_nuke_end_milliseconds", deadline, "ui_nuke_timer", deadline > 0 );
}

watchNukeCountdown()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		level waittill( "connected", player );
		deadline = 0;
		if ( isDefined( level.survival_plus_nuke_deadline ) )
			deadline = level.survival_plus_nuke_deadline;
		player sendNukeCountdown( deadline );
	}
}

playNukeIncoming()
{
	level endon( "game_ended" );
	wait 6.7;
	playSupportSound( "nuke_incoming" );
}

playSupportSound( alias, delay )
{
	if ( isDefined( delay ) )
	{
		level endon( "game_ended" );
		wait delay;
	}
	foreach ( player in level.players )
		player playLocalSound( alias );
}

startSupportAftermath( transition )
{
	setSupportVision( "aftermath", transition );
	level thread expireSupportVision();
}

expireSupportVision()
{
	level endon( "game_ended" );
	level endon( "survival_plus_support_vision_replaced" );
	wait 60;
	restoreSupportVision( 1 );
}

setSupportVision( vision, transition )
{
	// The client blends the pain preset over the naked preset on damage.
	visionSetNaked( vision, transition );
	visionSetPain( vision, transition );
}

restoreSupportVision( transition )
{
	vision = getDvar( "mapname" );
	if ( isDefined( level.coop_vision ) )
		vision = level.coop_vision;
	setSupportVision( vision, transition );
	level.survival_plus_support_vision = undefined;
}

cleanupSupportOnGameEnd()
{
	level waittill( "game_ended" );
	if ( isDefined( level.survival_plus_nuke_deadline ) && level.survival_plus_nuke_deadline > 0 )
		setNukeCountdown( 0 );
	if ( isDefined( level.survival_plus_nuke_slow ) )
	{
		setSlowMotion( 0.25, 1.0, 0.05 );
		level.survival_plus_nuke_slow = undefined;
	}
	if ( isDefined( level.survival_plus_support_vision ) )
		restoreSupportVision( 0 );
	level.survival_plus_nuke_incoming = undefined;
}

flash( fx, emp )
{
	foreach ( player in level.players )
	{
		forward = anglesToForward( ( 0, player.angles[1], 0 ) );
		offset = common_scripts\utility::vector_multiply( forward, 5000 );
		source = spawn( "script_model", player.origin + offset + ( 0, 0, 1000 ) );
		source setModel( "tag_origin" );
		source.angles = ( 0, player.angles[1] + 180, 90 );
		if ( emp )
			source.angles = ( 270, 0, 0 );
		playFXOnTagForClients( fx, source, "tag_origin", player );
		level thread cleanupFlash( source );
	}
}

cleanupFlash( source )
{
	wait 2;
	source delete();
}

strike( attacker, aircraftOnly, weapon )
{
	// Use normal damage callbacks on the living enemies already on the map.
	// Spawn budgets and friendly equipment are independent of this snapshot.
	targets = level.survival_live;
	if ( aircraftOnly )
		targets = level.helis;
	foreach ( target in targets )
		if ( isDefined( target ) && target.health > 0 && !isDefined( target.survival_counted ) )
			target destroyHostile( attacker, weapon );
	if ( !aircraftOnly && isDefined( level.survival_transport ) && isDefined( level.survival_transport.heli ) )
		level.survival_transport.heli destroyHostile( attacker, weapon );
}

destroyHostile( attacker, weapon )
{
	if ( self.health <= 0 )
		return;
	damage = max( 10000, self.health * 4 );
	if ( isDefined( attacker ) )
		self doDamage( damage, self.origin, attacker, attacker, 0, "MOD_EXPLOSIVE", 0, weapon );
	else
		self doDamage( damage, self.origin );
}

equipKingpin()
{
	if ( isDefined( self.survival_kingpin ) || !self maps\mp\gametypes\_survival_laststand::standing() )
		return false;
	suit = spawnStruct();
	suit.previous = self getCurrentWeapon();
	suit.model = self.model;
	suit.hands = self getViewModel();
	suit.backpack = [];
	foreach ( weapon in self.survival_backpack )
		if ( weapon != "none" && self hasWeapon( weapon ) )
		{
			ammo = spawnStruct();
			ammo.clip = self getWeaponAmmoClip( weapon );
			ammo.left = self getWeaponAmmoClip( weapon, "left" );
			ammo.stock = self getWeaponAmmoStock( weapon );
			suit.backpack[weapon] = ammo;
		}
	granted = [];
	foreach ( weapon in level.survival_kingpin_weapons )
		if ( !self hasWeapon( weapon ) )
		{
			self giveWeapon( weapon );
			if ( !self hasWeapon( weapon ) )
			{
				foreach ( added in granted )
					self takeWeapon( added );
				return false;
			}
			granted[granted.size] = weapon;
		}
	foreach ( weapon, ammo in suit.backpack )
		if ( weapon != level.survival_kingpin_weapons[0] && weapon != level.survival_kingpin_weapons[1] )
			self takeWeapon( weapon );
	self.survival_kingpin = suit;
	self disableWeaponPickup();
	// This uses the MP suit's established 1000-point tuning in the Survival
	// armor pool, so natural depletion leaves the regular health/last stand.
	self.survival_armor = 1000;
	foreach ( weapon in level.survival_kingpin_weapons )
		self giveMaxAmmo( weapon );
	self codol_clearCharacter();
	self detachAll();
	if ( codol_isModelMounted( "c_kp_juggernaut_tf_00" ) )
		self setModel( "c_kp_juggernaut_tf_00" );
	self setViewModel( "viewhands_player_kp_juggernaut_tf" );
	self setSpawnWeapon( level.survival_kingpin_weapons[0] );
	suit.overlay = newClientHudElem( self );
	suit.overlay.horzAlign = "fullscreen";
	suit.overlay.vertAlign = "fullscreen";
	suit.overlay.hidewheninmenu = true;
	suit.overlay.hidewhendead = true;
	suit.overlay.sort = 5;
	suit.overlay setShader( "kingpin_overlay", 640, 480 );
	self thread watchKingpin( suit );
	return true;
}

watchKingpin( suit )
{
	self endon( "disconnect" );
	while ( !level.gameEnded && isDefined( self.survival_kingpin ) && self.survival_kingpin == suit &&
		self.survival_armor > 0 && self maps\mp\gametypes\_survival_laststand::standing() )
		wait 0.05;
	if ( isDefined( self.survival_kingpin ) && self.survival_kingpin == suit )
		self removeKingpin( !level.gameEnded && self maps\mp\gametypes\_survival_laststand::standing() );
}

removeKingpin( restore )
{
	suit = self.survival_kingpin;
	if ( !isDefined( suit ) )
		return;
	self.survival_kingpin = undefined;
	self enableWeaponPickup();
	suit.overlay destroy();
	self.survival_armor = 0;
	foreach ( weapon in level.survival_kingpin_weapons )
		if ( !isDefined( suit.backpack[weapon] ) )
			self takeWeapon( weapon );
	if ( !restore )
		return;
	selected = "none";
	foreach ( weapon, ammo in suit.backpack )
	{
		if ( !self hasWeapon( weapon ) )
			self giveWeapon( weapon );
		if ( !self hasWeapon( weapon ) )
			continue;
		self setWeaponAmmoClip( weapon, ammo.clip );
		self setWeaponAmmoClip( weapon, ammo.left, "left" );
		self setWeaponAmmoStock( weapon, ammo.stock );
		selected = weapon;
	}
	if ( suit.previous != "none" && isDefined( suit.backpack[suit.previous] ) && self hasWeapon( suit.previous ) )
		selected = suit.previous;
	if ( selected == "none" )
		return;
	if ( !self.isbot )
		self codol_applyProfileCharacter( "tf", selected );
	else
	{
		if ( isDefined( suit.model ) && suit.model != "" )
			self setModel( suit.model );
		if ( isDefined( suit.hands ) && suit.hands != "" )
			self setViewModel( suit.hands );
	}
	self setSpawnWeapon( selected );
}
