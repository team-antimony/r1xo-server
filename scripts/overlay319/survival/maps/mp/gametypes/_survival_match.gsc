// Clean-room Survival Match Summary, Ranked Outcome Podium, Endless Milestones, and Kill Challenges.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.survival_match_challenges = [];
	level.r1xo_outcome_places = [];
	level.r1xo_outcome_places[ 0 ] = &"MP_FIRSTPLACE_NAME";
	level.r1xo_outcome_places[ 1 ] = &"MP_SECONDPLACE_NAME";
	level.r1xo_outcome_places[ 2 ] = &"MP_THIRDPLACE_NAME";
	for ( i = 0; i < level.r1xo_outcome_places.size; i++ )
		precacheString( level.r1xo_outcome_places[ i ] );
	precacheString( &"MP_VICTORY" );
	precacheString( &"SURVIVAL_GAME_OVER" );
	precacheString( &"MP_MATCH_BONUS_IS" );
	precacheString( &"SURVIVAL_SURVIVED_TO_WAVE" );
}

recordChallengeProgress( challengeName, delta )
{
	if ( !isDefined( challengeName ) || challengeName == "" )
		return;
	if ( !isDefined( delta ) )
		delta = 1;
	if ( !isDefined( self.survival_challenges ) )
		self.survival_challenges = [];
	if ( !isDefined( self.survival_challenges[ challengeName ] ) )
		self.survival_challenges[ challengeName ] = 0;
	self.survival_challenges[ challengeName ] += delta;
}

recordKillChallenge( enemyType, sMeansOfDeath )
{
	if ( !isDefined( enemyType ) || ( isDefined( self.isbot ) && self.isbot ) )
		return;
	isMelee = isDefined( sMeansOfDeath ) && sMeansOfDeath == "MOD_MELEE";
	if ( getSubStr( enemyType, 0, 4 ) == "jug_" )
	{
		self recordChallengeProgress( "ch_survival_kill_x_juggernaut", 1 );
		if ( isMelee )
			self recordChallengeProgress( "ch_survival_knife_x_juggernaut", 1 );
	}
	if ( isMelee && ( enemyType == "dog_reg" || enemyType == "dog_splode" ||
		enemyType == "wolf_reg" || enemyType == "wolf_splode" ) )
	{
		self recordChallengeProgress( "ch_survival_knife_x_dogs", 1 );
	}
}

recordEndlessMilestone( wave )
{
	if ( !isDefined( wave ) || wave < 25 || wave % 5 != 0 )
		return;
	if ( !isDefined( level.players ) )
		return;
	for ( i = 0; i < level.players.size; i++ )
	{
		p = level.players[ i ];
		if ( !isDefined( p ) || ( isDefined( p.isbot ) && p.isbot ) )
			continue;
		p recordChallengeProgress( "ch_survival_unlim_x_waves", 1 );
		p thread showEndlessMilestoneBanner( wave );
	}
}

showEndlessMilestoneBanner( wave )
{
	self endon( "disconnect" );
	elem = newClientHudElem( self );
	elem.horzAlign = "center";
	elem.vertAlign = "top";
	elem.alignX = "center";
	elem.alignY = "top";
	elem.y = 114;
	elem.font = "objective";
	elem.fontScale = 1.8;
	elem.color = ( 1.0, 0.85, 0.25 );
	elem.foreground = true;
	elem.hidewheninmenu = true;
	elem.label = &"SURVIVAL_SURVIVED_TO_WAVE";
	elem setValue( wave );
	wait( 3.5 );
	if ( isDefined( elem ) )
		elem destroy();
}

rankPlayersByScore( players )
{
	ranked = [];
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		rank = 0;
		for ( j = 0; j < players.size; j++ )
		{
			other = players[ j ];
			if ( other.score > p.score ||
				( other.score == p.score && other getEntityNumber() < p getEntityNumber() ) )
				rank++;
		}
		ranked[ rank ] = p;
	}
	return ranked;
}

createOutcomeLine( y, scale, color )
{
	elem = newClientHudElem( self );
	elem.horzAlign = "center";
	elem.vertAlign = "middle";
	elem.alignX = "center";
	elem.alignY = "middle";
	elem.x = 0;
	elem.y = y;
	elem.font = "objective";
	elem.fontScale = scale;
	elem.color = color;
	elem.glowColor = ( 0.12, 0.45, 0.72 );
	elem.glowAlpha = 0.9;
	elem.archived = false;
	elem.foreground = true;
	elem.sort = 20;
	return elem;
}

showPlayerOutcome( ranked, victory, waveReached )
{
	title = &"SURVIVAL_GAME_OVER";
	color = ( 0.95, 0.25, 0.2 );
	if ( isDefined( victory ) && victory )
	{
		title = &"MP_VICTORY";
		color = ( 0.25, 0.95, 0.45 );
	}
	headline = self createOutcomeLine( -150, 2.8, color );
	headline setText( title );
	headline setPulseFX( 100, 60000, 1000 );

	limit = level.r1xo_outcome_places.size;
	if ( ranked.size < limit )
		limit = ranked.size;
	for ( r = 0; r < limit; r++ )
	{
		scale = 1.5;
		if ( r == 0 )
			scale = 2.0;
		place = self createOutcomeLine( -84 + r * 36, scale, ( 1, 1, 1 ) );
		safeName = codol_legacyHudText( ranked[ r ].name, true );
		place setText( level.r1xo_outcome_places[ r ], safeName );
		place setPulseFX( 100, 60000, 1000 );
	}

	reached = self createOutcomeLine( 48, 1.8, ( 0.85, 0.95, 1.0 ) );
	reached setText( &"SURVIVAL_SURVIVED_TO_WAVE", waveReached );

	if ( isDefined( level.coop_survival_endless ) && level.coop_survival_endless )
	{
		bonus = self createOutcomeLine( 78, 1.6, ( 1.0, 0.85, 0.3 ) );
		bonus setText( &"MP_MATCH_BONUS_IS", int( max( 0, self.score ) ) );
	}
}

finalizePlayerForMatchEnd( ranked, victory, waveReached )
{
	self maps\mp\gametypes\_survival_laststand::clearDownedHud();
	self maps\mp\gametypes\_survival_laststand::clearDownedVfx();
	self maps\mp\gametypes\_survival_laststand::clearReviveProtection();
	self laststandrevive();
	self closeMenu();
	self closeInGameMenu();
	self freezeControls( true );
	self disableWeapons();
	if ( isDefined( self.survival_cash ) )
		self.objectives = self.survival_cash;
	if ( !( isDefined( self.isbot ) && self.isbot ) )
	{
		self showPlayerOutcome( ranked, victory, waveReached );
		self setClientDvar( "ui_gametype", "coop" );
		self setClientDvar( "ui_played_gametype", "coop" );
		self setClientDvar( "ui_played_mapname", getDvar( "codol_sessionMap" ) );
		self setClientDvar( "ui_match_complete", 1 );
		self setClientDvar( "ui_eog_show", 1 );
		self setClientDvar( "ui_opensummary", 1 );
	}
}

endMatch( victory )
{
	if ( isDefined( level.gameEnded ) && level.gameEnded )
		return;
	level.gameEnded = true;
	setDvar( "scr_gameended", 1 );
	level notify( "survival_over" );
	level notify( "game_ended" );

	waveReached = 1;
	if ( isDefined( level.survival_wave ) && level.survival_wave > 0 )
		waveReached = level.survival_wave;
	cleared = 0;
	if ( isDefined( level.survival_cleared ) && level.survival_cleared > 0 )
		cleared = level.survival_cleared;

	activePlayers = [];
	if ( isDefined( level.players ) )
	{
		for ( i = 0; i < level.players.size; i++ )
		{
			p = level.players[ i ];
			if ( isDefined( p ) && isDefined( p.survival_cash ) )
				activePlayers[ activePlayers.size ] = p;
		}
	}
	ranked = rankPlayersByScore( activePlayers );

	if ( isDefined( level.players ) )
	{
		for ( i = 0; i < level.players.size; i++ )
		{
			p = level.players[ i ];
			if ( !isDefined( p ) )
				continue;
			p.sessionstate = "intermission";
			p finalizePlayerForMatchEnd( ranked, victory, waveReached );
		}
	}

	if ( isDefined( victory ) && victory )
		sendClientMatchData( "allies", waveReached, cleared );
	else
		sendClientMatchData( "axis", waveReached, cleared );

	codolprintln( "CoDOL survival: match ended (victory=" + ( isDefined( victory ) && victory ) + " wave=" + waveReached + " cleared=" + cleared + ")" );
	wait( 6.0 );
	exitLevel( false );
}
