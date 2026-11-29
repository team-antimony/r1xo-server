// Factory's two hinged bridge halves. The map authors their lowered geometry,
// hinge origins, six underside coils and separate entrance blockers.
// Reference: BV1aBPYzgEJX 02:22-02:30; steam emission lasts ten seconds.
#include maps\mp\gametypes\_zombiemode_utility;

init()
{
    if ( getDvar( "mapname" ) != "zm_factory_sh" ) return;
    bridge = spawnStruct();
    bridge.parts = [];
    bridge.steam = [];
    bridge.state = "unpowered";
    bridge.ended = false;
    level.zm_factory_bridge = bridge;
    precacheModel( "tag_origin" );
    bridge.steam_effect = loadFx( "maps/zombie/fx_zombie_mainframe_steam" );
    names = strTok( "warehouse_bridge,wnuen_bridge", "," );
    foreach ( name in names )
    {
        part = spawnStruct();
        part.body = unique_brush( name );
        part.clip = unique_brush( name + "_clip" );
        part.coils = getEntArray( name + "_coils", "targetname" );
        if ( !isDefined( part.body ) || !isDefined( part.clip ) || part.coils.size != 3 )
        {
            bridge.state = "binding_failed";
            codolPrintLn( "CoDOL Factory bridge: missing authored half, blocker or coils " + name );
            return;
        }
        part.lowered_angles = part.body.angles;
        bridge.parts[ bridge.parts.size ] = part;
    }
    for ( i = 0; i < bridge.parts.size; i++ )
    {
        part = bridge.parts[ i ];
        foreach ( coil in part.coils ) coil linkTo( part.body );
        // GSC foreach does not preserve the authored left/right name order.
        // Choose the upward rotation by the actual hinge, never its array slot.
        pitch = -90;
        if ( part.body.targetname == "wnuen_bridge" ) pitch = 90;
        part.body.angles = part.lowered_angles + ( pitch, 0, 0 );
    }
    level thread lower_on_power();
    level thread cleanup_on_end();
}

unique_brush( name )
{
    entities = getEntArray( name, "targetname" );
    if ( entities.size != 1 || entities[ 0 ].classname != "script_brushmodel" ) return undefined;
    return entities[ 0 ];
}

lower_on_power()
{
    level endon( "end_game" );
    flag_wait( "power_on" );
    bridge = level.zm_factory_bridge;
    if ( bridge.ended || bridge.state != "unpowered" ) return;
    bridge.state = "lowering";
    bridge.power_time = getTime();
    foreach ( part in bridge.parts )
    {
        part.body playSound( "bridge_lower" );
        part.body rotateTo( part.lowered_angles, 2, 0.25, 0.25 );
        steam = spawn( "script_model", part.body.origin );
        steam setModel( "tag_origin" );
        // The original moving elements emit along local +X, toward the gap.
        steam.angles = ( 0, 0, 0 );
        if ( part.body.targetname == "wnuen_bridge" ) steam.angles = ( 0, 180, 0 );
        bridge.steam[ bridge.steam.size ] = steam;
        playFxOnTag( bridge.steam_effect, steam, "tag_origin" );
        steam playLoopSound( "steam_looper" );
    }
    level thread stop_steam_after_delay();
    wait 2;
    foreach ( part in bridge.parts )
    {
        part.body playSound( "bridge_hit" );
        part.clip delete();
        part.clip = undefined;
    }
    bridge.state = "open";
    level notify( "zm_factory_bridge_open" );
}

stop_steam_after_delay()
{
    level endon( "end_game" );
    wait 10;
    stop_steam();
}

stop_steam()
{
    bridge = level.zm_factory_bridge;
    foreach ( steam in bridge.steam )
    {
        if ( !isDefined( steam ) ) continue;
        stopFxOnTag( bridge.steam_effect, steam, "tag_origin" );
        steam stopLoopSound();
        level thread delete_steam( steam );
    }
    bridge.steam = [];
    bridge.steam_stopped_at = getTime();
}

delete_steam( steam )
{
    wait_network_frame();
    if ( isDefined( steam ) ) steam delete();
}

cleanup_on_end()
{
    level waittill( "end_game" );
    bridge = level.zm_factory_bridge;
    lowering = bridge.state == "lowering";
    bridge.ended = true;
    bridge.state = "ended";
    if ( lowering )
        foreach ( part in bridge.parts ) part.body rotateTo( part.body.angles, 0.05 );
    stop_steam();
}
