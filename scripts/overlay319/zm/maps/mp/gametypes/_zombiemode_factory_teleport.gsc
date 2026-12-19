// Factory's three authored teleporters, independent of final extraction.
// Only the entity layout, original FX and two-step linking are evidenced.
// Link timeout, price, charge/cooldown and rider bounds below are configurable
// compatibility estimates, not recovered original gameplay specifications.
#include maps\mp\gametypes\_zombiemode_utility;

init()
{
    if ( getDvar( "mapname" ) != "zm_factory_sh" )
        return;
    level.zm_factory_all_linked = false;
    level.zm_factory_binding_failed = true;
    level.zm_factory_ended = false;
    level.zm_factory_pads = [];
    level.zm_factory_destinations = [];
    level.zm_factory_core_lights = [];
    level.zm_factory_fx = [];
    level.zm_factory_linked_count = 0;
    level.zm_factory_pending_pad = undefined;
    level.zm_factory_link_hud = [];
    level.zm_factory_teleport_busy = false;
    level.zm_factory_door_opening = false;

    core = unique_entity( "trigger_teleport_core", "trigger_use" );
    door = unique_entity( "pack_door", "script_model" );
    clip = unique_entity( "pack_door_clip", "script_brushmodel" );
    if ( !isDefined( core ) || !isDefined( door ) || !isDefined( clip ) )
    {
        codolPrintLn( "CoDOL factory teleport: missing/duplicate core or upgrade door binding" );
        return;
    }
    pads = [];
    for ( i = 0; i < 3; i++ )
    {
        pad = unique_entity( "trigger_teleport_pad_" + i, "trigger_use" );
        wire = wire_chain( "pad_" + i + "_wire" );
        if ( !isDefined( pad ) || wire.size < 2 )
        {
            codolPrintLn( "CoDOL factory teleport: missing/duplicate pad or incomplete wire " + i );
            return;
        }
        pad.zm_factory_wire = wire;
        pad.zm_factory_lights = getEntArray( "sm_light_tp_" + i, "targetname" );
        pads[ i ] = pad;
    }
    destinations = [];
    for ( i = 0; i < 4; i++ )
    {
        point = unique_entity( "origin_teleport_player_" + i, "script_origin" );
        if ( !isDefined( point ) || !isDefined( point.angles ) )
        {
            codolPrintLn( "CoDOL factory teleport: missing/duplicate return destination " + i );
            return;
        }
        destinations[ i ] = point;
    }
    level.zm_factory_core = core;
    level.zm_factory_core_lights = getEntArray( "sm_light_tp_r", "targetname" );
    level.zm_factory_door = door;
    level.zm_factory_door_clip = clip;
    level.zm_factory_pads = pads;
    level.zm_factory_destinations = destinations;
    level.zm_factory_config = spawnStruct();
    level.zm_factory_config.link_seconds = parameter( "zm_factory_link_seconds", 30 );
    level.zm_factory_config.teleport_batteries = parameter( "zm_factory_teleport_batteries", 1 );
    level.zm_factory_config.charge_seconds = parameter( "zm_factory_charge_seconds", 3 );
    level.zm_factory_config.cooldown_seconds = parameter( "zm_factory_cooldown_seconds", 30 );
    level.zm_factory_config.rider_radius = parameter( "zm_factory_rider_radius", 112 );
    level.zm_factory_config.rider_height = parameter( "zm_factory_rider_height", 80 );
    level.zm_factory_teleport_sound_msec = int( tableLookup( "sound/soundlength.csv", 0, "teleport_2d_fnt", 1 ) );
    // Same missing-length default as native CODOL_SoundAliasLengthMsec.
    if ( level.zm_factory_teleport_sound_msec <= 0 ) level.zm_factory_teleport_sound_msec = 2000;
    precacheModel( "tag_origin" );
    precacheModel( "zombie_zapper_cagelight_red" );
    precacheModel( "zombie_zapper_cagelight_green" );
    precacheShader( "zombie_stopwatch" );
    precacheShader( "zombie_stopwatchneedle" );
    precacheString( &"ZOMBIE_POWER_UP_TPAD" );
    precacheString( &"ZOMBIE_LINK_TPAD" );
    precacheString( &"ZOMBIE_INACTIVE_TPAD" );
    precacheString( &"ZOMBIE_TELEPORT_TO_CORE" );
    precacheString( &"ZOMBIE_TELEPORT_COOLDOWN" );
    precacheString( &"ZOMBIE_NEED_POWER" );
    level._effect[ "zm_factory_pad_start" ] = loadFx( "maps/zombie/fx_transporter_pad_start" );
    level._effect[ "zm_factory_start" ] = loadFx( "maps/zombie/fx_transporter_start" );
    level._effect[ "zm_factory_ambient" ] = loadFx( "maps/zombie/fx_transporter_ambient" );
    level._effect[ "zm_factory_beam" ] = loadFx( "maps/zombie/fx_transporter_beam" );
    level._effect[ "zm_factory_link_single" ] = loadFx( "maps/zombie/fx_zombie_mainframe_link_single" );
    level._effect[ "zm_factory_link_all" ] = loadFx( "maps/zombie/fx_zombie_mainframe_link_all" );
    level._effect[ "zm_factory_linked" ] = loadFx( "maps/zombie/fx_zombie_mainframe_linked" );
    level._effect[ "zm_factory_wire_spark" ] = loadFx( "env/electrical/fx_elec_wire_spark_burst_blue" );
    level._effect[ "zm_factory_light_red" ] = loadFx( "maps/zombie/fx_zombie_light_glow_red" );
    level._effect[ "zm_factory_light_green" ] = loadFx( "maps/zombie/fx_zombie_light_glow_green" );
    core setCursorHint( "HINT_NOICON" );
    core useTriggerRequireLookAt();
    core setHintString( &"ZOMBIE_NEED_POWER" );
    core thread use_core();
    for ( i = 0; i < pads.size; i++ )
    {
        pad = pads[ i ];
        pad.zm_factory_index = i;
        pad.zm_factory_state = "unpowered";
        pad.zm_factory_linked = false;
        pad.zm_factory_transactions = 0;
        pad.zm_factory_last_riders = 0;
        pad setCursorHint( "HINT_NOICON" );
        pad useTriggerRequireLookAt();
        pad setHintString( &"ZOMBIE_NEED_POWER" );
        pad thread use_pad();
    }
    level.zm_factory_binding_failed = false;
    level thread state_think();
    level thread cleanup_on_end();
    codolPrintLn( "CoDOL factory teleport: bound 3 pads, complete wires, core, 4 returns and upgrade door" );
}

parameter( name, fallback )
{
    if ( getDvar( name ) == "" ) return fallback;
    value = getDvarFloat( name );
    if ( value < 0 ) return fallback;
    return value;
}

unique_entity( name, classname )
{
    entities = getEntArray( name, "targetname" );
    if ( entities.size != 1 || entities[ 0 ].classname != classname ) return undefined;
    return entities[ 0 ];
}

// Reject missing links, duplicate struct names and cycles. No invented points
// or partial wire fallback: all three complete authored routes are required.
wire_chain( name )
{
    chain = [];
    empty = [];
    for ( i = 0; i < 128; i++ )
    {
        points = get_struct_array( name, "targetname" );
        if ( points.size != 1 ) return empty;
        point = points[ 0 ];
        foreach ( previous in chain )
        {
            if ( point == previous ) return empty;
        }
        chain[ chain.size ] = point;
        if ( !isDefined( point.target ) || point.target == "" ) return chain;
        name = point.target;
    }
    return empty;
}

active()
{
    return !is_true( level.zm_factory_binding_failed ) && !is_true( level.zm_factory_ended ) &&
        !is_true( level.gameEnded ) && !is_true( level.intermission );
}

eligible( player )
{
    return active() && flag( "power_on" ) && is_player_valid( player ) &&
        !is_true( player.zm_extracting ) && !is_true( player.is_drinking ) &&
        !isDefined( player.zm_upgrade_machine ) && !player in_revive_trigger();
}

use_pad()
{
    level endon( "end_game" );
    for ( ;; )
    {
        self waittill( "trigger", player );
        if ( self.zm_factory_state == "unlinked" ) self request_link( player );
        else if ( self.zm_factory_state == "linked" ) self try_teleport( player );
    }
}

use_core()
{
    level endon( "end_game" );
    for ( ;; )
    {
        self waittill( "trigger", player );
        self complete_link( player );
    }
}

// self is a platform. Admission and ownership never yield, so two clients
// cannot start competing requests. Linking itself is free and team-wide.
request_link( player )
{
    if ( self.zm_factory_state != "unlinked" || !eligible( player ) ||
         !player useButtonPressed() || !player isTouching( self ) ||
         isDefined( level.zm_factory_pending_pad ) ) return false;
    self.zm_factory_state = "requested";
    self.zm_factory_request_player = player;
    self.zm_factory_request_until = 0;
    if ( level.zm_factory_config.link_seconds > 0 )
        self.zm_factory_request_until = getTime() + level.zm_factory_config.link_seconds * 1000;
    level.zm_factory_pending_pad = self;
    self.zm_factory_request_fx = effect( "zm_factory_pad_start", self );
    self show_link_clock();
    refresh_hints();
    return true;
}

// self is the mainframe trigger. A teammate may confirm a platform started
// by another player; the pending platform, not the confirmer, owns the link.
complete_link( player )
{
    if ( self != level.zm_factory_core || !eligible( player ) ||
         !player useButtonPressed() || !player isTouching( self ) ||
         !isDefined( level.zm_factory_pending_pad ) ) return false;
    pad = level.zm_factory_pending_pad;
    if ( pad.zm_factory_state != "requested" || !is_player_valid( pad.zm_factory_request_player ) ||
         ( pad.zm_factory_request_until > 0 && getTime() >= pad.zm_factory_request_until ) )
    {
        pad cancel_request();
        return false;
    }
    level.zm_factory_pending_pad = undefined;
    clear_link_clock();
    pad.zm_factory_request_player = undefined;
    pad.zm_factory_request_until = 0;
    stop_effect( pad.zm_factory_request_fx );
    pad.zm_factory_request_fx = undefined;
    pad.zm_factory_linked = true;
    pad.zm_factory_state = "linked";
    set_indicator_lights( pad.zm_factory_lights, "green" );
    level.zm_factory_linked_count++;
    pad.zm_factory_ambient = effect( "zm_factory_ambient", pad );
    pulse( "zm_factory_link_single", self, 2 );
    pad thread wire_pulse();
    refresh_hints();
    level notify( "zm_factory_pad_linked", pad.zm_factory_index );
    if ( level.zm_factory_linked_count == 3 ) level thread open_upgrade_door();
    return true;
}

cancel_request()
{
    if ( isDefined( level.zm_factory_pending_pad ) && level.zm_factory_pending_pad == self )
    {
        level.zm_factory_pending_pad = undefined;
        clear_link_clock();
    }
    self.zm_factory_request_player = undefined;
    self.zm_factory_request_until = 0;
    stop_effect( self.zm_factory_request_fx );
    self.zm_factory_request_fx = undefined;
    if ( self.zm_factory_state == "requested" ) self.zm_factory_state = "unlinked";
    refresh_hints();
}

// The authored face is marked in seconds (15/30/45), so one revolution is
// always 60 seconds. SetClock animates the needle against the real deadline.
// The client draws the face and appends "needle" to this base material name.
// One global clock shares the team deadline, including clients joining midway.
show_link_clock()
{
    clear_link_clock();
    remaining = ( self.zm_factory_request_until - getTime() ) / 1000.0;
    if ( remaining <= 0 ) return;
    hud = newHudElem();
    hud.horzAlign = "left";
    hud.vertAlign = "top";
    hud.alignX = "center";
    hud.alignY = "middle";
    hud.x = 80;
    hud.y = 80;
    hud.alpha = 1;
    hud.color = ( 1, 1, 1 );
    hud.sort = 0;
    hud.hideWhenInMenu = true;
    hud.hideWhenDead = true;
    hud.archived = false;
    hud setClock( remaining, 60, "zombie_stopwatch", 88, 88 );
    level.zm_factory_link_hud[ 0 ] = hud;
}

clear_link_clock()
{
    foreach ( hud in level.zm_factory_link_hud )
        if ( isDefined( hud ) ) hud destroy();
    level.zm_factory_link_hud = [];
}

energy_cost()
{
    return int( level.zm_factory_config.teleport_batteries * maps\mp\gametypes\_zombiemode_rules::battery_energy_unit() );
}

near_pad( player )
{
    // The authored pad brush owns membership; distance alone can collect a
    // teammate through a nearby wall. The extra height/radius are tunable caps.
    return player isTouching( self ) &&
        distance2d( player.origin, self.origin ) <= level.zm_factory_config.rider_radius &&
        abs( player.origin[ 2 ] - self.origin[ 2 ] ) <= level.zm_factory_config.rider_height;
}

// self is a linked platform. Only the initiating transaction pays; nearby
// riders travel with it. Debit is committed after charge, without a wait
// between revalidation, debit and all four authored destination assignments.
try_teleport( player )
{
    if ( self.zm_factory_state != "linked" || !is_true( self.zm_factory_linked ) ||
         is_true( level.zm_factory_teleport_busy ) || !eligible( player ) ||
         !player useButtonPressed() || !player isTouching( self ) || !self near_pad( player ) ||
         is_true( player.zm_factory_transit ) ) return false;
    cost = energy_cost();
    if ( !isDefined( player.zombieenergy ) || player.zombieenergy < cost ) return false;
    level.zm_factory_teleport_busy = true;
    self.zm_factory_state = "charging";
    self.zm_factory_owner = player;
    self.zm_factory_charge_until = getTime() + level.zm_factory_config.charge_seconds * 1000;
    player.zm_factory_transit = true;
    player.zm_factory_teleport_pad = self;
    stop_effect( self.zm_factory_ambient );
    self.zm_factory_ambient = undefined;
    self.zm_factory_charge_fx = effect( "zm_factory_start", self );
    refresh_hints();
    self thread teleport_cycle();
    return true;
}

teleport_cycle()
{
    level endon( "end_game" );
    while ( getTime() < self.zm_factory_charge_until )
    {
        if ( !eligible( self.zm_factory_owner ) || !self near_pad( self.zm_factory_owner ) )
        {
            self cancel_teleport();
            return;
        }
        wait 0.05;
    }
    owner = self.zm_factory_owner;
    cost = energy_cost();
    if ( !eligible( owner ) || !self near_pad( owner ) ||
         !isDefined( owner.zombieenergy ) || owner.zombieenergy < cost )
    {
        self cancel_teleport();
        return;
    }
    riders = [];
    riders[ 0 ] = owner;
    foreach ( player in getPlayers() )
    {
        if ( riders.size >= 4 ) break;
        if ( player != owner && eligible( player ) && self near_pad( player ) &&
             !is_true( player.zm_factory_transit ) ) riders[ riders.size ] = player;
    }
    owner.zombieenergy -= cost;
    self.zm_factory_transactions++;
    self.zm_factory_last_riders = riders.size;
    pulse( "zm_factory_beam", self, 2 );
    pulse( "zm_factory_beam", level.zm_factory_core, 2 );
    // All three aliases are authored in factory.zone. Their placement at
    // successful commit is compatibility timing, not recovered server logic.
    self playSound( "teleport_out" );
    for ( i = 0; i < riders.size; i++ )
    {
        player = riders[ i ];
        destination = level.zm_factory_destinations[ i ];
        player setVelocity( ( 0, 0, 0 ) );
        player setOrigin( destination.origin );
        player setPlayerAngles( destination.angles );
        player.zm_factory_sound_until = getTime() + level.zm_factory_teleport_sound_msec;
        player playLocalSound( "teleport_2d_fnt" );
        player.zm_factory_transit = false;
        player.zm_factory_teleport_pad = undefined;
    }
    level.zm_factory_core playSound( "teleport_in" );
    self release_owner();
    stop_effect( self.zm_factory_charge_fx );
    self.zm_factory_charge_fx = undefined;
    self.zm_factory_state = "cooldown";
    self.zm_factory_cooldown_until = getTime() + level.zm_factory_config.cooldown_seconds * 1000;
    refresh_hints();
    level notify( "zm_factory_teleported", self, riders.size );
}

release_owner()
{
    if ( isDefined( self.zm_factory_owner ) )
    {
        self.zm_factory_owner.zm_factory_transit = false;
        self.zm_factory_owner.zm_factory_teleport_pad = undefined;
    }
    self.zm_factory_owner = undefined;
    level.zm_factory_teleport_busy = false;
}

cancel_teleport()
{
    self release_owner();
    stop_effect( self.zm_factory_charge_fx );
    self.zm_factory_charge_fx = undefined;
    if ( active() )
    {
        self.zm_factory_state = "linked";
        self.zm_factory_ambient = effect( "zm_factory_ambient", self );
        refresh_hints();
    }
}

state_think()
{
    level endon( "end_game" );
    flag_wait( "power_on" );
    set_indicator_lights( level.zm_factory_core_lights, "green" );
    foreach ( pad in level.zm_factory_pads )
    {
        pad.zm_factory_state = "unlinked";
        set_indicator_lights( pad.zm_factory_lights, "red" );
    }
    refresh_hints();
    while ( active() )
    {
        foreach ( pad in level.zm_factory_pads )
        {
            if ( pad.zm_factory_state == "requested" &&
                 ( !is_player_valid( pad.zm_factory_request_player ) ||
                   ( pad.zm_factory_request_until > 0 && getTime() >= pad.zm_factory_request_until ) ) )
                pad cancel_request();
            if ( pad.zm_factory_state == "cooldown" && getTime() >= pad.zm_factory_cooldown_until )
            {
                pad.zm_factory_state = "linked";
                pad.zm_factory_ambient = effect( "zm_factory_ambient", pad );
                refresh_hints();
            }
        }
        wait 0.1;
    }
    cleanup();
}

refresh_hints()
{
    if ( !isDefined( level.zm_factory_core ) || is_true( level.zm_factory_ended ) ) return;
    if ( !flag( "power_on" ) ) return;
    if ( isDefined( level.zm_factory_pending_pad ) )
        level.zm_factory_core setHintString( &"ZOMBIE_LINK_TPAD", "[{+activate}]" );
    else
        level.zm_factory_core setHintString( &"ZOMBIE_INACTIVE_TPAD" );
    if ( level.zm_factory_linked_count == 3 ) level.zm_factory_core setHintString( "" );
    foreach ( pad in level.zm_factory_pads )
    {
        if ( pad.zm_factory_state == "unlinked" ) pad setHintString( &"ZOMBIE_POWER_UP_TPAD", "[{+activate}]" );
        else if ( pad.zm_factory_state == "requested" ) pad setHintString( &"ZOMBIE_LINK_TPAD", "[{+activate}]" );
        else if ( pad.zm_factory_state == "linked" )
            pad setHintString( &"ZOMBIE_TELEPORT_TO_CORE", level.zm_factory_config.teleport_batteries );
        else if ( pad.zm_factory_state == "charging" || pad.zm_factory_state == "cooldown" )
            pad setHintString( &"ZOMBIE_TELEPORT_COOLDOWN" );
    }
}

open_upgrade_door()
{
    level endon( "end_game" );
    if ( level.zm_factory_linked_count != 3 || is_true( level.zm_factory_door_opening ) ||
         is_true( level.zm_factory_all_linked ) || !active() ) return;
    level.zm_factory_door_opening = true;
    pulse( "zm_factory_link_all", level.zm_factory_core, 3 );
    level.zm_factory_core.zm_factory_link_fx = effect( "zm_factory_linked", level.zm_factory_core );
    // No recovered three-stage animation: open once after all three links.
    // Vertical retraction and travel are inferred from the doorway layout;
    // move both original model and clip, then explicitly release collision.
    offset = ( 0, 0, 256 );
    level.zm_factory_door moveTo( level.zm_factory_door.origin + offset, 1.5 );
    level.zm_factory_door_clip moveTo( level.zm_factory_door_clip.origin + offset, 1.5 );
    wait 1.5;
    if ( !active() ) return;
    level.zm_factory_door notSolid();
    level.zm_factory_door_clip notSolid();
    level.zm_factory_all_linked = true;
    level.zm_factory_door_opening = false;
    level notify( "zm_factory_all_linked" );
}

wire_pulse()
{
    level endon( "end_game" );
    foreach ( point in self.zm_factory_wire )
    {
        if ( !active() ) return;
        pulse( "zm_factory_wire_spark", point, 1 );
        wait 0.035;
    }
}

// Each pad has one authored cage lamp on each of the three map boards.
// Use the map's lit-glass models and matching glow FX at the original pose.
// A pending request stays red until the mainframe confirms the link.
set_indicator_lights( lights, color )
{
    foreach ( light in lights )
    {
        stop_effect( light.zm_factory_indicator_fx );
        light.zm_factory_indicator_fx = undefined;
        if ( isDefined( color ) )
        {
            light setModel( "zombie_zapper_cagelight_" + color );
            light.zm_factory_indicator_fx = effect( "zm_factory_light_" + color, light );
        }
        else light setModel( "zombie_zapper_cagelight" );
    }
}

effect( key, point )
{
    fx = spawn( "script_model", point.origin );
    fx setModel( "tag_origin" );
    if ( isDefined( point.angles ) ) fx.angles = point.angles;
    fx.zm_factory_effect = level._effect[ key ];
    fx.zm_factory_stopped = false;
    level.zm_factory_fx[ level.zm_factory_fx.size ] = fx;
    playFxOnTag( fx.zm_factory_effect, fx, "tag_origin" );
    return fx;
}

pulse( key, point, seconds )
{
    fx = effect( key, point );
    level thread expire_effect( fx, seconds );
    return fx;
}

expire_effect( fx, seconds )
{
    wait seconds;
    stop_effect( fx );
}

stop_effect( fx )
{
    if ( !isDefined( fx ) || is_true( fx.zm_factory_stopped ) ) return;
    fx.zm_factory_stopped = true;
    stopFxOnTag( fx.zm_factory_effect, fx, "tag_origin" );
    level thread delete_effect( fx );
}

delete_effect( fx )
{
    wait_network_frame();
    if ( isDefined( fx ) ) fx delete();
}

cleanup_on_end()
{
    level waittill( "end_game" );
    cleanup();
}

cleanup()
{
    if ( is_true( level.zm_factory_ended ) ) return;
    level.zm_factory_ended = true;
    level.zm_factory_all_linked = false;
    level.zm_factory_door_opening = false;
    level.zm_factory_pending_pad = undefined;
    clear_link_clock();
    level.zm_factory_teleport_busy = false;
    foreach ( pad in level.zm_factory_pads )
    {
        pad release_owner();
        pad.zm_factory_request_player = undefined;
        pad.zm_factory_request_until = 0;
        pad.zm_factory_state = "ended";
        set_indicator_lights( pad.zm_factory_lights, undefined );
        pad setHintString( "" );
    }
    set_indicator_lights( level.zm_factory_core_lights, undefined );
    if ( isDefined( level.zm_factory_core ) ) level.zm_factory_core setHintString( "" );
    foreach ( player in getPlayers() )
    {
        if ( isDefined( player.zm_factory_sound_until ) && getTime() < player.zm_factory_sound_until )
            player stopLocalSound( "teleport_2d_fnt" );
        player.zm_factory_sound_until = 0;
        player.zm_factory_transit = false;
        player.zm_factory_teleport_pad = undefined;
    }
    foreach ( fx in level.zm_factory_fx ) stop_effect( fx );
    level.zm_factory_fx = [];
}
