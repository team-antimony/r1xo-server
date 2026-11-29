// Fixed electric doors use the original MapEnts damage brushes, switches
// and arc emitters. Factory shares Asylum's one-battery / 30s / 60s cycle
// as compatibility values; these are not verified original Factory tuning.
// Keep these separate from the players' portable shock traps.
#include maps\mp\gametypes\_zombiemode_utility;

init()
{
    level.zm_map_traps = [];
    asylum = getDvar( "mapname" ) == "zm_asylum_sh";
    if ( !asylum && getDvar( "mapname" ) != "zm_factory_sh" )
        return;

    precacheString( &"ZOMBIE_BUTTON_BUY_TRAP" );
    precacheString( &"ZOMBIE_TRAP_ACTIVE" );
    precacheString( &"ZOMBIE_TRAP_COOLDOWN" );
    precacheModel( "tag_origin" );
    level._effect[ "zm_map_trap_arc" ] = loadFx( "misc/fx_zombie_electric_trap" );
    if ( asylum )
    {
        level._effect[ "zm_map_trap_box" ] = loadFx( "misc/fx_zombie_zapper_powerbox_on" );
        level._effect[ "zm_map_trap_wall" ] = loadFx( "misc/fx_zombie_zapper_wall_control_on" );
        level._effect[ "zm_map_trap_ready" ] = loadFx( "misc/fx_zombie_zapper_light_green" );
        level._effect[ "zm_map_trap_busy" ] = loadFx( "misc/fx_zombie_zapper_light_red" );
    }

    traps = getEntArray( "zombie_trap", "targetname" );
    foreach ( trap in traps )
    {
        if ( !isDefined( trap.script_noteworthy ) || trap.script_noteworthy != "electric" ||
             !isDefined( trap.target ) )
            continue;
        linked = getEntArray( trap.target, "targetname" );
        trap.zm_map_trap_triggers = [];
        trap.zm_map_trap_lights = [];
        foreach ( entity in linked )
        {
            if ( entity.classname == "trigger_use" )
                trap.zm_map_trap_triggers[ trap.zm_map_trap_triggers.size ] = entity;
        }
        if ( trap.zm_map_trap_triggers.size == 0 )
            continue;
        foreach ( trigger in trap.zm_map_trap_triggers )
        {
            trigger.zm_map_trap = trap;
            trigger setCursorHint( "HINT_NOICON" );
            trigger useTriggerRequireLookAt();
            trigger thread use_think();
        }
        trap set_hints( &"ZOMBIE_NEED_POWER" );
        trap.zm_map_trap_state = "unpowered";
        trap.zm_map_trap_emitters = get_struct_array( trap.script_string + "_trap_fx", "targetname" );
        if ( asylum )
        {
            side = "south";
            if ( trap.script_string == "an" ) side = "north";
            trap.zm_map_trap_box = get_struct( "zapper_fx_" + side, "targetname" );
            trap.zm_map_trap_wall = get_struct( "zapper_switch_fx_" + side, "targetname" );
        }
        trap.zm_map_trap_fx = [];
        trap.zm_map_trap_light_fx = [];
        level.zm_map_traps[ level.zm_map_traps.size ] = trap;
        trap thread power_think();
    }

    // Asylum has one named ready/busy lamp, above the north doorway.
    // Associate authored lamps with the nearest trap rather than duplicating
    // a lamp at both doors or inventing a south-side emitter position.
    lights = [];
    // Factory cagelight models share switch targets, but its mounted zone
    // lacks these green/red graphs. Preserve those models without inventing
    // another attachment or emitting an effect unavailable on this map.
    if ( asylum ) lights = get_struct_array( "zapper_light_fx", "targetname" );
    foreach ( light in lights )
    {
        nearest = get_closest( light.origin, level.zm_map_traps );
        if ( isDefined( nearest ) )
            nearest.zm_map_trap_lights[ nearest.zm_map_trap_lights.size ] = light;
    }
    level thread cleanup_on_end();
    codolPrintLn( "CoDOL zm map traps: " + level.zm_map_traps.size + " fixed electric doors initialized" );
}

power_think()
{
    level endon( "end_game" );
    flag_wait( "power_on" );
    self.zm_map_trap_state = "ready";
    self set_hints( &"ZOMBIE_BUTTON_BUY_TRAP" );
    self set_lights( "zm_map_trap_ready" );
}

// self is the authored trigger_use; its target damage volume owns the cycle.
use_think()
{
    level endon( "end_game" );
    for ( ;; )
    {
        self waittill( "trigger", player );
        self.zm_map_trap try_activate( player, self );
    }
}

energy_cost()
{
    return int( 1000 * level.zombie_vars[ "battery_multiplier" ] );
}

// There is no wait between eligibility, debit and claiming the active state.
try_activate( player, trigger )
{
    if ( self.zm_map_trap_state != "ready" || !flag( "power_on" ) || is_true( level.gameEnded ) ||
         !is_player_valid( player ) || !player useButtonPressed() ||
         player in_revive_trigger() || is_true( player.is_drinking ) )
        return false;
    cost = energy_cost();
    if ( !isDefined( player.zombieenergy ) || player.zombieenergy < cost )
    {
        if ( isDefined( trigger ) ) trigger playSound( "zmb_no_cha_ching" );
        return false;
    }
    player.zombieenergy -= cost;
    self.zm_map_trap_state = "active";
    self.zm_map_trap_active_until = getTime() + 30000;
    self set_hints( &"ZOMBIE_TRAP_ACTIVE" );
    if ( isDefined( trigger ) ) trigger playSound( "zmb_cha_ching" );
    self thread active_cycle();
    return true;
}

active_cycle()
{
    level endon( "end_game" );
    self set_lights( "zm_map_trap_busy" );
    foreach ( point in self.zm_map_trap_emitters )
        self add_effect( "zm_map_trap_arc", point );
    self add_effect( "zm_map_trap_box", self.zm_map_trap_box );
    self add_effect( "zm_map_trap_wall", self.zm_map_trap_wall );
    self playSound( "zmb_elec_start" );
    self playLoopSound( "zmb_elec_loop" );
    while ( getTime() < self.zm_map_trap_active_until )
    {
        self damage_touching();
        wait 0.1;
    }
    self stop_effects();
    self.zm_map_trap_state = "cooldown";
    self.zm_map_trap_cooldown_until = getTime() + 60000;
    self set_hints( &"ZOMBIE_TRAP_COOLDOWN" );
    while ( getTime() < self.zm_map_trap_cooldown_until )
        wait 0.1;
    self.zm_map_trap_state = "ready";
    self set_hints( &"ZOMBIE_BUTTON_BUY_TRAP" );
    self set_lights( "zm_map_trap_ready" );
}

// Use the authored trigger brush, including its vertical extent. A radius
// check would electrocute zombies behind the wall or on the floor below.
damage_touching()
{
    foreach ( zombie in level.zombies )
    {
        if ( !isDefined( zombie ) || !isAlive( zombie ) || !zombie isTouching( self ) )
            continue;
        zombie.tesla_death = true;
        zombie maps\mp\gametypes\_zombiemode_weap_tesla::tesla_play_death_fx( 1 );
        level notify( "trap_kill", zombie, self );
        // Fixed map traps are environmental kills and do not award gun points.
        zombie doDamage( zombie.health + 666, self.origin );
    }
}

add_effect( key, point )
{
    if ( !isDefined( point ) )
        return;
    fx = create_effect( key, point );
    self.zm_map_trap_fx[ self.zm_map_trap_fx.size ] = fx;
}

// The original arc graph is world-space: C1 4DB5E0 discards its tag attachment,
// so tagged KILL cannot find it. FX entities own the actual client handle and
// can kill exactly that instance when removed, including unbolted graphs.
create_effect( key, point )
{
    fx = spawnFx( level._effect[ key ], point.origin,
        anglesToForward( point.angles ), anglesToUp( point.angles ) );
    codol_fxKillOnDelete( fx );
    triggerFx( fx );
    return fx;
}

stop_effect_array( effects )
{
    foreach ( fx in effects )
    {
        if ( isDefined( fx ) ) fx delete();
    }
}

set_lights( key )
{
    stop_effect_array( self.zm_map_trap_light_fx );
    self.zm_map_trap_light_fx = [];
    foreach ( point in self.zm_map_trap_lights )
    {
        fx = create_effect( key, point );
        self.zm_map_trap_light_fx[ self.zm_map_trap_light_fx.size ] = fx;
    }
}

stop_effects()
{
    self stopLoopSound();
    stop_effect_array( self.zm_map_trap_fx );
    self.zm_map_trap_fx = [];
}

cleanup_on_end()
{
    level waittill( "end_game" );
    foreach ( trap in level.zm_map_traps )
    {
        trap.zm_map_trap_state = "ended";
        trap set_hints( "" );
        trap stop_effects();
        stop_effect_array( trap.zm_map_trap_light_fx );
        trap.zm_map_trap_light_fx = [];
    }
}

set_hints( hint )
{
    foreach ( trigger in self.zm_map_trap_triggers )
        trigger setHintString( hint );
}
