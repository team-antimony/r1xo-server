#include maps\mp\_utility;
#include common_scripts\utility;
#include maps\mp\gametypes\_hud_util;
#include maps\mp\gametypes\_r1xo_modes319;
/*
	Robbery (engine gametype name "robbery", 3.19 row 44 MPUI_ROBBERY)

	Objective:  OBJECTIVES_ROBBERY "seize the enemy's gold" / ROBBERY_OBJECTIVES_HINT "take the gold and bring it back
	            to base". From 3.19's ROBBERY_* texts: hold Use at the enemy's box to take gold
	            (ROBBERY_CARRIED_COINS_HINT), a carrier is full at scr_robbery_carry bars (ROBBERY_CARRIED_COINS_FULL_HINT,
	            3), an empty box gives nothing (ROBBERY_NO_COIN_IN_BOX_HINT), walking into your own base deposits what you
	            carry (ROBBERY_PLAYER_DELIVER_COIN_HINT, ROBBERY_COINS_DELIVERED), a killed carrier drops it
	            (ROBBERY_COINS_DROPPED) and anyone can pick it up (ROBBERY_COINS_PICKED); a defender who picks up their
	            own gold puts it back in their box on the spot (OBJECTIVES_ROBBERY_INTERCEPTED).
	Score:      team score = bars deposited (OBJECTIVES_ROBBERY_DELIVERED); score limit scr_robbery_scorelimit (10),
	            each box starts with scr_robbery_boxGold (15); time scr_robbery_timelimit (10), more gold wins.
	Bases:      3.19 maps carry no robbery entities (checked on 37 map zones); the boxes are the maps' Capture the Flag
	            zones (ctf_zone_allies / ctf_zone_axis).
	The box / bar models and the money HUD of 3.19 (common_gametype_mp strings, $ amounts) are not ported; dropped gold
	uses the dogtag model.
*/

main()
{
	if ( getdvar( "mapname" ) == "mp_background" )
		return;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();

	registerTimeLimitDvar( level.gameType, 10, 0, 1440 );
	registerScoreLimitDvar( level.gameType, 10, 0, 500 );
	registerRoundLimitDvar( level.gameType, 1, 0, 10 );
	registerWinLimitDvar( level.gameType, 1, 0, 10 );
	registerNumLivesDvar( level.gameType, 0, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 1 );

	level.teamBased = true;
	level.robCarry = r1m_dvarInt( "scr_robbery_carry", 3 );
	level.robBoxGold = r1m_dvarInt( "scr_robbery_boxGold", 15 );
	level.robModel = "prop_dogtags_friend";
	precacheModel( level.robModel );
	precacheString( &"ROBBERY_CARRIED_COINS_HINT" );
	precacheString( &"ROBBERY_CARRIED_COINS_FULL_HINT" );
	precacheString( &"ROBBERY_NO_COIN_IN_BOX_HINT" );
	precacheString( &"ROBBERY_COINS_DELIVERED" );
	precacheString( &"ROBBERY_COINS_DROPPED" );
	precacheString( &"ROBBERY_COINS_PICKED" );

	level.onStartGameType = ::onStartGameType;
	level.getSpawnPoint = ::getSpawnPoint;
	level.onPlayerKilled = ::onPlayerKilled;

	game["dialog"]["gametype"] = "captureflag";
}

onStartGameType()
{
	setClientNameMode( "auto_change" );
	if ( !isDefined( game["switchedsides"] ) )
		game["switchedsides"] = false;

	setObjectiveText( "allies", &"OBJECTIVES_ROBBERY" );
	setObjectiveText( "axis", &"OBJECTIVES_ROBBERY" );
	setObjectiveScoreText( "allies", &"OBJECTIVES_ROBBERY_DELIVERED" );
	setObjectiveScoreText( "axis", &"OBJECTIVES_ROBBERY_DELIVERED" );
	setObjectiveHintText( "allies", &"ROBBERY_OBJECTIVES_HINT" );
	setObjectiveHintText( "axis", &"ROBBERY_OBJECTIVES_HINT" );

	r1m_setupTDMSpawns();
	allowed[0] = "ctf";
	maps\mp\gametypes\_gameobjects::main( allowed );

	maps\mp\gametypes\_rank::registerScoreInfo( "rob_deliver", 50 );

	level thread rob_main();
}

getSpawnPoint()
{
	return r1m_getSpawnPointTDM();
}

rob_base( team )
{
	t = team;
	if ( game["switchedsides"] )
		t = getOtherTeam( team );
	ents = getEntArray( "ctf_zone_" + t, "targetname" );
	if ( ents.size )
		return ents[0];
	return undefined;
}

rob_main()
{
	level endon( "game_ended" );
	level.robBase["allies"] = rob_base( "allies" );
	level.robBase["axis"] = rob_base( "axis" );
	if ( !isDefined( level.robBase["allies"] ) || !isDefined( level.robBase["axis"] ) )
	{
		codolPrintLn( "robbery: map " + getDvar( "mapname" ) + " has no ctf_zone_allies / ctf_zone_axis, ending the game" );
		gameFlagWait( "prematch_done" );
		thread maps\mp\gametypes\_gamelogic::endGame( "tie", game["strings"]["time_limit_reached"] );
		return;
	}
	level.robGold["allies"] = level.robBoxGold;
	level.robGold["axis"] = level.robBoxGold;

	gameFlagWait( "prematch_done" );
	while ( !( isDefined( level.gameEnded ) && level.gameEnded ) )
	{
		wait 0.5;
		foreach ( player in level.players )
		{
			if ( !isAlive( player ) || player.sessionstate != "playing" )
				continue;
			team = player.pers["team"];
			if ( team != "allies" && team != "axis" )
				continue;
			if ( !isDefined( player.robCarried ) )
				player.robCarried = 0;
			enemy = getOtherTeam( team );

			// deposit at home
			if ( player.robCarried > 0 && player isTouching( level.robBase[ team ] ) )
			{
				n = player.robCarried;
				player.robCarried = 0;
				maps\mp\gametypes\_gamescore::giveTeamScoreForObjective( team, n );
				maps\mp\gametypes\_gamescore::givePlayerScore( "rob_deliver", player, undefined );
				player iPrintLnBold( &"ROBBERY_COINS_DELIVERED" );
				playSoundOnPlayers( "mp_war_objective_taken", team );
				playSoundOnPlayers( "mp_war_objective_lost", enemy );
				continue;
			}

			// take from the enemy box, one bar per half second of Use
			if ( player isTouching( level.robBase[ enemy ] ) && player r1m_usePressed() )
			{
				if ( player.robCarried >= level.robCarry )
					player iPrintLn( &"ROBBERY_CARRIED_COINS_FULL_HINT" );
				else if ( level.robGold[ enemy ] <= 0 )
					player iPrintLn( &"ROBBERY_NO_COIN_IN_BOX_HINT" );
				else
				{
					level.robGold[ enemy ]--;
					player.robCarried++;
					player playLocalSound( "mp_suitcase_pickup" );
				}
			}
		}
	}
}

onPlayerKilled( eInflictor, attacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, psOffsetTime, deathAnimDuration, lifeId )
{
	if ( !isDefined( self.robCarried ) || self.robCarried <= 0 )
		return;
	n = self.robCarried;
	self.robCarried = 0;
	self iPrintLn( &"ROBBERY_COINS_DROPPED" );
	// the gold belongs to the box of the team the carrier stole it from
	owner = getOtherTeam( self.pers["team"] );
	pile = spawn( "script_model", self.origin + ( 0, 0, 14 ) );
	pile setModel( level.robModel );
	pile.robCount = n;
	pile.robOwner = owner;
	pile thread r1m_pollPickup( 48, ::rob_pileFilter, ::rob_takePile, 60 );
}

rob_pileFilter( player )
{
	if ( player.pers["team"] == self.robOwner )
		return true;
	if ( !isDefined( player.robCarried ) )
		player.robCarried = 0;
	return player.robCarried < level.robCarry;
}

rob_takePile( player )
{
	if ( player.pers["team"] == self.robOwner )
	{
		// intercepted: straight back into the owners' box
		level.robGold[ self.robOwner ] += self.robCount;
		player playLocalSound( "mp_war_objective_taken" );
	}
	else
	{
		room = level.robCarry - player.robCarried;
		take = self.robCount;
		if ( take > room )
		{
			// what does not fit goes back to the box it came from
			level.robGold[ self.robOwner ] += take - room;
			take = room;
		}
		player.robCarried += take;
		player iPrintLn( &"ROBBERY_COINS_PICKED" );
		player playLocalSound( "mp_suitcase_pickup" );
	}
	self delete();
}
