// CoDOL 3.19 Bot Personalities
// Implements retail CoDOL's 3 personalities (bots.cfg: 1 = Run & Gun, 2 = CQB, 3 = Camper)
// modeled on Infinity Ward's _bots_personality.gsc (2:1 active-to-stationary team ratio).

#include maps\mp\bots\_bots_util;

setup_personalities()
{
    if ( getDvar( "scr_codol_bot_personality" ) == "" )
        setDvar( "scr_codol_bot_personality", 0 );

    level.bot_personality = [];
    level.bot_personality["active"] = [];
    level.bot_personality["active"][0] = "run_and_gun";
    level.bot_personality["active"][1] = "cqb";

    level.bot_personality["stationary"] = [];
    level.bot_personality["stationary"][0] = "camper";

    level.bot_personality_type = [];
    level.bot_personality_type["run_and_gun"] = "active";
    level.bot_personality_type["cqb"] = "active";
    level.bot_personality_type["camper"] = "stationary";

    // IW6 desired ratio: 2 active bots (run_and_gun / cqb) per 1 stationary (camper)
    level.bot_personality_types_desired = [];
    level.bot_personality_types_desired["active"] = 2;
    level.bot_personality_types_desired["stationary"] = 1;

    level.bot_pers_init = [];
    level.bot_pers_init["run_and_gun"] = ::init_personality_run_and_gun;
    level.bot_pers_init["cqb"] = ::init_personality_cqb;
    level.bot_pers_init["camper"] = ::init_personality_camper;

    level.bot_pers_update = [];
    level.bot_pers_update["run_and_gun"] = ::update_personality_run_and_gun;
    level.bot_pers_update["cqb"] = ::update_personality_cqb;
    level.bot_pers_update["camper"] = ::update_personality_camper;
}

bot_forced_personality_from_dvar()
{
    forced = getDvar( "scr_codol_bot_personality" );
    if ( forced == "1" || forced == "run_and_gun" )
        return "run_and_gun";
    if ( forced == "2" || forced == "cqb" )
        return "cqb";
    if ( forced == "3" || forced == "camper" )
        return "camper";
    return undefined;
}

bot_seed_personality_for_serial( serial )
{
    forced = bot_forced_personality_from_dvar();
    if ( isDefined( forced ) )
        return forced;

    slot = serial % 3;
    if ( slot == 0 )
        return "run_and_gun";
    if ( slot == 1 )
        return "cqb";
    return "camper";
}

bot_set_personality( persName )
{
    if ( !isDefined( persName ) || !isDefined( level.bot_personality_type[persName] ) )
        persName = "run_and_gun";

    self.personality = persName;
    if ( isDefined( self.pers ) )
        self.pers["botPersonality"] = persName;

    initFunc = level.bot_pers_init[persName];
    if ( !isDefined( initFunc ) )
        initFunc = level.bot_pers_init["run_and_gun"];
    self [[ initFunc ]]();

    updateFunc = level.bot_pers_update[persName];
    if ( !isDefined( updateFunc ) )
        updateFunc = level.bot_pers_update["run_and_gun"];
    self.personality_update_function = updateFunc;
}

bot_get_personality()
{
    if ( isDefined( self.personality ) )
        return self.personality;
    if ( isDefined( self.pers ) && isDefined( self.pers["botPersonality"] ) )
        return self.pers["botPersonality"];
    return "run_and_gun";
}

// Balances team personalities to 2 active (run_and_gun + cqb) per 1 stationary (camper).
bot_balance_personality()
{
    if ( !isDefined( level.bot_personality ) )
        setup_personalities();

    forced = bot_forced_personality_from_dvar();
    if ( isDefined( forced ) )
    {
        self bot_set_personality( forced );
        self.has_balanced_personality = true;
        return;
    }

    if ( isDefined( self.personalityManuallySet ) && self.personalityManuallySet )
    {
        self bot_set_personality( self bot_get_personality() );
        return;
    }

    // Preserve previously balanced personality across deaths and rounds
    if ( isDefined( self.has_balanced_personality ) && self.has_balanced_personality )
    {
        self bot_set_personality( self bot_get_personality() );
        return;
    }
    if ( isDefined( self.pers ) && isDefined( self.pers["botPersonalityBalanced"] ) && self.pers["botPersonalityBalanced"] )
    {
        self.has_balanced_personality = true;
        self bot_set_personality( self.pers["botPersonality"] );
        return;
    }

    activeCount = 0;
    camperCount = 0;
    rngCount = 0;
    cqbCount = 0;

    if ( isDefined( level.players ) )
    {
        for ( i = 0; i < level.players.size; i++ )
        {
            other = level.players[i];
            if ( !bot_is_combat_bot( other ) || other == self )
                continue;
            if ( level.teamBased && isDefined( self.team ) && isDefined( other.team ) && other.team != self.team )
                continue;
            if ( !isDefined( other.has_balanced_personality ) || !other.has_balanced_personality )
                continue;

            p = other bot_get_personality();
            if ( p == "camper" )
                camperCount++;
            else if ( p == "cqb" )
            {
                activeCount++;
                cqbCount++;
            }
            else
            {
                activeCount++;
                rngCount++;
            }
        }
    }

    // Recruit bots in CoDOL/IW6 botdifficultytable.csv have advancedPersonality = 0;
    // keep Camper count lighter on Recruit so easy bots stay active.
    pickType = "active";
    if ( bot_get_strategy_level() > 0 && activeCount >= ( camperCount + 1 ) * 2 )
        pickType = "stationary";
    else if ( bot_get_strategy_level() == 0 && activeCount >= ( camperCount + 1 ) * 4 )
        pickType = "stationary";

    chosen = "run_and_gun";
    if ( pickType == "stationary" )
    {
        chosen = "camper";
    }
    else
    {
        if ( rngCount > cqbCount )
            chosen = "cqb";
        else if ( cqbCount > rngCount )
            chosen = "run_and_gun";
        else if ( randomInt( 2 ) == 0 )
            chosen = "run_and_gun";
        else
            chosen = "cqb";
    }

    self bot_set_personality( chosen );
    self.has_balanced_personality = true;
    if ( isDefined( self.pers ) )
        self.pers["botPersonalityBalanced"] = true;
}

// ============================================================================
// Class / Loadout Affinity by Personality
// ============================================================================

// mp/botclasstable.csv primary weapons:
//   0=m16, 1=p90, 2=ump45, 3=ff58 (sniper), 4=model1887, 5=m1014, 6=tar21, 7=famas, 8=mp5k
bot_class_matches_personality( classIndex, persName )
{
    if ( persName == "cqb" )
    {
        if ( classIndex == 4 || classIndex == 5 || classIndex == 8 || classIndex == 1 || classIndex == 2 )
            return true;
        return false;
    }
    if ( persName == "camper" )
    {
        if ( classIndex == 3 || classIndex == 0 || classIndex == 7 || classIndex == 6 )
            return true;
        return false;
    }
    // run_and_gun
    if ( classIndex == 2 || classIndex == 1 || classIndex == 6 || classIndex == 8 || classIndex == 0 || classIndex == 7 )
        return true;
    return false;
}

bot_pick_class_for_personality( eligible, persName )
{
    if ( !isDefined( eligible ) || eligible.size == 0 )
        return 0;

    matched = [];
    for ( i = 0; i < eligible.size; i++ )
    {
        cls = eligible[i];
        if ( bot_class_matches_personality( cls, persName ) )
            matched[matched.size] = cls;
    }

    if ( matched.size > 0 )
        return matched[randomInt( matched.size )];

    return eligible[randomInt( eligible.size )];
}

// ============================================================================
// Tactical Role Bias Helper (used by Domination, S&D, HQ, etc.)
// ============================================================================

bot_should_defend( ignorePersonalityChance )
{
    if ( !isDefined( ignorePersonalityChance ) )
        ignorePersonalityChance = 0.0;

    if ( randomFloat( 1.0 ) < ignorePersonalityChance )
        return true;

    persName = self bot_get_personality();
    if ( persName == "camper" )
        return randomInt( 100 ) < 80;
    if ( persName == "cqb" )
        return randomInt( 100 ) < 30;
    return randomInt( 100 ) < 20;
}

// ============================================================================
// Personality Init & Update Functions
// ============================================================================

init_personality_run_and_gun()
{
    self clear_camper_data();
}

init_personality_cqb()
{
    self clear_camper_data();
}

init_personality_camper()
{
    self clear_camper_data();
}

clear_camper_data()
{
    self notify( "clear_camper_data" );
    self.camperSpot = undefined;
    self.camperAtSpot = false;
    self.camperEndTime = 0;
    self.camperHuntUntil = 0;
    self.camperStartKills = 0;
}

// Run & Gun: wide flanking pushes toward active combat zones or far map lanes.
update_personality_run_and_gun()
{
    if ( self bot_has_tactical_goal() || self bot_is_defending() || self bot_is_remote_or_busy() )
        return;

    if ( self bot_has_goal( "roam" ) )
    {
        if ( isDefined( self.botScriptGoalPos ) && distanceSquared( self.origin, self.botScriptGoalPos ) > 110 * 110 )
            return;
    }

    targetPos = undefined;

    // 60% chance to flank toward an enemy cluster from an offset angle
    cluster = self bot_find_enemy_cluster_center( 700, false );
    if ( isDefined( cluster ) && randomInt( 100 ) < 60 )
    {
        flankCandidates = bot_get_waypoints_in_radius( cluster, 750, 220, 256 );
        targetPos = self bot_pick_unclaimed_waypoint( flankCandidates, 140 );
    }

    if ( !isDefined( targetPos ) )
    {
        roamCandidates = bot_get_waypoints_in_radius( self.origin, 2200, 650, 384 );
        targetPos = self bot_pick_unclaimed_waypoint( roamCandidates, 140 );
    }

    if ( isDefined( targetPos ) )
        self bot_set_goal( targetPos, 64, "roam", 14.0 );
}

// CQB: favors tight indoor / covered approaches and aggressive close-range pushes.
update_personality_cqb()
{
    if ( self bot_has_tactical_goal() || self bot_is_defending() || self bot_is_remote_or_busy() )
        return;

    if ( self bot_has_goal( "roam" ) )
    {
        if ( isDefined( self.botScriptGoalPos ) && distanceSquared( self.origin, self.botScriptGoalPos ) > 96 * 96 )
            return;
    }

    indices = bot_get_waypoint_indices_in_radius( self.origin, 1600, 380, 256 );
    indoorPool = [];
    anyPool = [];

    limit = indices.size;
    step = 1;
    if ( limit > 20 )
        step = int( limit / 20 );
    if ( step < 1 )
        step = 1;

    for ( i = 0; i < limit; i += step )
    {
        idx = indices[i];
        wp = level.botWaypoints[idx];
        anyPool[anyPool.size] = wp;
        if ( !bot_is_waypoint_sky_open( idx ) )
            indoorPool[indoorPool.size] = wp;
    }

    targetPos = undefined;
    if ( indoorPool.size > 0 && randomInt( 100 ) < 75 )
        targetPos = self bot_pick_unclaimed_waypoint( indoorPool, 110 );
    if ( !isDefined( targetPos ) && anyPool.size > 0 )
        targetPos = self bot_pick_unclaimed_waypoint( anyPool, 110 );

    if ( isDefined( targetPos ) )
        self bot_set_goal( targetPos, 56, "roam", 12.0 );
}

// Camper: finds a lane-watching ambush spot away from friendly campers, holds crouch
// for 16..26s, and takes a 10s hunt detour if a camp spot goes cold or after 2 kills.
update_personality_camper()
{
    if ( self bot_has_tactical_goal() || self bot_is_defending() || self bot_is_remote_or_busy() )
        return;

    now = getTime();

    // Hunt detour window (IW6 SCR_CONST_CAMPER_HUNT_TIME = 10000)
    if ( isDefined( self.camperHuntUntil ) && now < self.camperHuntUntil )
    {
        self update_personality_run_and_gun();
        return;
    }

    // Check active camp spot expiration or 2-kill relocation rule
    if ( isDefined( self.camperSpot ) )
    {
        curKills = 0;
        if ( isDefined( self.kills ) )
            curKills = self.kills;

        if ( now >= self.camperEndTime || ( curKills - self.camperStartKills ) >= 2 )
        {
            self clear_camper_data();
            self bot_clear_goal();
            self.camperHuntUntil = now + 8000;
            self update_personality_run_and_gun();
            return;
        }

        if ( distanceSquared( self.origin, self.camperSpot ) <= 64 * 64 )
        {
            self.camperAtSpot = true;
            if ( !isDefined( self codol_botKnownEnemy( 1000 ) ) )
                self codol_botPressButtons( bot_btn_crouch(), 1.2 );
            return;
        }

        if ( self bot_has_goal( "camp" ) )
            return;
    }

    spot = self bot_find_camper_spot();
    if ( !isDefined( spot ) )
    {
        self.camperHuntUntil = now + 10000;
        self update_personality_run_and_gun();
        return;
    }

    self.camperSpot = spot;
    self.camperAtSpot = false;
    self.camperEndTime = now + 16000 + randomInt( 10000 );
    self.camperStartKills = 0;
    if ( isDefined( self.kills ) )
        self.camperStartKills = self.kills;

    self bot_set_goal( spot, 36, "camp", 28.0 );
}

bot_point_near_friendly_camper( point, minDist )
{
    if ( !level.teamBased || !isDefined( self.team ) || !isDefined( level.players ) )
        return false;

    minSq = minDist * minDist;
    for ( i = 0; i < level.players.size; i++ )
    {
        p = level.players[i];
        if ( !bot_is_alive_participant( p ) || p == self )
            continue;
        if ( isDefined( p.team ) && p.team == self.team && isDefined( p.camperSpot ) )
        {
            if ( distanceSquared( p.camperSpot, point ) < minSq )
                return true;
        }
    }
    return false;
}

bot_find_camper_spot()
{
    candidates = bot_get_waypoints_in_radius( self.origin, 1800, 300, 256 );
    if ( candidates.size == 0 )
        return undefined;

    focusPos = self bot_find_enemy_cluster_center( 900, false );
    if ( !isDefined( focusPos ) && level.botWaypoints.size > 0 )
        focusPos = level.botWaypoints[randomInt( level.botWaypoints.size )];

    bestSpot = undefined;
    bestScore = -999999.0;

    // Sample up to 10 random waypoints and score sightline length toward focusPos
    checks = 10;
    if ( candidates.size < checks )
        checks = candidates.size;

    for ( i = 0; i < checks; i++ )
    {
        wp = candidates[randomInt( candidates.size )];
        if ( self bot_point_near_friendly_camper( wp, 500 ) )
            continue;
        if ( self bot_point_claimed_by_ally( wp, 128 ) )
            continue;

        dir = ( 1, 0, 0 );
        if ( isDefined( focusPos ) && distanceSquared( focusPos, wp ) > 64 * 64 )
            dir = vectorNormalize( ( focusPos[0] - wp[0], focusPos[1] - wp[1], 0 ) );

        eyePos = wp + ( 0, 0, 46 );
        farPos = eyePos + dir * 1100;
        tr = bulletTrace( eyePos, farPos, false, self );
        sightFrac = 0.0;
        if ( isDefined( tr ) && isDefined( tr["fraction"] ) )
            sightFrac = tr["fraction"];

        // Needs at least ~450 units of open sightline so we don't camp facing a wall
        if ( sightFrac < 0.42 )
            continue;

        score = sightFrac * 1000.0;
        if ( !bot_is_point_outdoors( wp ) )
            score += 200.0;

        if ( score > bestScore )
        {
            bestScore = score;
            bestSpot = wp;
        }
    }

    return bestSpot;
}
