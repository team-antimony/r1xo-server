// Project development policy; default disabled. The platform sets the dvar
// only for an explicitly enabled, one-participant allocation. Native admission
// independently requires one installed grant and this player's accepted data.
// SPDX-License-Identifier: AGPL-3.0-or-later
init()
{
    if ( getDvarInt( "codol_roomSinglePlayerEntry" ) != 1 || getDvar( "g_gametype" ) != "war" )
        return;
    if ( isDefined( level.codolRoomOriginalConnect ) )
        return;
    if ( !isDefined( level.callbackPlayerConnect ) )
    {
        println( "CoDOL room entry: connect callback unavailable; automatic class choice disabled" );
        return;
    }
    level.codolRoomOriginalConnect = level.callbackPlayerConnect;
    level.callbackPlayerConnect = ::onPlayerConnect;
}

onPlayerConnect()
{
    self endon( "disconnect" );
    level endon( "game_ended" );
    println( "CoDOL room entry: connect callback entered for slot " + self getEntityNumber() );
    self thread recordBegin();
    self [[level.codolRoomOriginalConnect]]();
    waittillframeend;
    println( "CoDOL room entry: original connect callback completed for slot " + self getEntityNumber() );

    if ( !self codol_roomSinglePlayerEntry() || getDvar( "g_gametype" ) != "war" )
        return;
    if ( !isDefined( game["state"] ) || game["state"] != "playing" )
        return;
    if ( !isDefined( level.players ) || level.players.size != 1 || level.players[0] != self )
        return;
    if ( !isDefined( self.connected ) || !self.connected || self.sessionstate == "playing" )
        return;
    if ( ( isDefined( self.hasSpawned ) && self.hasSpawned ) ||
         ( isDefined( self.waitingToSpawn ) && self.waitingToSpawn ) )
        return;
    if ( isDefined( self.pers["class"] ) && self.pers["class"] != "" )
        return;

    println( "CoDOL room entry: sole admitted player selects custom1 through menuClass" );
    self thread recordFirstSpawn();
    // menuClass owns real team assignment and dispatches spawnClient; the
    // gametype chooses a real map spawn and giveLoadout consumes this player's
    // validated class. This policy never supplies inventory or active state.
    self maps\mp\gametypes\_menus::menuClass( "custom1" );
    if ( isDefined( self.pers["team"] ) && isDefined( self.pers["class"] ) )
        println( "CoDOL room entry: selected team=" + self.pers["team"] + " class=" + self.pers["class"] );
}

recordBegin()
{
    self endon( "disconnect" );
    level endon( "game_ended" );
    self waittill( "begin" );
    println( "CoDOL room entry: original begin notification for slot " + self getEntityNumber() );
}

recordFirstSpawn()
{
    self endon( "disconnect" );
    level endon( "game_ended" );
    self waittill( "spawned_player" );
    println( "CoDOL room entry: spawned_player slot=" + self getEntityNumber() +
        " team=" + self.pers["team"] + " class=" + self.pers["class"] +
        " origin=(" + self.origin[0] + "," + self.origin[1] + "," + self.origin[2] + ")" );
}
