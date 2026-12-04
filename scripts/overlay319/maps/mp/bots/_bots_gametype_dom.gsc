#include maps\mp\bots\_bots_util;

// CoDOL 3.19 domination objective AI.
// Ground truth: scripts/overlay319/maps/mp/gametypes/dom.gsc
//   level.flags[i]          map trigger; level.flags[i] getFlagTeam() -> "allies"/"axis"/"neutral"
//   level.flags[i].useObj   the flag use object (10 s capture)
// No goal is invented when no flags exist: the bot falls back to personality roam.

dom_has_objectives()
{
	if ( !isDefined( level.flags ) )
		return false;
	return level.flags.size > 0;
}

// dom.gsc defines getFlagTeam() as self.useObj's owner; that function lives in
// the gametype script, so the bot module reads the use object directly.
dom_owner_team( flag )
{
	if ( !isDefined( flag ) )
		return "neutral";
	team = undefined;
	if ( isDefined( flag.useObj ) )
		team = flag.useObj maps\mp\gametypes\_gameobjects::getOwnerTeam();
	if ( !isDefined( team ) )
		return "neutral";
	return team;
}

bot_dom_think()
{
	self endon( "death" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	if ( !dom_has_objectives() )
	{
		return;
	}

	for ( ;; )
	{
		if ( !self bot_is_remote_or_busy() )
			self dom_update();
		wait ( 1.2 + randomFloat( 0.9 ) );
	}
}

dom_update()
{
	myTeam = self bot_side();
	if ( !isDefined( myTeam ) )
		return;

	owned = 0;
	enemyOwned = 0;
	bestCapture = undefined;
	bestCaptureDist = undefined;
	bestDefend = undefined;
	bestDefendDist = undefined;

	for ( i = 0; i < level.flags.size; i++ )
	{
		flag = level.flags[i];
		if ( !isDefined( flag ) )
			continue;

		owner = flag dom_owner_team();
		d = distanceSquared( self.origin, flag.origin );

		if ( owner == myTeam )
		{
			owned++;
			if ( !isDefined( bestDefendDist ) || d < bestDefendDist )
			{
				bestDefendDist = d;
				bestDefend = flag;
			}
			continue;
		}

		if ( owner == "neutral" )
			d = d * 0.7;
		else
			enemyOwned++;

		if ( !isDefined( bestCaptureDist ) || d < bestCaptureDist )
		{
			bestCaptureDist = d;
			bestCapture = flag;
		}
	}

	if ( !isDefined( bestCapture ) )
	{
		if ( isDefined( bestDefend ) )
			self bot_force_goal( bestDefend.origin, 160, "guard", 18 );
		return;
	}

	// Holding all but one flag while not trailing is a spawn trap, not a win:
	// defend instead of pushing the last flag. Only the trailing team may 3-cap.
	keepDefense = false;
	if ( owned == level.flags.size - 1 && enemyOwned == 0 && level.flags.size > 2 )
	{
		otherTeam = myTeam;
		if ( myTeam == "allies" )
			otherTeam = "axis";
		else if ( myTeam == "axis" )
			otherTeam = "allies";
		myScore = maps\mp\gametypes\_gamescore::_getTeamScore( myTeam );
		theirScore = maps\mp\gametypes\_gamescore::_getTeamScore( otherTeam );
		if ( !isDefined( myScore ) || !isDefined( theirScore ) || myScore >= theirScore )
			keepDefense = true;
	}
	else if ( owned >= 2 && enemyOwned >= 1 && isDefined( bestDefend ) && randomInt( 100 ) < 20 )
	{
		keepDefense = true;
	}

	if ( keepDefense && isDefined( bestDefend ) )
	{
		self bot_force_goal( bestDefend.origin, 160, "guard", 16 );
		return;
	}

	self bot_force_goal( bestCapture.origin, 96, "objective", 18 );

	// dom.gsc captures through a use object (setUseTime 10 s): standing inside
	// the trigger is not enough, the player must hold USE on it.
	if ( distanceSquared( self.origin, bestCapture.origin ) < 6400.0 )
	{
		if ( !isDefined( self.botBusyUseUntil ) || getTime() >= self.botBusyUseUntil )
		{
			self pressUseButton( 11.0 );
			self.botBusyUseUntil = getTime() + 11000;
		}
	}
}
