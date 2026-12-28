#include maps\mp\_utility;
#include maps\mp\gametypes\_hud_util;
#include common_scripts\utility;

init()
{
	precacheString( &"MP_FIRSTPLACE_NAME" );
	precacheString( &"MP_SECONDPLACE_NAME" );
	precacheString( &"MP_THIRDPLACE_NAME" );
	precacheString( &"MP_MATCH_BONUS_IS" );

	precacheShader( "white" );
	precacheShader( "black" );
	precacheShader( "matchresult_team_background" );	// the original win screen bands
	precacheShader( "matchresult_team_background2" );
	precacheMenu( "sf_top3players" );
	precacheMenu( "splash" );
	precacheMenu( "challenge" );
	precacheMenu( "defcon" );
	precacheMenu( "killstreak" );
	precacheMenu( "perk_display" );
	precacheMenu( "perk_hide" );
	precacheMenu( "killedby_card_display" );
	precacheMenu( "killedby_card_hide" );
	precacheMenu( "youkilled_card_display" );

	game["menu_endgameupdate"] = "endgameupdate";
	if ( level.splitscreen )
		game["menu_endgameupdate"] += "_splitscreen";
	precacheMenu(game["menu_endgameupdate"]);

	game["strings"]["draw"] = &"MP_DRAW";
	game["strings"]["round_draw"] = &"MP_ROUND_DRAW";
	game["strings"]["round_win"] = &"MP_ROUND_WIN";
	game["strings"]["round_loss"] = &"MP_ROUND_LOSS";
	game["strings"]["victory"] = &"MP_VICTORY";
	game["strings"]["defeat"] = &"MP_DEFEAT";
	game["strings"]["halftime"] = &"MP_HALFTIME";
	game["strings"]["overtime"] = &"MP_OVERTIME";
	game["strings"]["roundend"] = &"MP_ROUNDEND";
	game["strings"]["intermission"] = &"MP_INTERMISSION";
	game["strings"]["side_switch"] = &"MP_SWITCHING_SIDES";
	game["strings"]["match_bonus"] = &"MP_MATCH_BONUS_IS";
	
	codolPreregisterSplashSounds();

	level thread onPlayerConnect();
}


// Pre-register common splash sound aliases in CS_SOUNDS during level init so
// the first medal/challenge/promotion in a match is already in the initial
// gamestate and neither cold-faults a mid-kill 'd' configstring nor splits
// the 8-command reliable snapshot budget between 'w' and 'p'.
codolPreregisterSplashSounds()
{
	ent = spawn( "script_origin", ( 0, 0, 0 ) );
	if ( !isDefined( ent ) )
		return;

	sounds = [];
	sounds[0] = "mp_last_stand";
	sounds[1] = "mp_challenge_complete";
	sounds[2] = "mp_level_up";

	for ( i = 0; i < sounds.size; i++ )
	{
		if ( soundExists( sounds[i] ) )
			ent playLoopSound( sounds[i] );
	}

	ent stopLoopSound();
	ent delete();
}


codolIsPlayableSplashSound( sound )
{
	return isDefined( sound ) && sound != "" && toLower( sound ) != "null";
}


onPlayerConnect()
{
	for(;;)
	{
		level waittill( "connected", player );

		player thread hintMessageDeathThink();
		player thread lowerMessageThink();
		
		player thread initNotifyMessage();
	}
}


hintMessage( hintText )
{
	notifyData = spawnstruct();
	
	notifyData.notifyText = hintText;
	notifyData.glowColor = (0.3, 0.6, 0.3);
	
	notifyMessage( notifyData );
}


initNotifyMessage()
{
	if ( level.splitscreen )
	{
		titleSize = 2.0;
		textSize = 1.5;
		iconSize = 24;
		font = "default";
		point = "TOP";
		relativePoint = "BOTTOM";
		yOffset = 30;
		xOffset = 0;
	}
	else
	{
		titleSize = 2.5;
		textSize = 1.75;
		iconSize = 30;
		font = "objective";
		point = "TOP";
		relativePoint = "BOTTOM";
		yOffset = 50;
		xOffset = 0;
	}
	
	self.notifyTitle = createFontString( font, titleSize );
	self.notifyTitle setPoint( point, undefined, xOffset, yOffset );
	self.notifyTitle.glowColor = (0.2, 0.3, 0.7);
	self.notifyTitle.glowAlpha = 1;
	self.notifyTitle.hideWhenInMenu = true;
	self.notifyTitle.archived = false;
	self.notifyTitle.alpha = 0;

	self.notifyText = createFontString( font, textSize );
	self.notifyText setParent( self.notifyTitle );
	self.notifyText setPoint( point, relativePoint, 0, 0 );
	self.notifyText.glowColor = (0.2, 0.3, 0.7);
	self.notifyText.glowAlpha = 1;
	self.notifyText.hideWhenInMenu = true;
	self.notifyText.archived = false;
	self.notifyText.alpha = 0;

	self.notifyText2 = createFontString( font, textSize );
	self.notifyText2 setParent( self.notifyTitle );
	self.notifyText2 setPoint( point, relativePoint, 0, 0 );
	self.notifyText2.glowColor = (0.2, 0.3, 0.7);
	self.notifyText2.glowAlpha = 1;
	self.notifyText2.hideWhenInMenu = true;
	self.notifyText2.archived = false;
	self.notifyText2.alpha = 0;

	self.notifyIcon = createIcon( "white", iconSize, iconSize );
	self.notifyIcon setParent( self.notifyText2 );
	self.notifyIcon setPoint( point, relativePoint, 0, 0 );
	self.notifyIcon.hideWhenInMenu = true;
	self.notifyIcon.archived = false;
	self.notifyIcon.alpha = 0;

	self.notifyOverlay = createIcon( "white", iconSize, iconSize );
	self.notifyOverlay setParent( self.notifyIcon );
	self.notifyOverlay setPoint( "CENTER", "CENTER", 0, 0 );
	self.notifyOverlay.hideWhenInMenu = true;
	self.notifyOverlay.archived = false;
	self.notifyOverlay.alpha = 0;

	self.doingSplash = [];
	self.doingSplash[0] = undefined;
	self.doingSplash[1] = undefined;
	self.doingSplash[2] = undefined;
	self.doingSplash[3] = undefined;
	self.codolProtectedSplashActive = false;

	self.splashQueue = [];
	self.splashQueue[0] = [];
	self.splashQueue[1] = [];
	self.splashQueue[2] = [];
	self.splashQueue[3] = [];

	self.codolProtectedSplashActive = false;
	self.codolProtectedSplashUntil = 0;
	self.codolDeferredSplashDrain = false;
}


oldNotifyMessage( titleText, notifyText, iconName, glowColor, sound, duration )
{
	notifyData = spawnstruct();
	
	notifyData.titleText = titleText;
	notifyData.notifyText = notifyText;
	notifyData.iconName = iconName;
	notifyData.glowColor = glowColor;
	notifyData.sound = sound;
	notifyData.duration = duration;
	
	notifyMessage( notifyData );
}


notifyMessage( notifyData )
{
	self endon ( "death" );
	self endon ( "disconnect" );
	if ( !isDefined( notifyData.slot ) )
		notifyData.slot = 0;
	if ( !isDefined( notifyData.type ) )
		notifyData.type = "";
	self codolQueueNotify( notifyData );
}


// One owner per C1 splash slot. Priority changes the next entry, never the
// splash already fading in. Keep all earned notifications, including streaks.
codolQueueNotify( notifyData )
{
	slot = notifyData.slot;
	insertAt = self.splashQueue[slot].size;
	if ( notifyData.type == "challenge" || notifyData.type == "killstreak" )
	{
		insertAt = 0;
		while ( insertAt < self.splashQueue[slot].size )
		{
			queued = self.splashQueue[slot][insertAt];
			if ( queued.type != "challenge" && queued.type != "killstreak" )
				break;
			insertAt++;
		}
	}
	for ( i = self.splashQueue[slot].size; i > insertAt; i-- )
		self.splashQueue[slot][i] = self.splashQueue[slot][i-1];
	self.splashQueue[slot][insertAt] = notifyData;
	self dispatchNotify( slot );
}


dispatchNotify( slot )
{
	if ( isDefined( self.doingSplash[slot] ) || !self.splashQueue[slot].size )
		return;

	if ( slot != 0 && !level.gameEnded && self codolProtectedSplashVisible() )
	{
		self codolScheduleDeferredSplashDrain();
		return;
	}

	nextNotifyData = self.splashQueue[slot][0];
	for ( i = 1; i < self.splashQueue[slot].size; i++ )
		self.splashQueue[slot][i-1] = self.splashQueue[slot][i];
	self.splashQueue[slot][i-1] = undefined;

	// Reserve synchronously, before a worker can wait or another producer run.
	self.doingSplash[slot] = nextNotifyData;
	if ( isDefined( nextNotifyData.name ) )
		self thread actionNotifyMessage( nextNotifyData );
	else
		self thread showNotifyMessage( nextNotifyData );
}


// C1 answers every ShowHudSplash by opening its own legacy "splash" menu and
// keeps it visible for the row's column-4 lifetime, whatever the server does
// afterwards: resetNotify() on death clears doingSplash, not the client's slot.
// _playerlogic::pulseScriptMenu reads this to stay clear of that window.
codolNoteClientSplash( duration )
{
	until = getTime() + int( duration * 1000 );
	if ( !isDefined( self.codolClientSplashUntil ) || self.codolClientSplashUntil < until )
		self.codolClientSplashUntil = until;
}


// Retail 3.19 CG_ShowSplash (0x00613140 @ 0x006132B0..0x006132CE) closes
// "splash", "sf_splash", and "sf_top_splash" on EVERY incoming 'w' command
// regardless of slot -- even slot 1 ("challenge"), slot 2 ("playercard_splash"),
// or slot 3 ("announcer_line"). Hold non-slot-0 'w' dispatches while one of
// those three menus is active on slot 0; menus like "killstreak" are unaffected
// and continue displaying alongside announcer_line simultaneously.
codolMenuClosedByEverySplashCmd( menuName )
{
	return isDefined( menuName ) && ( menuName == "splash" || menuName == "sf_splash" || menuName == "sf_top_splash" );
}


codolNoteProtectedSplashWindow( duration )
{
	until = getTime() + int( duration * 1000 );
	self.codolProtectedSplashActive = true;
	if ( !isDefined( self.codolProtectedSplashUntil ) || self.codolProtectedSplashUntil < until )
		self.codolProtectedSplashUntil = until;
}


codolProtectedSplashVisible()
{
	if ( isDefined( self.doingSplash ) && isDefined( self.doingSplash[0] ) && isDefined( self.codolProtectedSplashActive ) && self.codolProtectedSplashActive )
		return true;

	return isDefined( self.codolProtectedSplashUntil ) && getTime() < self.codolProtectedSplashUntil;
}


codolScheduleDeferredSplashDrain()
{
	if ( isDefined( self.codolDeferredSplashDrain ) && self.codolDeferredSplashDrain )
		return;

	self.codolDeferredSplashDrain = true;
	self thread codolDrainDeferredSplashQueues();
}


codolDrainDeferredSplashQueues()
{
	self endon( "disconnect" );

	while ( !level.gameEnded && self codolProtectedSplashVisible() )
		wait ( 0.05 );

	self.codolDeferredSplashDrain = false;
	self dispatchNotify( 1 );
	self dispatchNotify( 2 );
}


codolFinishNotify( slot )
{
	if ( slot == 0 )
		self.codolProtectedSplashActive = false;
	self.doingSplash[slot] = undefined;
	self dispatchNotify( slot );
	if ( slot == 0 && !self codolProtectedSplashVisible() )
	{
		self dispatchNotify( 1 );
		self dispatchNotify( 2 );
	}
}


// CoDOL announcer caption.  C1 draws every announcer (1mc) voice line in the
// top-right corner: splashTable row "announcer_line" (row 204, menu
// announcer_line, 2.5 s) is an MP_ANNOUNCER speaker label ("Captain") over an
// ITEM_TYPE_GAME_MESSAGE_WINDOW (type 19) bound to message window 2, the
// subtitle window, and it slides in from the right like playercard_splash,
// which it closes and is closed by.  The client prints the subtitle of the
// alias variant it is playing into that window itself, so the server only
// opens the menu while the line plays; sending the timed-subtitle command ']'
// as well printed a second (often different-variant) line underneath.
// The official tutorial videos show exactly this for streak-ready, inbound and
// objective lines ("Captain" / "Counter-UAV standing by").  Aliases without a
// subtitle get no caption.
// On 3.19, CG_ShowSplash (0x006132B0) closes "splash"/"sf_splash"/"sf_top_splash"
// on any 'w' command regardless of slot, so defer announcer_line until an active
// slot-0 medal finishes.
codolAnnouncerLine( alias )
{
	if ( self.isbot )
		return;

	if ( !isDefined( soundAliasSubtitle( alias ) ) )
		return;

	if ( self codolProtectedSplashVisible() )
	{
		self thread codolShowAnnouncerLineDeferred();
		return;
	}

	// No C1 menu reads a splash record for this row. Slot 3 is the one no
	// other C1 splash menu uses (0 splash/killstreak, 1 challenge, 2 card)
	// that C1 still expires: its per-frame splash timer 0x44e390 walks slots
	// 0..3 only and closes each slot's column-11 menu when start + duration
	// passes, so a slot-4 announcer_line menu would never close.
	self ShowHudSplash( "announcer_line", 3 );
}


codolShowAnnouncerLineDeferred()
{
	self notify( "codol_announcer_line_defer" );
	self endon( "codol_announcer_line_defer" );
	self endon( "disconnect" );

	deadline = getTime() + 1500;
	while ( self codolProtectedSplashVisible() )
	{
		if ( getTime() >= deadline || level.gameEnded )
			return;
		wait ( 0.05 );
	}

	if ( !level.gameEnded )
		self ShowHudSplash( "announcer_line", 3 );
}


promotionSplashNotify()
{
	self endon ( "disconnect" );

	actionData = spawnStruct();
	
	actionData.name = "promotion";
	actionData.type = "rank";
	actionData.sound = "mp_level_up";
	actionData.slot = 0;

	self thread actionNotify( actionData );
}


// IW5 _hud_message::weaponPromotionSplashNotify (plutoniummod iw5-scripts),
// C1 splashTable row 1 "promotion_weapon" (RANK_WEAPON_INCREASED, sound
// new_weapon_unlocks in C1's row, menu promotion_weapon).  Not yet produced
// in a match: a weapon's level is the lobby's inventory "xp" field (task 10,
// resources/lobby.sqlite), which this server never reads, so it cannot tell
// when a kill crosses a coWeapon*RankTable threshold.
weaponPromotionSplashNotify()
{
	self endon ( "disconnect" );

	actionData = spawnStruct();

	actionData.name = "promotion_weapon";
	actionData.type = "weaponRank";
	actionData.sound = tableLookup( "mp/splashTable.csv", 0, actionData.name, 9 );
	actionData.slot = 0;

	self thread actionNotify( actionData );
}

showNotifyMessage( notifyData )
{
	self endon ( "codol_notify_reset" );
	self endon("disconnect");

	assert( isDefined( notifyData.slot ) );
	slot = notifyData.slot;

	if ( level.gameEnded )
	{
		wait ( 0 );
		if ( isDefined( notifyData.type ) && notifyData.type == "rank" )
		{
			self setClientDvar( "ui_promotion", 1 );
			self.postGamePromotion = true;
		}
		
		self codolFinishNotify( slot );
		return;
	}
	
	self.doingSplash[ slot ] = notifyData;

	waitRequireVisibility( 0 );

	if ( isDefined( notifyData.duration ) )
		duration = notifyData.duration;
	else if ( level.gameEnded )
		duration = 2.0;
	else
		duration = 4.0;
	
	self thread resetOnCancel();

	if ( codolIsPlayableSplashSound( notifyData.sound ) )
		self playLocalSound( notifyData.sound );

	if ( isDefined( notifyData.leaderSound ) )
		self leaderDialogOnPlayer( notifyData.leaderSound );
	
	if ( isDefined( notifyData.glowColor ) )
		glowColor = notifyData.glowColor;
	else
		glowColor = (0.3, 0.6, 0.3);

	anchorElem = self.notifyTitle;

	if ( isDefined( notifyData.titleText ) )
	{
		if ( isDefined( notifyData.titleLabel ) )
			self.notifyTitle.label = notifyData.titleLabel;
		else
			self.notifyTitle.label = &"";

		if ( isDefined( notifyData.titleLabel ) && !isDefined( notifyData.titleIsString ) )
			self.notifyTitle setValue( notifyData.titleText );
		else
			self.notifyTitle setText( notifyData.titleText );
		self.notifyTitle setPulseFX( int(25*duration), int(duration*1000), 1000 );
		self.notifyTitle.glowColor = glowColor;	
		self.notifyTitle.alpha = 1;
	}

	if ( isDefined( notifyData.textGlowColor ) )
		glowColor = notifyData.textGlowColor;

	if ( isDefined( notifyData.notifyText ) )
	{
		if ( isDefined( notifyData.textLabel ) )
			self.notifyText.label = notifyData.textLabel;
		else
			self.notifyText.label = &"";

		if ( isDefined( notifyData.textLabel ) && !isDefined( notifyData.textIsString ) )
			self.notifyText setValue( notifyData.notifyText );
		else
			self.notifyText setText( notifyData.notifyText );
		self.notifyText setPulseFX( 100, int(duration*1000), 1000 );
		self.notifyText.glowColor = glowColor;	
		self.notifyText.alpha = 1;
		anchorElem = self.notifyText;
	}

	if ( isDefined( notifyData.notifyText2 ) )
	{
		self.notifyText2 setParent( anchorElem );
		
		if ( isDefined( notifyData.text2Label ) )
			self.notifyText2.label = notifyData.text2Label;
		else
			self.notifyText2.label = &"";

		self.notifyText2 setText( notifyData.notifyText2 );
		self.notifyText2 setPulseFX( 100, int(duration*1000), 1000 );
		self.notifyText2.glowColor = glowColor;	
		self.notifyText2.alpha = 1;
		anchorElem = self.notifyText2;
	}

	if ( isDefined( notifyData.iconName ) )
	{
		self.notifyIcon setParent( anchorElem );
		self.notifyIcon setShader( notifyData.iconName, 60, 60 );
		self.notifyIcon.alpha = 0;

		if ( isDefined( notifyData.iconOverlay ) )
		{
			self.notifyIcon fadeOverTime( 0.15 );
			self.notifyIcon.alpha = 1;

			//if ( !isDefined( notifyData.overlayOffsetY ) )
				notifyData.overlayOffsetY = 0;

			self.notifyOverlay setParent( self.notifyIcon );
			self.notifyOverlay setPoint( "CENTER", "CENTER", 0, notifyData.overlayOffsetY );
			self.notifyOverlay setShader( notifyData.iconOverlay, 512, 512 );
			self.notifyOverlay.alpha = 0;
			self.notifyOverlay.color = (1,0,0);

			self.notifyOverlay fadeOverTime( 0.4 );
			self.notifyOverlay.alpha = 0.85;
	
			self.notifyOverlay scaleOverTime( 0.4, 32, 32 );
			
			waitRequireVisibility( duration );

			self.notifyIcon fadeOverTime( 0.75 );
			self.notifyIcon.alpha = 0;
	
			self.notifyOverlay fadeOverTime( 0.75 );
			self.notifyOverlay.alpha = 0;
		}
		else
		{
			self.notifyIcon fadeOverTime( 1.0 );
			self.notifyIcon.alpha = 1;

			waitRequireVisibility( duration );

			self.notifyIcon fadeOverTime( 0.75 );
			self.notifyIcon.alpha = 0;
		}		
	}
	else
	{
		waitRequireVisibility( duration );
	}

	self notify ( "notifyMessageDone" );
	self codolFinishNotify( slot );
}


killstreakSplashNotify( streakName, streakVal, appendString )
{
	self endon ( "disconnect" );
	waittillframeend;

	if ( level.gameEnded )
		return;

	actionData = spawnStruct();
	
	if ( isDefined( appendString ) )
		actionData.name = streakName + "_" + appendString;
	else
		actionData.name = streakName;

	actionData.type = "killstreak";
	actionData.optionalNumber = streakVal;	
	actionData.sound = maps\mp\killstreaks\_killstreaks::getKillstreakSound( streakName );
	actionData.leaderSound = streakName;
	actionData.leaderSoundGroup = "killstreak_earned";
	actionData.slot = 0;
	actionData.actionSlot = self codolKillstreakActionSlot( streakName );

	self thread actionNotify( actionData );
}


// The action slot the reward named streakName was given (giveKillstreak's
// record, newest first): 1 for care-package and other extra rewards, 2..4 for
// the class's three selected streaks.  C1's MP_EARNED_* descriptions name
// that slot's key through [{ACTION_SLOT_HELP}].
codolKillstreakActionSlot( streakName )
{
	if ( !isDefined( self.pers["killstreaks"] ) )
		return undefined;

	for ( i = 0; i < self.pers["killstreaks"].size; i++ )
	{
		reward = self.pers["killstreaks"][i];
		if ( isDefined( reward ) && isDefined( reward.streakName ) && reward.streakName == streakName && isDefined( reward.actionSlot ) )
			return reward.actionSlot;
	}
	return undefined;
}


defconSplashNotify( defconLevel, forceNotify )
{
	/*
	actionData = spawnStruct();
	
	actionData.name = "defcon_" + defconLevel;
	actionData.sound = tableLookup( "mp/splashTable.csv", 0, actionData.name, 9 );
	actionData.slot = 0;
	actionData.forceNotify = forceNotify;

	self thread actionNotify( actionData );
	*/
}


challengeSplashNotify( challengeRef )
{
	self endon ( "disconnect" );
	waittillframeend;
	
	// this is used to ensure the client receives the new challenge state before the splash is shown.
	wait ( 0.05 );

	//subtracting one from state becase state was incremented after completing challenge
	// Derived from the stored progress, like everywhere else -- CoDOL has no
	// "challengeState" root (the string is absent from C1 entirely).
	challengeState = ( self maps\mp\gametypes\_missions::ch_getState( challengeRef ) - 1 );
	challengeTarget = int( tableLookup( "mp/allChallengesTable.csv", 0, challengeRef, 6 + ((challengeState-1)*2) ) );
	
	if( challengeTarget == 0 )
		challengeTarget = 1;
	
	if( isSubStr( challengeRef,  "marathon" ) || isSubStr( challengeRef,  "lightweight" ) )
		challengeTarget = int( challengeTarget/5280 );
	
	actionData = spawnStruct();
	actionData.type = "challenge";
	actionData.optionalNumber = challengeTarget;
	actionData.name = challengeRef;
	actionData.sound = tableLookup( "mp/splashTable.csv", 0, actionData.name, 9 );
	// C1's challenge and perk_challenge menus read splash slot 1
	// (getsplashdescription(1), splashrownum(1)); IW4 sent challenges in 0.
	actionData.slot = 1;

	self thread actionNotify( actionData );
}


splashNotify( text, optionalNumber )
{
	self endon ( "disconnect" );
	// wait until any challenges have been processed
	//self waittill( "playerKilledChallengesProcessed" );
	wait .05;

	actionData = spawnStruct();
	
	actionData.name = text;
	actionData.optionalNumber = optionalNumber;
	actionData.sound = tableLookup( "mp/splashTable.csv", 0, actionData.name, 9 );
	actionData.slot = 0;

	self thread actionNotify( actionData );
}


splashNotifyDelayed( text, optionalNumber )
{
	if ( level.hardcoreMode )
		return;
	
	self endon ( "disconnect" );
	waittillframeend;

	if ( level.gameEnded )
		return;

	actionData = spawnStruct();
	
	actionData.name = text;
	actionData.optionalNumber = optionalNumber;
	actionData.sound = tableLookup( "mp/splashTable.csv", 0, actionData.name, 9 );
	actionData.slot = 0;

	self thread actionNotify( actionData );
}


playerCardSplashNotify( splashRef, player, optionalNumber )
{
	self endon ( "disconnect" );
	waittillframeend;
	wait ( 0.05 );

	if ( level.gameEnded )
		return;

	actionData = spawnStruct();
	
	actionData.name = splashRef;
	actionData.optionalNumber = optionalNumber;
	actionData.sound = tableLookup( "mp/splashTable.csv", 0, actionData.name, 9 );
	actionData.playerCardPlayer = player;
	// C1's patched playercard_splash (top right, slides in from x 600) reads
	// its text from splash slot 2 (getsplashdescription(2)); IW4 used 1.
	actionData.slot = 2;

	self thread actionNotify( actionData );
}


actionNotify( actionData )
{
	self endon ( "death" );
	self endon ( "disconnect" );
	assert( isDefined( actionData.slot ) );
	if ( !isDefined( actionData.type ) )
		actionData.type = "";
	self codolQueueNotify( actionData );
}


removeTypeFromQueue( actionType, slot )
{
	newQueue = [];

	for ( i = 0; i < self.splashQueue[ slot ].size; i++ )
	{
		if ( self.splashQueue[ slot ][ i ].type != "killstreak" )
			newQueue[ newQueue.size ] = self.splashQueue[ slot ][ i ];
	}

	self.splashQueue[ slot ] = newQueue;
}


actionNotifyMessage( actionData )
{
	self endon ( "codol_notify_reset" );
	self endon ( "disconnect" );

	assert( isDefined( actionData.slot ) );
	slot = actionData.slot;
	
	if ( level.gameEnded )
	{
		// added to prevent potential stack overflow
		wait ( 0 );

		if ( isDefined( actionData.type ) && ( actionData.type == "rank" || actionData.type == "weaponRank" ) )
		{
			self setClientDvar( "ui_promotion", 1 );
			self.postGamePromotion = true;
		}		
		else if ( isDefined( actionData.type ) && actionData.type == "challenge" )
		{
			self.pers["postGameChallenges"]++;
			self setClientDvar( "ui_challenge_"+ self.pers["postGameChallenges"] +"_ref", actionData.name );
		}

		self codolFinishNotify( slot );
		return;
	}

	// defensive ship hack for missing table entries (3.19 splashTable omits some legacy C1/IW4 entries)
	if ( tableLookup( "mp/splashTable.csv", 0, actionData.name, 0 ) != "" )
	{
		if ( isDefined( actionData.playerCardPlayer ) )
			self SetCardDisplaySlot( actionData.playerCardPlayer, 5 );

		// C1 reads the key for [{ACTION_SLOT_HELP}] from this player's
		// clientState while the splash is up; publish it with the splash.
		if ( isDefined( actionData.actionSlot ) )
			self setActionSlotHelp( actionData.actionSlot );
		
		duration = stringToFloat( tableLookup( "mp/splashTable.csv", 0, actionData.name, 4 ) );
		if ( !isDefined( duration ) || duration <= 0 )
			duration = 2.0;
		menuName = tableLookup( "mp/splashTable.csv", 0, actionData.name, 11 );

		if ( isDefined( actionData.optionalNumber ) )
			self ShowHudSplash( actionData.name, actionData.slot, actionData.optionalNumber );
		else
			self ShowHudSplash( actionData.name, actionData.slot );
	
		self.doingSplash[ slot ] = actionData;
	
		self codolNoteClientSplash( duration );
		if ( slot == 0 && codolMenuClosedByEverySplashCmd( menuName ) )
			self codolNoteProtectedSplashWindow( duration );
		
		if ( codolIsPlayableSplashSound( actionData.sound ) )
			self playLocalSound( actionData.sound );
	
		if ( isDefined( actionData.leaderSound ) )
		{
			if ( isDefined( actionData.leaderSoundGroup ) )
				self leaderDialogOnPlayer( actionData.leaderSound, actionData.leaderSoundGroup, true );
			else
				self leaderDialogOnPlayer( actionData.leaderSound );
		}
	
		// C1 uses column 4 as its complete slot lifetime. Do not reopen a
		// same-menu splash 50 ms before the previous client slot expires.
		wait ( duration );
	}

	self codolFinishNotify( slot );
}


// waits for waitTime, plus any time required to let flashbangs go away.
waitRequireVisibility( waitTime )
{
	interval = .05;
	
	while ( !self canReadText() )
		wait interval;
	
	while ( waitTime > 0 )
	{
		wait interval;
		if ( self canReadText() )
			waitTime -= interval;
	}
}


canReadText()
{
	if ( self maps\mp\_flashgrenades::isFlashbanged() )
		return false;
	
	return true;
}


resetOnDeath()
{
	self endon ( "notifyMessageDone" );
	self endon ( "disconnect" );
	level endon ( "game_ended" );
	self waittill ( "death" );

	resetNotify();
}


resetOnCancel()
{
	self notify ( "resetOnCancel" );
	self endon ( "resetOnCancel" );
	self endon ( "notifyMessageDone" );
	self endon ( "disconnect" );

	level waittill ( "cancel_notify" );
	
	resetNotify();
}


resetNotify()
{
	// Terminate waiting action AND legacy HUD workers before clearing owners.
	// Otherwise a pre-reset worker can later release a newly active splash.
	self notify ( "codol_notify_reset" );
	self.notifyText2.alpha = 0;
	self.notifyTitle.alpha = 0;
	self.notifyText.alpha = 0;
	self.notifyIcon.alpha = 0;
	self.notifyOverlay.alpha = 0;
	
	self.doingSplash[0] = undefined;
	self.doingSplash[1] = undefined;
	self.doingSplash[2] = undefined;
	self.doingSplash[3] = undefined;
	self.codolProtectedSplashActive = false;

	// Keep queued rewards. The original workers convert rank/challenge entries
	// to postgame state when gameEnded is set; do not strand that queue.
	self thread codolResumeNotify();
}


codolResumeNotify()
{
	self endon ( "disconnect" );
	self endon ( "codol_notify_reset" );
	// Let the resetOnCancel caller unwind before a new legacy notice starts
	// its own resetOnCancel watcher. That watcher cancels the previous one.
	wait ( 0 );
	for ( slot = 0; slot < 4; slot++ )
		self dispatchNotify( slot );
}


hintMessageDeathThink()
{
	self endon ( "disconnect" );

	for ( ;; )
	{
		self waittill ( "death" );
		
		if ( isDefined( self.hintMessage ) )
			self.hintMessage destroyElem();
	}
}

lowerMessageThink()
{
	self endon ( "disconnect" );
	
	self.lowerMessages = [];
	
	self.lowerMessage = createFontString( "default", level.lowerTextFontSize );
	self.lowerMessage setPoint( "CENTER", level.lowerTextYAlign, 0, level.lowerTextY );
	self.lowerMessage setText( "" );
	self.lowerMessage.archived = false;
	self.lowerMessage.sort = 10;
	
	timerFontSize = 0.75;
	if ( level.splitscreen )
		timerFontSize = 0.5;
	
	self.lowerTimer = createFontString( "hudbig", timerFontSize );
	self.lowerTimer setParent( self.lowerMessage );
	self.lowerTimer setPoint( "TOP", "BOTTOM", 0, 0 );
	self.lowerTimer setText( "" );
	self.lowerTimer.archived = false;
	self.lowerTimer.sort = 10;
}


outcomeOverlay( winner )
{
	if ( level.teamBased )
	{
		if ( winner == "tie" )
			self matchOutcomeNotify( "draw" );
		else if ( winner == self.team )
			self matchOutcomeNotify( "victory" );
		else
			self matchOutcomeNotify( "defeat" );
	}
	else
	{
		if ( winner == self )
			self matchOutcomeNotify( "victory" );
		else
			self matchOutcomeNotify( "defeat" );
	}
}


matchOutcomeNotify( outcome )
{
	team = self.team;
	
	outcomeTitle = createFontString( "bigfixed", 1.0 );
	outcomeTitle setPoint( "TOP", undefined, 0, 50 );
	outcomeTitle.foreground = true;
	outcomeTitle.glowAlpha = 1;
	outcomeTitle.hideWhenInMenu = false;
	outcomeTitle.archived = false;

	outcomeTitle setText( game["strings"][outcome] );
	outcomeTitle.alpha = 0;
	outcomeTitle fadeOverTime( 0.5 );
	outcomeTitle.alpha = 1;	
	
	switch( outcome )
	{
		case "victory":
			outcomeTitle.glowColor = (0.6, 0.9, 0.6);
			break;
		default:
			outcomeTitle.glowColor = (0.9, 0.6, 0.6);
			break;
	}

	centerIcon = createIcon( game["icons"][team], 64, 64 );
	centerIcon setParent( outcomeTitle );
	centerIcon setPoint( "TOP", "BOTTOM", 0, 30 );
	centerIcon.foreground = true;
	centerIcon.hideWhenInMenu = false;
	centerIcon.archived = false;
	centerIcon.alpha = 0;
	centerIcon fadeOverTime( 0.5 );
	centerIcon.alpha = 1;	
	
	wait ( 3.0 );
	
	outcomeTitle destroyElem();
	centerIcon destroyElem();
}


isDoingSplash()
{
	if ( isDefined( self.doingSplash[0] ) )
		return true;

	if ( isDefined( self.doingSplash[1] ) )
		return true;

	if ( isDefined( self.doingSplash[2] ) )
		return true;

	if ( isDefined( self.doingSplash[3] ) )
		return true;

	return false;		
}


teamOutcomeNotify( winner, isRound, endReasonText )
{
	self endon ( "disconnect" );
	self notify ( "reset_outcome" );

	wait ( 0.5 );

	team = self.pers["team"];
	if ( !isDefined( team ) || (team != "allies" && team != "axis") )
		team = "allies";

	// wait for notifies to finish
	while ( self isDoingSplash() )
		wait 0.05;

	self endon ( "reset_outcome" );
	
	// layout measured from the original game's win screen. Positions are from the middle of the screen
	// (the screen is 480 units high, up is negative).
	font = "font8";		// the narrow font of the scoreboard
	titleY = -131;		// win / loss text and its dark box
	titleSize = 2.85;
	reasonY = -159;		// small line above it
	reasonSize = 1.7;
	iconX = 167;		// emblems
	iconY = -8;
	iconSize = 150;
	barX = 180;			// coloured bands behind the emblems, the original game's own textures
	barY = 7;
	barWidth = 340;
	barHeight = 61;
	ownBand = "matchresult_team_background";		// your team, left
	enemyBand = "matchresult_team_background2";		// enemy team, right
	ownColor = (0.16, 0.62, 1.0);		// blue; the textures themselves are white
	enemyColor = (1.0, 0.45, 0.1);		// orange
	scoreY = 88;		// scores and their dark boxes
	scoreSize = 3.8;
	bonusY = 122;		// match bonus, end of match only
	bonusSize = 2.1;

	extraElems = [];
	extraElems[extraElems.size] = self outcomeBox( "black", 0, titleY, 205, 30, 0.75, 0 );
	extraElems[extraElems.size] = self outcomeBand( ownBand, barX * -1, barY, barWidth, barHeight, ownColor );
	extraElems[extraElems.size] = self outcomeBand( enemyBand, barX, barY, barWidth, barHeight, enemyColor );
	extraElems[extraElems.size] = self outcomeBox( "black", iconX * -1, scoreY, 106, 34, 0.55, 0 );
	extraElems[extraElems.size] = self outcomeBox( "black", iconX, scoreY, 106, 34, 0.55, 0 );

	outcomeTitle = self outcomeLabel( font, titleSize, 0, titleY );
	outcomeText = self outcomeLabel( font, reasonSize, 0, reasonY );

	realWinner = winner;
	if ( winner == "halftime" )
	{
		outcomeTitle.glowColor = (0.2, 0.3, 0.7);
		outcomeTitle setText( game["strings"]["halftime"] );
		outcomeTitle.color = (1, 1, 1);
		
		winner = "allies";
	}
	else if ( winner == "intermission" )
	{
		outcomeTitle.glowColor = (0.2, 0.3, 0.7);
		outcomeTitle setText( game["strings"]["intermission"] );
		outcomeTitle.color = (1, 1, 1);
		
		winner = "allies";
	}
	else if ( winner == "roundend" )
	{
		outcomeTitle.glowColor = (0.2, 0.3, 0.7);
		outcomeTitle setText( game["strings"]["roundend"] );
		outcomeTitle.color = (1, 1, 1);
		
		winner = "allies";
	}
	else if ( winner == "overtime" )
	{
		outcomeTitle.glowColor = (0.2, 0.3, 0.7);
		outcomeTitle setText( game["strings"]["overtime"] );
		outcomeTitle.color = (1, 1, 1);
		
		winner = "allies";
	}
	else if ( winner == "tie" )
	{
		outcomeTitle.glowColor = (0.2, 0.3, 0.7);
		if ( isRound )
			outcomeTitle setText( game["strings"]["round_draw"] );
		else
			outcomeTitle setText( game["strings"]["draw"] );
		outcomeTitle.color = (1, 1, 1);
		
		winner = "allies";
	}
	else if ( isDefined( self.pers["team"] ) && winner == team )
	{
		outcomeTitle.glowColor = (0, 0, 0);
		if ( isRound )
			outcomeTitle setText( game["strings"]["round_win"] );
		else
			outcomeTitle setText( game["strings"]["victory"] );
		outcomeTitle.color = (1, 1, 1);
	}
	else
	{
		outcomeTitle.glowColor = (0, 0, 0);
		if ( isRound )
			outcomeTitle setText( game["strings"]["round_loss"] );
		else
			outcomeTitle setText( game["strings"]["defeat"] );
		outcomeTitle.color = (1, 1, 1);
	}
	
	outcomeText.glowColor = (0, 0, 0);
	outcomeText setText( endReasonText );
	
	leftShader = game["icons"][team];
	rightShader = game["icons"][level.otherTeam[team]];
	if ( getIntProperty( "useRelativeTeamColors", 0 ) )
	{
		leftShader = leftShader + "_blue";
		rightShader = rightShader + "_red";
	}
	leftIcon = self outcomeBox( leftShader, iconX * -1, iconY, iconSize, iconSize, 1, 1 );
	rightIcon = self outcomeBox( rightShader, iconX, iconY, iconSize, iconSize, 1, 1 );

	if ( !isRoundBased() || !isObjectiveBased() )
	{
		ownScore = maps\mp\gametypes\_gamescore::_getTeamScore( team );
		enemyScore = maps\mp\gametypes\_gamescore::_getTeamScore( level.otherTeam[team] );
	}
	else
	{
		ownScore = game["roundsWon"][team];
		enemyScore = game["roundsWon"][level.otherTeam[team]];
	}

	// the losing side's score is grey
	ownScoreColor = (1, 1, 1);
	enemyScoreColor = (1, 1, 1);
	if ( realWinner == team )
		enemyScoreColor = (0.6, 0.6, 0.6);
	else if ( realWinner == level.otherTeam[team] )
		ownScoreColor = (0.6, 0.6, 0.6);

	leftScore = self outcomeLabel( font, scoreSize, iconX * -1, scoreY );
	leftScore.color = ownScoreColor;
	leftScore setText( "" + ownScore );
	rightScore = self outcomeLabel( font, scoreSize, iconX, scoreY );
	rightScore.color = enemyScoreColor;
	rightScore setText( "" + enemyScore );

	matchBonus = undefined;
	if ( isDefined( self.matchBonus ) )
	{
		matchBonus = self outcomeLabel( font, bonusSize, 0, bonusY );
		matchBonus.color = (1,1,0.5);
		matchBonus.label = game["strings"]["match_bonus"];
		matchBonus setValue( self.matchBonus );
	}

	outcomeTitle outcomeFadeIn();
	outcomeText outcomeFadeIn();
	leftScore outcomeFadeIn();
	rightScore outcomeFadeIn();
	if ( isDefined( matchBonus ) )
		matchBonus outcomeFadeIn();

	self thread resetTeamOutcomeNotify( outcomeTitle, outcomeText, leftIcon, rightIcon, leftScore, rightScore, matchBonus, extraElems );
}


outcomeLabel( font, size, x, y )
{
	elem = self createFontString( font, size );
	elem setPoint( "CENTER", undefined, x, y );
	elem.foreground = true;
	elem.sort = 2;
	elem.color = (1, 1, 1);
	elem.glowAlpha = 0;
	elem.hideWhenInMenu = false;
	elem.archived = false;
	return elem;
}


outcomeBox( shader, x, y, width, height, alpha, sort )
{
	elem = self createIcon( shader, width, height );
	elem setPoint( "CENTER", undefined, x, y );
	elem.foreground = true;
	elem.sort = sort;
	elem.hideWhenInMenu = false;
	elem.archived = false;
	elem.alpha = 0;
	elem fadeOverTime( 0.5 );
	elem.alpha = alpha;
	return elem;
}


// The colour is set before the fade starts, so the band does not turn from white to its colour.
outcomeBand( shader, x, y, width, height, color )
{
	elem = self outcomeBox( shader, x, y, width, height, 0, 0 );
	elem.color = color;
	elem outcomeFadeIn();
	return elem;
}


// Text comes in together with the rest of the screen instead of being typed out letter by letter.
outcomeFadeIn()
{
	self.alpha = 0;
	self fadeOverTime( 0.5 );
	self.alpha = 1;
}


outcomeNotify( winner, endReasonText )
{
	self endon ( "disconnect" );
	self notify ( "reset_outcome" );

	// wait for notifies to finish
	while ( self isDoingSplash() )
		wait 0.05;

	self endon ( "reset_outcome" );

	// the same narrow font as the team screen
	font = "font8";
	titleSize = 4.0;
	textSize = 2.4;
	winnerSize = 2.6;
	otherSize = 2.2;
	spacing = 20;

	players = level.placement["all"];
		
	outcomeTitle = createFontString( font, titleSize );
	outcomeTitle setPoint( "TOP", undefined, 0, spacing );
	if ( isDefined( players[1] ) && players[0].score == players[1].score && players[0].deaths == players[1].deaths && (self == players[0] || self == players[1]) )
	{
		outcomeTitle setText( game["strings"]["tie"] );
		outcomeTitle.glowColor = (0.2, 0.3, 0.7);
	}
	else if ( isDefined( players[2] ) && players[0].score == players[2].score && players[0].deaths == players[2].deaths && self == players[2] )
	{
		outcomeTitle setText( game["strings"]["tie"] );
		outcomeTitle.glowColor = (0.2, 0.3, 0.7);
	}
	else if ( isDefined( players[0] ) && self == players[0] )
	{
		outcomeTitle setText( game["strings"]["victory"] );
		outcomeTitle.glowColor = (0.2, 0.3, 0.7);
	}
	else
	{
		outcomeTitle setText( game["strings"]["defeat"] );
		outcomeTitle.glowColor = (0.7, 0.3, 0.2);
	}
	outcomeTitle.glowAlpha = 1;
	outcomeTitle.foreground = true;
	outcomeTitle.hideWhenInMenu = false;
	outcomeTitle.archived = false;

	outcomeText = createFontString( font, textSize );
	outcomeText setParent( outcomeTitle );
	outcomeText setPoint( "TOP", "BOTTOM", 0, 0 );
	outcomeText.glowAlpha = 1;
	outcomeText.foreground = true;
	outcomeText.hideWhenInMenu = false;
	outcomeText.archived = false;
	outcomeText.glowColor = (0.2, 0.3, 0.7);
	outcomeText setText( endReasonText );

	firstTitle = createFontString( font, winnerSize );
	firstTitle setParent( outcomeText );
	firstTitle setPoint( "TOP", "BOTTOM", 0, spacing );
	firstTitle.glowColor = (0.3, 0.7, 0.2);
	firstTitle.glowAlpha = 1;
	firstTitle.foreground = true;
	firstTitle.hideWhenInMenu = false;
	firstTitle.archived = false;
	if ( isDefined( players[0] ) )
	{
		firstTitle.label = &"MP_FIRSTPLACE_NAME";
		firstTitle setPlayerNameString( players[0] );
	}

	secondTitle = createFontString( font, otherSize );
	secondTitle setParent( firstTitle );
	secondTitle setPoint( "TOP", "BOTTOM", 0, spacing );
	secondTitle.glowColor = (0.2, 0.3, 0.7);
	secondTitle.glowAlpha = 1;
	secondTitle.foreground = true;
	secondTitle.hideWhenInMenu = false;
	secondTitle.archived = false;
	if ( isDefined( players[1] ) )
	{
		secondTitle.label = &"MP_SECONDPLACE_NAME";
		secondTitle setPlayerNameString( players[1] );
	}
	
	thirdTitle = createFontString( font, otherSize );
	thirdTitle setParent( secondTitle );
	thirdTitle setPoint( "TOP", "BOTTOM", 0, spacing );
	thirdTitle setParent( secondTitle );
	thirdTitle.glowColor = (0.2, 0.3, 0.7);
	thirdTitle.glowAlpha = 1;
	thirdTitle.foreground = true;
	thirdTitle.hideWhenInMenu = false;
	thirdTitle.archived = false;
	if ( isDefined( players[2] ) )
	{
		thirdTitle.label = &"MP_THIRDPLACE_NAME";
		thirdTitle setPlayerNameString( players[2] );
	}

	matchBonus = createFontString( font, textSize );
	matchBonus setParent( thirdTitle );
	matchBonus setPoint( "TOP", "BOTTOM", 0, spacing );
	matchBonus.glowAlpha = 1;
	matchBonus.foreground = true;
	matchBonus.hideWhenInMenu = false;
	matchBonus.archived = false;
	if ( isDefined( self.matchBonus ) )
	{
		matchBonus.label = game["strings"]["match_bonus"];
		matchBonus setValue( self.matchBonus );
	}

	outcomeTitle outcomeFadeIn();
	outcomeText outcomeFadeIn();
	firstTitle outcomeFadeIn();
	secondTitle outcomeFadeIn();
	thirdTitle outcomeFadeIn();
	matchBonus outcomeFadeIn();

	self thread updateOutcome( firstTitle, secondTitle, thirdTitle );
	self thread resetOutcomeNotify( outcomeTitle, outcomeText, firstTitle, secondTitle, thirdTitle, matchBonus );
}


resetOutcomeNotify( outcomeTitle, outcomeText, firstTitle, secondTitle, thirdTitle, matchBonus )
{
	self endon ( "disconnect" );
	self waittill ( "reset_outcome" );
	
	if ( isDefined( outcomeTitle ) )
		outcomeTitle destroyElem();
	if ( isDefined( outcomeText ) )
		outcomeText destroyElem();
	if ( isDefined( firstTitle ) )
		firstTitle destroyElem();
	if ( isDefined( secondTitle ) )
		secondTitle destroyElem();
	if ( isDefined( thirdTitle ) )
		thirdTitle destroyElem();
	if ( isDefined( matchBonus ) )
		matchBonus destroyElem();
}

resetTeamOutcomeNotify( outcomeTitle, outcomeText, leftIcon, rightIcon, LeftScore, rightScore, matchBonus, extraElems )
{
	self endon ( "disconnect" );
	self waittill ( "reset_outcome" );

	// Destroy leaf children before their parents so _hud_util::destroyElem()
	// never tries to reparent a child onto an already-destroyed parent elem.
	if ( isDefined( extraElems ) )
	{
		foreach ( elem in extraElems )
		{
			if ( isDefined( elem ) )
				elem destroyElem();
		}
	}
	if ( isDefined( matchBonus ) )
		matchBonus destroyElem();
	if ( isDefined( leftScore ) )
		leftScore destroyElem();
	if ( isDefined( rightScore ) )
		rightScore destroyElem();
	if ( isDefined( leftIcon ) )
		leftIcon destroyElem();
	if ( isDefined( rightIcon ) )
		rightIcon destroyElem();
	if ( isDefined( outcomeText ) )
		outcomeText destroyElem();
	if ( isDefined( outcomeTitle ) )
		outcomeTitle destroyElem();
}


updateOutcome( firstTitle, secondTitle, thirdTitle )
{
	self endon( "disconnect" );
	self endon( "reset_outcome" );
	
	while( true )
	{
		self waittill( "update_outcome" );

		players = level.placement["all"];

		if ( isDefined( firstTitle ) && isDefined( players[0] ) )
			firstTitle setPlayerNameString( players[0] );
		else if ( isDefined( firstTitle ) )
			firstTitle.alpha = 0;
		
		if ( isDefined( secondTitle ) && isDefined( players[1] ) )
			secondTitle setPlayerNameString( players[1] );
		else if ( isDefined( secondTitle ) )
			secondTitle.alpha = 0;
		
		if ( isDefined( thirdTitle ) && isDefined( players[2] ) )
			thirdTitle setPlayerNameString( players[2] );
		else if ( isDefined( thirdTitle ) )
			thirdTitle.alpha = 0;
	}	
}

canShowSplash( type )
{
	
}