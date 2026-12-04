// CoDOL 3.19 Central Bot AI Coordinator
// Connects _codol_bots.gsc lifecycle hooks to personalities, tactical strategy,
// per-gametype objective AI, and killstreak handlers.

#include maps\mp\bots\_bots_util;
#include maps\mp\bots\_bots_personality;
#include maps\mp\bots\_bots_strategy;
#include maps\mp\bots\_bots_gametype_dom;
#include maps\mp\bots\_bots_gametype_conf;
#include maps\mp\bots\_bots_gametype_hp;
#include maps\mp\bots\_bots_gametype_koth;
#include maps\mp\bots\_bots_gametype_sd;
#include maps\mp\bots\_bots_gametype_sab;
#include maps\mp\bots\_bots_gametype_dd;
#include maps\mp\bots\_bots_gametype_infect;
#include maps\mp\bots\_bots_gametype_mugger;
#include maps\mp\bots\_bots_ks;

init()
{
    if ( isDefined( level.codol319BotsInitDone ) && level.codol319BotsInitDone )
        return;
    level.codol319BotsInitDone = true;

    if ( !isDefined( level.bot_funcs ) )
        level.bot_funcs = [];

    setup_personalities();
    level.bot_funcs["killstreak_think"] = ::bot_ks_think;
    bot_init_waypoints();
    level thread bot_setup_gametype_delayed();
    level thread watch_bot_status_dvar();

    wpCount = 0;
    if ( isDefined( level.botWaypoints ) )
        wpCount = level.botWaypoints.size;
    codolPrintLn( "CoDOL 3.19 bots: initialized (gametype=" + level.gameType + ", waypoints=" + wpCount + ")" );
}

watch_bot_status_dvar()
{
    level endon( "game_ended" );
    setDvar( "scr_codol_bot_status", "" );
    for ( ;; )
    {
        wait 0.5;
        req = getDvar( "scr_codol_bot_status" );
        if ( req == "" )
            continue;
        setDvar( "scr_codol_bot_status", "" );

        if ( !isDefined( level.players ) )
            continue;

        for ( i = 0; i < level.players.size; i++ )
        {
            p = level.players[i];
            if ( !bot_is_combat_bot( p ) )
                continue;
            persName = p bot_get_personality();
            gType = p bot_get_goal_type();
            dType = "none";
            if ( isDefined( p.bot_defending_type ) )
                dType = p.bot_defending_type;
            roleName = "none";
            if ( isDefined( p.role ) )
                roleName = p.role;
            codolPrintLn( "CoDOL bot status: " + p.name + " team=" + p.team + " pers=" + persName +
                " cls=" + p.codolBotClass + " goal=" + gType + " strat=" + dType + " role=" + roleName +
                " alive=" + isAlive( p ) + " org=" + p.origin );
        }
    }
}

bot_setup_gametype_delayed()
{
    level endon( "game_ended" );

    // Give gametype main() a brief moment to spawn flags, zones, radios, or bombs
    wait 0.25;

    gt = level.gameType;
    if ( !isDefined( gt ) )
        gt = getDvar( "g_gametype" );

    if ( !isDefined( level.bot_funcs["gametype_think"] ) )
    {
        // Each module checks its own objective entities and falls back to
        // personality roam when the map has none, so the table can stay flat.
        if ( gt == "war" )
            level.bot_funcs["gametype_think"] = ::bot_war_think;
        else if ( gt == "dom" )
            level.bot_funcs["gametype_think"] = ::bot_dom_think;
        else if ( gt == "conf" )
            level.bot_funcs["gametype_think"] = ::bot_conf_think;
        else if ( gt == "hp" )
            level.bot_funcs["gametype_think"] = ::bot_hp_think;
        else if ( gt == "koth" )
            level.bot_funcs["gametype_think"] = ::bot_koth_think;
        else if ( gt == "sd" )
            level.bot_funcs["gametype_think"] = ::bot_sd_think;
        else if ( gt == "sab" )
            level.bot_funcs["gametype_think"] = ::bot_sab_think;
        else if ( gt == "dd" )
            level.bot_funcs["gametype_think"] = ::bot_dd_think;
        else if ( gt == "infect" || gt == "borg" )
            level.bot_funcs["gametype_think"] = ::bot_infect_think;
        else if ( gt == "mugger" || gt == "collect" )
            level.bot_funcs["gametype_think"] = ::bot_mugger_think;
        else
            level.bot_funcs["gametype_think"] = ::bot_default_roam_think;
    }

    if ( getDvarInt( "scr_codol_bot_goal_log" ) > 0 )
        codolPrintLn( "CoDOL bot gametype think: " + gt );

    level.bot_gametype_ready = true;
}

on_bot_restored()
{
    if ( isDefined( self.pers ) && isDefined( self.pers["botPersonality"] ) )
    {
        self.has_balanced_personality = true;
        self bot_set_personality( self.pers["botPersonality"] );
    }
}

on_bot_team_assigned()
{
    self bot_balance_personality();

    // Update class to match team-balanced personality unless running deterministic developer test
    deterministic = ( getDvarInt( "developer" ) > 0 && !isDefined( level.codolBotNamePoolHasEntries ) );
    if ( getDvarInt( "scr_codol_bot_deterministic_class" ) > 0 )
        deterministic = true;

    if ( !deterministic )
    {
        eligible = [];
        tier = getDvar( "sv_botDifficulty" );
        for ( classIndex = 0; classIndex < 9; classIndex++ )
        {
            if ( codol_botclassallowsdifficulty( classIndex, tier ) )
                eligible[eligible.size] = classIndex;
        }
        if ( eligible.size > 0 )
        {
            self.codolBotClass = bot_pick_class_for_personality( eligible, self bot_get_personality() );
            self.pers["codolBotClass"] = self.codolBotClass;
        }
    }
}

on_bot_spawned()
{
    self endon( "disconnect" );
    self endon( "death" );
    level endon( "game_ended" );

    if ( !isDefined( level.codol319BotsInitDone ) )
        init();

    self bot_balance_personality();
    self bot_clear_goal();
    self.bot_defending = false;
    self.bot_defending_type = undefined;
    self.bot_defending_center = undefined;
    self.bot_defend_player_guarding = undefined;
    self.botUsingKillstreak = false;
    self.botBusyUseUntil = 0;

    self thread bot_combat_yield_watcher();
    self thread bot_main_think();

    if ( isDefined( level.bot_funcs["killstreak_think"] ) )
        self thread [[ level.bot_funcs["killstreak_think"]]]();

    if ( getDvarInt( "scr_codol_bot_ks_test" ) > 0 )
        self thread bot_ks_selftest();
}

bot_main_think()
{
    self notify( "bot_main_think" );
    self endon( "bot_main_think" );
    self endon( "death" );
    self endon( "disconnect" );
    level endon( "game_ended" );

    while ( !isDefined( level.bot_gametype_ready ) )
        wait 0.1;

    thinkFunc = level.bot_funcs["gametype_think"];
    if ( isDefined( thinkFunc ) )
        self [[ thinkFunc ]]();
    // A gametype think only returns when its objective entities are absent;
    // the thread then falls through to personality roam. A looping think,
    // death, or disconnect never reaches this line.
    self bot_default_roam_think();
}

bot_default_roam_think()
{
    self endon( "death" );
    self endon( "disconnect" );
    level endon( "game_ended" );

    for ( ;; )
    {
        if ( !self bot_is_remote_or_busy() )
        {
            if ( isDefined( self.personality_update_function ) )
                self [[ self.personality_update_function ]]();
            else
                self update_personality_run_and_gun();
        }
        wait ( 0.6 + randomFloat( 0.5 ) );
    }
}

// Team Deathmatch (war): active bots occasionally coordinate patrols around
// live combat hotspots or buddy up with a teammate, while campers hold lanes.
bot_war_think()
{
    self endon( "death" );
    self endon( "disconnect" );
    level endon( "game_ended" );

    nextTacticalCheck = getTime() + 3000 + randomInt( 4000 );

    for ( ;; )
    {
        if ( self bot_is_remote_or_busy() )
        {
            wait 0.5;
            continue;
        }

        now = getTime();
        persName = self bot_get_personality();

        if ( persName != "camper" && now >= nextTacticalCheck && bot_get_strategy_level() >= 1 )
        {
            nextTacticalCheck = now + 14000 + randomInt( 8000 );

            if ( self bot_is_defending() )
                self bot_defend_stop();

            roll = randomInt( 100 );
            if ( roll < 30 )
            {
                hotspot = self bot_find_enemy_cluster_center( 750, false );
                if ( isDefined( hotspot ) )
                    self bot_patrol_area( hotspot, 650 );
            }
            else if ( roll < 45 )
            {
                allies = self bot_get_teammates( false );
                if ( allies.size > 0 )
                {
                    buddy = allies[randomInt( allies.size )];
                    if ( isDefined( buddy ) && buddy bot_get_personality() != "camper" )
                        self bot_guard_player( buddy, 360 );
                }
            }
        }

        if ( !self bot_is_defending() )
        {
            if ( isDefined( self.personality_update_function ) )
                self [[ self.personality_update_function ]]();
            else
                self update_personality_run_and_gun();
        }

        wait ( 0.6 + randomFloat( 0.5 ) );
    }
}
