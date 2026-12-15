// CoDOL 3.19 Bot Tactical Strategy Primitives
// Adapted from Infinity Ward's _bots_strategy.gsc for waypoint-driven squad roles:
//   bot_capture_point, bot_capture_zone, bot_protect_point,
//   bot_patrol_area, bot_guard_player, bot_defend_stop.

#include maps\mp\bots\_bots_util;

bot_capture_point( point, radius, optionalParams )
{
    if ( !isDefined( radius ) || radius < 48 )
        radius = 128;
    self thread bot_defend_think( point, radius, "capture", undefined, undefined, optionalParams );
}

bot_capture_zone( point, nodes, captureTrigger, optionalParams )
{
    zoneRadius = 160;
    if ( isDefined( optionalParams ) && isDefined( optionalParams["radius"] ) )
        zoneRadius = optionalParams["radius"];
    self thread bot_defend_think( point, zoneRadius, "capture_zone", nodes, captureTrigger, optionalParams );
}

bot_protect_point( point, radius, optionalParams )
{
    if ( !isDefined( radius ) || radius < 160 )
        radius = 550;
    self thread bot_defend_think( point, radius, "protect", undefined, undefined, optionalParams );
}

bot_patrol_area( point, radius, optionalParams )
{
    if ( !isDefined( radius ) || radius < 250 )
        radius = 900;
    self thread bot_defend_think( point, radius, "patrol", undefined, undefined, optionalParams );
}

bot_guard_player( player, radius, optionalParams )
{
    if ( !isDefined( player ) )
        return;
    if ( !isDefined( radius ) || radius < 180 )
        radius = 400;
    self thread bot_defend_think( player, radius, "bodyguard", undefined, undefined, optionalParams );
}

bot_defend_stop()
{
    self notify( "defend_stop" );
    self.bot_defending = false;
    self.bot_defending_type = undefined;
    self.bot_defending_center = undefined;
    self.bot_defending_radius = undefined;
    self.bot_defending_nodes = undefined;
    self.bot_defending_trigger = undefined;
    self.bot_defend_player_guarding = undefined;

    curType = self bot_get_goal_type();
    if ( curType == "guard" || curType == "patrol" || curType == "objective" || curType == "critical" )
        self bot_clear_goal();
}

bot_defense_death_cleanup()
{
    self notify( "bot_defense_death_cleanup" );
    self endon( "bot_defense_death_cleanup" );
    self endon( "defend_stop" );
    self endon( "disconnect" );
    level endon( "game_ended" );

    self waittill( "death" );
    self.bot_defending = false;
    self.bot_defending_type = undefined;
    self.bot_defending_center = undefined;
    self.bot_defend_player_guarding = undefined;
}

bot_monitor_guarded_player( guarded )
{
    self endon( "death" );
    self endon( "disconnect" );
    self endon( "defend_stop" );
    self endon( "started_bot_defend_think" );
    level endon( "game_ended" );

    while ( bot_is_alive_participant( guarded ) )
    {
        self.bot_defending_center = guarded.origin;
        wait 0.4;
    }

    self thread bot_defend_stop();
}

bot_defend_think( defendCenter, defendRadius, defenseType, zoneNodes, captureTrigger, optionalParams )
{
    self notify( "started_bot_defend_think" );
    self endon( "started_bot_defend_think" );
    self endon( "defend_stop" );
    self endon( "death" );
    self endon( "disconnect" );
    level endon( "game_ended" );

    if ( !isDefined( defendCenter ) )
        return;

    // Clear any stale camp or roam goal before starting tactical strategy
    self bot_clear_goal();

    self.bot_defending = true;
    self.bot_defending_type = defenseType;
    self.bot_defending_radius = defendRadius;
    self.bot_defending_nodes = zoneNodes;
    self.bot_defending_trigger = captureTrigger;

    if ( defenseType == "bodyguard" )
    {
        self.bot_defend_player_guarding = defendCenter;
        self.bot_defending_center = defendCenter.origin;
        self thread bot_monitor_guarded_player( defendCenter );
    }
    else
    {
        self.bot_defend_player_guarding = undefined;
        self.bot_defending_center = defendCenter;
    }

    self thread bot_defense_death_cleanup();

    minHoldSec = 5.0;
    maxHoldSec = 10.0;
    goalType = "guard";
    goalRadius = 42;

    if ( defenseType == "capture" || defenseType == "capture_zone" )
    {
        goalType = "objective";
        if ( isDefined( optionalParams ) && isDefined( optionalParams["critical"] ) && optionalParams["critical"] )
            goalType = "critical";
        minHoldSec = 4.0;
        maxHoldSec = 8.0;
        goalRadius = 36;
    }
    else if ( defenseType == "protect" )
    {
        goalType = "guard";
        minHoldSec = 10.0;
        maxHoldSec = 16.0;
        goalRadius = 48;
    }
    else if ( defenseType == "patrol" )
    {
        goalType = "patrol";
        minHoldSec = 0.4;
        maxHoldSec = 1.5;
        goalRadius = 64;
    }
    else if ( defenseType == "bodyguard" )
    {
        goalType = "guard";
        minHoldSec = 2.0;
        maxHoldSec = 3.5;
        goalRadius = 64;
    }

    if ( isDefined( optionalParams ) )
    {
        if ( isDefined( optionalParams["min_goal_time"] ) )
            minHoldSec = optionalParams["min_goal_time"];
        if ( isDefined( optionalParams["max_goal_time"] ) )
            maxHoldSec = optionalParams["max_goal_time"];
        if ( isDefined( optionalParams["override_goal_type"] ) )
            goalType = optionalParams["override_goal_type"];
    }

    for ( ;; )
    {
        if ( self bot_is_remote_or_busy() )
        {
            wait 0.5;
            continue;
        }

        center = self.bot_defending_center;
        if ( defenseType == "bodyguard" )
        {
            if ( !bot_is_alive_participant( self.bot_defend_player_guarding ) )
            {
                self bot_defend_stop();
                return;
            }
            center = self.bot_defend_player_guarding.origin;
            self.bot_defending_center = center;
        }

        chosenSpot = self bot_pick_strategy_spot( center, defendRadius, defenseType, zoneNodes, captureTrigger );
        if ( !isDefined( chosenSpot ) )
            chosenSpot = center;

        if ( !self bot_set_goal( chosenSpot, goalRadius, goalType, 20.0 ) )
        {
            wait 0.5;
            continue;
        }
        res = self bot_waittill_goal_or_fail( 12.0, "defend_stop" );

        if ( res == "bad_path" )
        {
            wait 0.35;
            continue;
        }

        // Hold at the chosen tactical spot before rotating to another angle
        holdSec = minHoldSec;
        if ( maxHoldSec > minHoldSec )
            holdSec = minHoldSec + randomFloat( maxHoldSec - minHoldSec );

        endHold = getTime() + int( holdSec * 1000.0 );
        while ( getTime() < endHold )
        {
            // Bodyguard: re-anchor early if the carrier ran far ahead
            if ( defenseType == "bodyguard" && bot_is_alive_participant( self.bot_defend_player_guarding ) )
            {
                if ( distanceSquared( self.origin, self.bot_defend_player_guarding.origin ) > ( defendRadius * 1.25 ) * ( defendRadius * 1.25 ) )
                {
                    wait 0.25;
                    break;
                }
            }

            // Capturing/protecting: occasionally crouch in place while unengaged
            if ( ( defenseType == "capture" || defenseType == "capture_zone" || defenseType == "protect" ) && !isDefined( self codol_botKnownEnemy( 1000 ) ) )
            {
                if ( randomInt( 100 ) < 45 )
                    self codol_botPressButtons( bot_btn_crouch(), 1.2 );
            }

            wait 0.5;
        }

        wait 0.05;
    }
}

bot_pick_strategy_spot( center, radius, defenseType, zoneNodes, captureTrigger )
{
    if ( defenseType == "capture_zone" )
    {
        if ( isDefined( zoneNodes ) && zoneNodes.size > 0 )
        {
            spot = self bot_pick_unclaimed_waypoint( zoneNodes, 64 );
            if ( isDefined( spot ) )
                return spot;
        }
        if ( isDefined( captureTrigger ) )
        {
            trigNodes = bot_get_waypoints_in_trigger( captureTrigger, center, radius );
            spot = self bot_pick_unclaimed_waypoint( trigNodes, 64 );
            if ( isDefined( spot ) )
                return spot;
        }
    }

    if ( defenseType == "capture" )
    {
        capNodes = bot_get_waypoints_in_radius( center, radius, 0, 96 );
        if ( capNodes.size > 0 )
        {
            spot = self bot_pick_unclaimed_waypoint( capNodes, 56 );
            if ( isDefined( spot ) )
                return spot;
        }
        // Small radial offset around flag/point so multiple bots don't stack on exact center
        ang = randomFloat( 360.0 );
        ofs = 24.0 + randomFloat( 40.0 );
        if ( ofs > radius * 0.7 )
            ofs = radius * 0.5;
        fwd = anglesToForward( ( 0, ang, 0 ) );
        return center + fwd * ofs;
    }

    if ( defenseType == "protect" )
    {
        minRing = radius * 0.30;
        if ( minRing < 96 )
            minRing = 96;
        if ( minRing > 260 )
            minRing = 260;

        ringNodes = bot_get_waypoints_in_radius( center, radius, minRing, 180 );
        if ( ringNodes.size == 0 )
            ringNodes = bot_get_waypoints_in_radius( center, radius + 200, 48, 220 );

        // Prefer perimeter spots that have a sightline back toward the defended objective
        losNodes = [];
        checks = ringNodes.size;
        step = 1;
        if ( checks > 14 )
            step = int( checks / 14 );
        if ( step < 1 )
            step = 1;

        targetEye = center + ( 0, 0, 48 );
        for ( i = 0; i < checks; i += step )
        {
            wp = ringNodes[i];
            if ( self bot_point_claimed_by_ally( wp, 110 ) )
                continue;
            tr = bulletTrace( wp + ( 0, 0, 50 ), targetEye, false, self );
            if ( isDefined( tr ) && isDefined( tr["fraction"] ) && tr["fraction"] >= 0.85 )
                losNodes[losNodes.size] = wp;
        }

        if ( losNodes.size > 0 )
            return losNodes[randomInt( losNodes.size )];

        return self bot_pick_unclaimed_waypoint( ringNodes, 110 );
    }

    if ( defenseType == "bodyguard" )
    {
        guardNodes = bot_get_waypoints_in_radius( center, radius, 110, 160 );
        if ( guardNodes.size > 0 )
            return self bot_pick_unclaimed_waypoint( guardNodes, 96 );
        return bot_find_nearest_waypoint( center );
    }

    // patrol
    patrolNodes = bot_get_waypoints_in_radius( center, radius, 160, 220 );
    if ( patrolNodes.size > 0 )
        return self bot_pick_unclaimed_waypoint( patrolNodes, 128 );

    return bot_find_nearest_waypoint( center );
}
