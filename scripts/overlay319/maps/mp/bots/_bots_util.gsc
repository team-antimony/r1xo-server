// CoDOL 3.19 Bot Utility & Spatial Helpers
// Wraps native codol_bot.c / codol_actor_lifecycle.cpp builtins for high-level GSC AI.

bot_btn_fire()
{
    return 1;
}

bot_btn_sprint()
{
    return 2;
}

bot_btn_melee()
{
    return 4;
}

bot_btn_reload()
{
    return 16;
}

bot_btn_use()
{
    return 40;
}

bot_btn_prone()
{
    return 256;
}

bot_btn_crouch()
{
    return 512;
}

bot_btn_jump()
{
    return 1024;
}

bot_btn_ads()
{
    return 2048;
}

bot_btn_lethal()
{
    return 16384;
}

bot_btn_tactical()
{
    return 32768;
}

bot_is_combat_bot( player )
{
    if ( !isDefined( player ) )
        return false;
    if ( isDefined( player.codolCombatBot ) && player.codolCombatBot )
        return true;
    if ( isDefined( player.pers ) && isDefined( player.pers["codolCombatBot"] ) && player.pers["codolCombatBot"] )
        return true;
    return false;
}

bot_is_alive_participant( player )
{
    if ( !isDefined( player ) || !isPlayer( player ) )
        return false;
    if ( !isAlive( player ) || player.health <= 0 )
        return false;
    if ( isDefined( player.sessionstate ) && player.sessionstate != "playing" )
        return false;
    if ( isDefined( player.team ) && player.team == "spectator" )
        return false;
    return true;
}

bot_get_strategy_level()
{
    tier = getDvar( "sv_botDifficulty" );
    if ( tier == "recruit" )
        return 0;
    if ( tier == "regular" )
        return 1;
    if ( tier == "hardened" )
        return 2;
    if ( tier == "veteran" )
        return 3;
    return 1;
}

bot_is_remote_or_busy()
{
    if ( !isAlive( self ) || self.health <= 0 )
        return true;
    if ( isDefined( self.usingRemote ) )
        return true;
    if ( isDefined( self.selectingLocation ) )
        return true;
    if ( isDefined( self.codolRewardActivationBusy ) && self.codolRewardActivationBusy )
        return true;
    if ( isDefined( self.botUsingKillstreak ) && self.botUsingKillstreak )
        return true;
    if ( isDefined( self.isPlanting ) && self.isPlanting )
        return true;
    if ( isDefined( self.isDefusing ) && self.isDefusing )
        return true;
    if ( isDefined( self.botBusyUseUntil ) && getTime() < self.botBusyUseUntil )
        return true;
    if ( isDefined( self.lastStand ) && self.lastStand )
        return true;
    return false;
}

// ============================================================================
// Waypoint Graph Cache & Spatial Queries
// ============================================================================

bot_init_waypoints()
{
    if ( isDefined( level.botWaypointsReady ) && level.botWaypointsReady )
        return;

    level.botWaypoints = codol_getWalkableWaypoints();
    if ( !isDefined( level.botWaypoints ) )
        level.botWaypoints = [];

    if ( level.botWaypoints.size == 0 )
    {
        // Fallback to map spawn entities if walkable waypoints came back empty
        spawns = getEntArray( "mp_tdm_spawn", "classname" );
        for ( i = 0; i < spawns.size; i++ )
            level.botWaypoints[level.botWaypoints.size] = spawns[i].origin;
    }

    level.botWaypointSkyOpen = [];
    level.botTriggerProbe = spawn( "script_origin", ( 0, 0, 0 ) );
    level.botWaypointsReady = true;
}

bot_is_waypoint_sky_open( index )
{
    if ( !isDefined( level.botWaypoints ) || index < 0 || index >= level.botWaypoints.size )
        return false;

    if ( isDefined( level.botWaypointSkyOpen[index] ) )
        return level.botWaypointSkyOpen[index];

    pt = level.botWaypoints[index];
    tr = bulletTrace( pt + ( 0, 0, 24 ), pt + ( 0, 0, 1600 ), false, undefined );
    open = false;
    if ( isDefined( tr ) && isDefined( tr["fraction"] ) && tr["fraction"] >= 0.98 )
        open = true;

    level.botWaypointSkyOpen[index] = open;
    return open;
}

bot_is_point_outdoors( origin )
{
    idx = bot_find_nearest_waypoint_index( origin );
    if ( idx >= 0 && distanceSquared( level.botWaypoints[idx], origin ) < 160 * 160 )
        return bot_is_waypoint_sky_open( idx );

    tr = bulletTrace( origin + ( 0, 0, 24 ), origin + ( 0, 0, 1600 ), false, undefined );
    if ( isDefined( tr ) && isDefined( tr["fraction"] ) && tr["fraction"] >= 0.98 )
        return true;
    return false;
}

bot_find_nearest_waypoint_index( origin )
{
    if ( !isDefined( level.botWaypoints ) || level.botWaypoints.size == 0 )
        return -1;

    bestIdx = -1;
    bestDistSq = 999999999.0;
    count = level.botWaypoints.size;
    for ( i = 0; i < count; i++ )
    {
        dSq = distanceSquared( level.botWaypoints[i], origin );
        if ( dSq < bestDistSq )
        {
            bestDistSq = dSq;
            bestIdx = i;
        }
    }
    return bestIdx;
}

bot_find_nearest_waypoint( origin )
{
    idx = bot_find_nearest_waypoint_index( origin );
    if ( idx >= 0 )
        return level.botWaypoints[idx];
    return origin;
}

bot_get_waypoints_in_radius( center, maxRadius, minRadius, maxZDiff )
{
    result = [];
    if ( !isDefined( level.botWaypoints ) || level.botWaypoints.size == 0 )
        return result;

    if ( !isDefined( minRadius ) )
        minRadius = 0;
    if ( !isDefined( maxZDiff ) )
        maxZDiff = 512;

    maxSq = maxRadius * maxRadius;
    minSq = minRadius * minRadius;
    count = level.botWaypoints.size;
    step = 1;
    start = 0;
    if ( count > 256 )
    {
        step = int( count / 256 );
        if ( step < 1 )
            step = 1;
        start = randomInt( step );
    }

    for ( i = start; i < count; i += step )
    {
        wp = level.botWaypoints[i];
        dz = wp[2] - center[2];
        if ( dz < 0 )
            dz = 0 - dz;
        if ( dz > maxZDiff )
            continue;

        dSq = distanceSquared( wp, center );
        if ( dSq > maxSq || dSq < minSq )
            continue;

        result[result.size] = wp;
        if ( result.size >= 64 )
            break;
    }
    return result;
}

bot_get_waypoint_indices_in_radius( center, maxRadius, minRadius, maxZDiff )
{
    result = [];
    if ( !isDefined( level.botWaypoints ) || level.botWaypoints.size == 0 )
        return result;

    if ( !isDefined( minRadius ) )
        minRadius = 0;
    if ( !isDefined( maxZDiff ) )
        maxZDiff = 512;

    maxSq = maxRadius * maxRadius;
    minSq = minRadius * minRadius;
    count = level.botWaypoints.size;
    step = 1;
    start = 0;
    if ( count > 256 )
    {
        step = int( count / 256 );
        if ( step < 1 )
            step = 1;
        start = randomInt( step );
    }

    for ( i = start; i < count; i += step )
    {
        wp = level.botWaypoints[i];
        dz = wp[2] - center[2];
        if ( dz < 0 )
            dz = 0 - dz;
        if ( dz > maxZDiff )
            continue;

        dSq = distanceSquared( wp, center );
        if ( dSq > maxSq || dSq < minSq )
            continue;

        result[result.size] = i;
        if ( result.size >= 64 )
            break;
    }
    return result;
}

bot_get_waypoints_in_trigger( trigger, fallbackCenter, fallbackRadius )
{
    result = [];
    if ( !isDefined( fallbackRadius ) )
        fallbackRadius = 160;
    if ( !isDefined( fallbackCenter ) && isDefined( trigger ) )
        fallbackCenter = trigger.origin;

    if ( !isDefined( level.botWaypoints ) || level.botWaypoints.size == 0 )
    {
        if ( isDefined( fallbackCenter ) )
            result[0] = fallbackCenter;
        return result;
    }

    if ( isDefined( trigger ) && isDefined( level.botTriggerProbe ) )
    {
        searchCenter = trigger.origin;
        if ( isDefined( fallbackCenter ) )
            searchCenter = fallbackCenter;

        near = bot_get_waypoints_in_radius( searchCenter, 650, 0, 220 );
        for ( i = 0; i < near.size; i++ )
        {
            wp = near[i];
            level.botTriggerProbe.origin = wp + ( 0, 0, 20 );
            if ( level.botTriggerProbe isTouching( trigger ) )
                result[result.size] = wp;
        }
    }

    if ( result.size == 0 && isDefined( fallbackCenter ) )
    {
        result = bot_get_waypoints_in_radius( fallbackCenter, fallbackRadius, 0, 128 );
        if ( result.size == 0 )
            result[0] = bot_find_nearest_waypoint( fallbackCenter );
    }

    return result;
}

bot_point_claimed_by_ally( point, claimRadius )
{
    if ( !isDefined( level.players ) )
        return false;

    radSq = claimRadius * claimRadius;
    for ( i = 0; i < level.players.size; i++ )
    {
        other = level.players[i];
        if ( !bot_is_alive_participant( other ) || other == self )
            continue;
        if ( level.teamBased && isDefined( self.team ) && isDefined( other.team ) && other.team != self.team )
            continue;

        if ( distanceSquared( other.origin, point ) < radSq )
            return true;
        if ( isDefined( other.botScriptGoalPos ) && distanceSquared( other.botScriptGoalPos, point ) < radSq )
            return true;
    }
    return false;
}

bot_pick_unclaimed_waypoint( candidates, claimRadius )
{
    if ( !isDefined( candidates ) || candidates.size == 0 )
        return undefined;

    if ( !isDefined( claimRadius ) )
        claimRadius = 110;

    unclaimed = [];
    limit = candidates.size;
    // Sample at most 24 candidates if the list is large so we never burn script ops
    step = 1;
    if ( limit > 24 )
        step = int( limit / 24 );
    if ( step < 1 )
        step = 1;

    for ( i = 0; i < limit; i += step )
    {
        pt = candidates[i];
        if ( !self bot_point_claimed_by_ally( pt, claimRadius ) )
            unclaimed[unclaimed.size] = pt;
    }

    if ( unclaimed.size > 0 )
        return unclaimed[randomInt( unclaimed.size )];

    return candidates[randomInt( candidates.size )];
}

// ============================================================================
// Script Goal Priority, Timeout & Combat-Engagement Yield
// ============================================================================

bot_goal_priority( goalType )
{
    if ( !isDefined( goalType ) || goalType == "none" )
        return 0;
    if ( goalType == "roam" )
        return 10;
    if ( goalType == "camp" )
        return 20;
    if ( goalType == "patrol" )
        return 25;
    if ( goalType == "guard" )
        return 30;
    if ( goalType == "objective" )
        return 40;
    if ( goalType == "tactical" )
        return 50;
    if ( goalType == "critical" )
        return 60;
    return 15;
}

bot_get_goal_type()
{
    if ( !isDefined( self.botScriptGoalType ) )
        return "none";
    if ( isDefined( self.botScriptGoalExpire ) && self.botScriptGoalExpire > 0 && getTime() > self.botScriptGoalExpire )
        return "none";
    if ( !self hasScriptGoal() && !isDefined( self.botGoalYieldedForCombat ) )
        return "none";
    return self.botScriptGoalType;
}

bot_has_goal( optionalType )
{
    curType = self bot_get_goal_type();
    if ( curType == "none" )
        return false;
    if ( isDefined( optionalType ) && curType != optionalType )
        return false;
    return true;
}

bot_has_tactical_goal()
{
    curType = self bot_get_goal_type();
    return bot_goal_priority( curType ) >= 30;
}

bot_vectors_are_equal( a, b )
{
    if ( !isDefined( a ) || !isDefined( b ) )
        return false;
    return distanceSquared( a, b ) < 4.0;
}

bot_set_goal( pos, radius, goalType, timeoutSec )
{
    if ( !isDefined( pos ) )
        return false;
    if ( !isDefined( radius ) || radius < 16 )
        radius = 32;
    if ( !isDefined( goalType ) )
        goalType = "roam";
    if ( !isDefined( timeoutSec ) )
        timeoutSec = 25.0;

    curType = self bot_get_goal_type();
    if ( curType != "none" )
    {
        curPrio = bot_goal_priority( curType );
        newPrio = bot_goal_priority( goalType );
        if ( newPrio < curPrio )
            return false;
    }

    self.botScriptGoalPos = pos;
    self.botScriptGoalRadius = radius;
    self.botScriptGoalType = goalType;
    self.botScriptGoalExpire = getTime() + int( timeoutSec * 1000.0 );
    self.botGoalYieldedForCombat = undefined;

    // Only hand the goal to native movement immediately if we are not yielding to a live firefight
    if ( goalType == "critical" || !isDefined( self codol_botKnownEnemy( 1200 ) ) )
        self setScriptGoal( pos, radius );
    else
        self.botGoalYieldedForCombat = true;

    self notify( "bot_goal_changed" );
    return true;
}

bot_clear_goal()
{
    self.botScriptGoalPos = undefined;
    self.botScriptGoalRadius = undefined;
    self.botScriptGoalType = "none";
    self.botScriptGoalExpire = 0;
    self.botGoalYieldedForCombat = undefined;
    self clearScriptGoal();
    self notify( "bot_goal_changed" );
}

// ============================================================================
// Shared helpers for the per-gametype objective modules
// ============================================================================

bot_side()
{
    if ( isDefined( self.team ) && ( self.team == "allies" || self.team == "axis" ) )
        return self.team;
    if ( isDefined( self.pers ) && isDefined( self.pers["team"] ) )
        return self.pers["team"];
    return undefined;
}

bot_team_score( team )
{
    if ( !isDefined( team ) )
        return undefined;
    return maps\mp\gametypes\_gamescore::_getTeamScore( team );
}

// Local copy: maps\mp\_utility::getOtherTeam is not visible to overlay bot
// scripts compiled through codol_scriptNativeOverlay.
bot_other_team( team )
{
    if ( team == "allies" )
        return "axis";
    if ( team == "axis" )
        return "allies";
    return undefined;
}

// Replace a goal even when the new type has lower priority (capture -> defend).
// Re-setting the same target/type every think would restart the native goal
// and the personality timers every second, so identical targets are skipped.
bot_force_goal( pos, radius, goalType, timeoutSec )
{
    if ( !isDefined( pos ) )
        return false;
    if ( isDefined( self.botScriptGoalPos ) && distanceSquared( self.botScriptGoalPos, pos ) < 4096.0 && self bot_has_goal( goalType ) )
        return false;
    self bot_clear_goal();
    if ( getDvarInt( "scr_codol_bot_goal_log" ) > 0 )
        codolPrintLn( "CoDOL bot objective: " + self.name + " " + goalType );
    return self bot_set_goal( pos, radius, goalType, timeoutSec );
}

// Harmonizes GSC script goals with codol_bot.c's native combat_move / retreat_think:
// When codol_bot.c has b->scriptGoal == 1, it suppresses stopping to strafe/cover so
// scripted objectives can force movement or hold a spot. Yielding non-critical goals
// during an active firefight lets bots strafe, crouch, drop-shot, and use cover natively,
// then immediately resume their objective goal once the threat clears.
bot_combat_yield_watcher()
{
    self notify( "bot_combat_yield_watcher" );
    self endon( "bot_combat_yield_watcher" );
    self endon( "death" );
    self endon( "disconnect" );
    level endon( "game_ended" );

    for ( ;; )
    {
        wait 0.25;

        if ( !isAlive( self ) || self.health <= 0 )
            continue;

        if ( isDefined( self.botScriptGoalExpire ) && self.botScriptGoalExpire > 0 && getTime() > self.botScriptGoalExpire )
        {
            if ( self.botScriptGoalType != "critical" )
                self bot_clear_goal();
            continue;
        }

        if ( !isDefined( self.botScriptGoalPos ) || !isDefined( self.botScriptGoalType ) || self.botScriptGoalType == "none" )
            continue;

        // Critical goals (planting, defusing, contesting active hill, crate capture) never yield
        if ( self.botScriptGoalType == "critical" )
            continue;

        enemy = self codol_botKnownEnemy( 1200 );
        if ( isDefined( enemy ) )
        {
            if ( !isDefined( self.botGoalYieldedForCombat ) )
            {
                self.botGoalYieldedForCombat = true;
                self clearScriptGoal();
            }
        }
        else if ( isDefined( self.botGoalYieldedForCombat ) )
        {
            if ( !isDefined( self codol_botKnownEnemy( 1600 ) ) )
            {
                self.botGoalYieldedForCombat = undefined;
                if ( isDefined( self.botScriptGoalPos ) )
                    self setScriptGoal( self.botScriptGoalPos, self.botScriptGoalRadius );
            }
        }
    }
}

bot_waittill_goal_or_fail( timeoutSec, endEvent1, endEvent2 )
{
    self endon( "death" );
    self endon( "disconnect" );
    level endon( "game_ended" );

    if ( !isDefined( timeoutSec ) || timeoutSec <= 0 )
        timeoutSec = 15.0;

    deadline = getTime() + int( timeoutSec * 1000.0 );
    goalPos = self.botScriptGoalPos;
    goalRad = self.botScriptGoalRadius;
    if ( !isDefined( goalRad ) || goalRad < 24 )
        goalRad = 32;

    while ( getTime() < deadline )
    {
        if ( isDefined( goalPos ) && distanceSquared( self.origin, goalPos ) <= ( goalRad + 16 ) * ( goalRad + 16 ) )
            return "goal";

        msg = self common_scripts\utility::waittill_any_timeout( 0.5, "goal", "bad_path", "bot_goal_changed", endEvent1, endEvent2 );
        if ( !isDefined( msg ) || msg == "timeout" )
        {
            if ( !self hasScriptGoal() && !isDefined( self.botGoalYieldedForCombat ) )
                return "bad_path";
            continue;
        }
        if ( msg == "goal" )
            return "goal";
        if ( msg == "bad_path" )
            return "bad_path";
        return msg;
    }

    return "timeout";
}

bot_waittill_out_of_combat_or_time( maxWaitMs )
{
    self endon( "death" );
    self endon( "disconnect" );
    level endon( "game_ended" );

    if ( maxWaitMs <= 0 )
        return;
    if ( maxWaitMs > 4000 )
        maxWaitMs = 4000;

    endTime = getTime() + int( maxWaitMs );
    while ( getTime() < endTime )
    {
        if ( !isDefined( self codol_botKnownEnemy( 1200 ) ) )
            return;
        wait 0.2;
    }
}

// ============================================================================
// Team, Enemy & Threat Cluster Queries
// ============================================================================

bot_get_teammates( includeSelf )
{
    list = [];
    if ( !level.teamBased || !isDefined( self.team ) || !isDefined( level.players ) )
    {
        if ( isDefined( includeSelf ) && includeSelf && bot_is_alive_participant( self ) )
            list[0] = self;
        return list;
    }

    for ( i = 0; i < level.players.size; i++ )
    {
        p = level.players[i];
        if ( !bot_is_alive_participant( p ) )
            continue;
        if ( !isDefined( includeSelf ) || !includeSelf )
        {
            if ( p == self )
                continue;
        }
        if ( isDefined( p.team ) && p.team == self.team )
            list[list.size] = p;
    }
    return list;
}

bot_get_enemies()
{
    list = [];
    if ( !isDefined( level.players ) )
        return list;

    for ( i = 0; i < level.players.size; i++ )
    {
        p = level.players[i];
        if ( !bot_is_alive_participant( p ) || p == self )
            continue;
        if ( level.teamBased && isDefined( self.team ) && isDefined( p.team ) && p.team == self.team )
            continue;
        list[list.size] = p;
    }
    return list;
}

bot_count_allies_near( pos, radius )
{
    count = 0;
    if ( !level.teamBased || !isDefined( self.team ) || !isDefined( level.players ) )
        return 0;

    radSq = radius * radius;
    for ( i = 0; i < level.players.size; i++ )
    {
        p = level.players[i];
        if ( !bot_is_alive_participant( p ) || p == self )
            continue;
        if ( isDefined( p.team ) && p.team == self.team && distanceSquared( p.origin, pos ) <= radSq )
            count++;
    }
    return count;
}

bot_count_enemies_near( pos, radius )
{
    count = 0;
    if ( !isDefined( level.players ) )
        return 0;

    radSq = radius * radius;
    for ( i = 0; i < level.players.size; i++ )
    {
        p = level.players[i];
        if ( !bot_is_alive_participant( p ) || p == self )
            continue;
        if ( level.teamBased && isDefined( self.team ) && isDefined( p.team ) && p.team == self.team )
            continue;
        if ( distanceSquared( p.origin, pos ) <= radSq )
            count++;
    }
    return count;
}

bot_find_enemy_cluster_center( clusterRadius, requireOutdoors )
{
    enemies = self bot_get_enemies();
    if ( enemies.size == 0 )
        return undefined;

    if ( !isDefined( clusterRadius ) )
        clusterRadius = 600;

    bestPos = undefined;
    bestScore = -1;
    radSq = clusterRadius * clusterRadius;

    for ( i = 0; i < enemies.size; i++ )
    {
        cand = enemies[i].origin;
        if ( isDefined( requireOutdoors ) && requireOutdoors && !bot_is_point_outdoors( cand ) )
            continue;

        // Avoid dropping strikes right on our own head or teammates
        if ( distanceSquared( cand, self.origin ) < 350 * 350 )
            continue;
        allyCount = self bot_count_allies_near( cand, 320 );
        if ( allyCount > 0 )
            continue;

        score = 1;
        for ( j = 0; j < enemies.size; j++ )
        {
            if ( i != j && distanceSquared( enemies[j].origin, cand ) <= radSq )
                score++;
        }

        if ( score > bestScore )
        {
            bestScore = score;
            bestPos = cand;
        }
    }

    return bestPos;
}

bot_sort_by_closest( origin, items )
{
    sorted = [];
    for ( i = 0; i < items.size; i++ )
        sorted[i] = items[i];

    for ( i = 0; i < sorted.size - 1; i++ )
    {
        bestIdx = i;
        bestPos = sorted[i].origin;
        if ( !isDefined( bestPos ) && isDefined( sorted[i].curOrigin ) )
            bestPos = sorted[i].curOrigin;
        bestDist = distanceSquared( origin, bestPos );

        for ( j = i + 1; j < sorted.size; j++ )
        {
            posJ = sorted[j].origin;
            if ( !isDefined( posJ ) && isDefined( sorted[j].curOrigin ) )
                posJ = sorted[j].curOrigin;
            d = distanceSquared( origin, posJ );
            if ( d < bestDist )
            {
                bestDist = d;
                bestIdx = j;
            }
        }

        if ( bestIdx != i )
        {
            tmp = sorted[i];
            sorted[i] = sorted[bestIdx];
            sorted[bestIdx] = tmp;
        }
    }

    return sorted;
}

// Defend/capture status queries shared between _bots_strategy, _bots_personality, and gametypes
bot_is_defending()
{
    return isDefined( self.bot_defending ) && self.bot_defending;
}

bot_is_capturing()
{
    if ( !self bot_is_defending() )
        return false;
    return self.bot_defending_type == "capture" || self.bot_defending_type == "capture_zone";
}

bot_is_protecting()
{
    if ( !self bot_is_defending() )
        return false;
    return self.bot_defending_type == "protect";
}

bot_is_patrolling()
{
    if ( !self bot_is_defending() )
        return false;
    return self.bot_defending_type == "patrol";
}

bot_is_guarding_player( player )
{
    if ( !self bot_is_defending() || self.bot_defending_type != "bodyguard" )
        return false;
    return isDefined( self.bot_defend_player_guarding ) && self.bot_defend_player_guarding == player;
}

bot_is_defending_point( point )
{
    if ( !self bot_is_defending() || !isDefined( self.bot_defending_center ) || !isDefined( point ) )
        return false;
    return distanceSquared( self.bot_defending_center, point ) < 64 * 64;
}

