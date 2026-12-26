// Original map trigger indices, coCollectibles rows and secure collectible bits.
// The C1 scoreboard reads its four entries through objective info strings.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\mp\gametypes\_zombiemode_utility;

init()
{
    level.zm_intel_items = [];
    level.zm_intel_ended = false;
    map = getDvar( "mapname" );
    if ( map != "zm_asylum_sh" && map != "zm_prototype_sh" &&
         map != "zm_sumpf_sh" && map != "zm_factory_sh" )
        return;
    precacheString( &"SCRIPT_INTELLIGENCE_PICKUP" );
    difficulty = "easy";
    if ( level.zm_difficulty == 1 ) difficulty = "medium";
    if ( level.zm_difficulty >= 2 ) difficulty = "hard";
    candidates = getEntArray( "intel_collectible", "targetname" );
    foreach ( item in candidates )
    {
        item.zm_intel_models = getEntArray( item.target, "targetname" );
        if ( item.script_difficulty != difficulty )
        {
            foreach ( model in item.zm_intel_models ) model hide();
            item disable_trigger();
            continue;
        }
        item.zm_intel_row = int( item.script_index );
        item.zm_intel_collected = false;
        // Rows are not globally unique map entities: Factory deliberately
        // reuses the original Proto 0..11 rows. Do not invent replacement text.
        item.zm_intel_title = tableLookupIString( "mp/coCollectibles.csv", 0, "" + item.zm_intel_row, 0 );
        item.zm_intel_icon = tableLookupByRow( "mp/coCollectibles.csv", item.zm_intel_row, 2 );
        if ( isDefined( item.zm_intel_icon ) && item.zm_intel_icon != "" )
            precacheShader( item.zm_intel_icon );
        item setCursorHint( "HINT_NOICON" );
        item setHintString( &"SCRIPT_INTELLIGENCE_PICKUP" );
        level.zm_intel_items[ level.zm_intel_items.size ] = item;
    }
    // MapEnts order is not narrative order (notably Asylum and Sumpf).
    for ( i = 0; i < level.zm_intel_items.size; i++ )
        for ( j = i + 1; j < level.zm_intel_items.size; j++ )
            if ( level.zm_intel_items[ j ].zm_intel_row < level.zm_intel_items[ i ].zm_intel_row )
            {
                swap = level.zm_intel_items[ i ];
                level.zm_intel_items[ i ] = level.zm_intel_items[ j ];
                level.zm_intel_items[ j ] = swap;
            }
    if ( level.zm_intel_items.size != 4 )
    {
        codolPrintLn( "CoDOL zm intel: expected four authored entries, got " + level.zm_intel_items.size );
        return;
    }
    for ( i = 0; i < level.zm_intel_items.size; i++ )
    {
        item = level.zm_intel_items[ i ];
        item.zm_intel_slot = i;
        objective_add( i, "invisible", item.origin );
        if ( isDefined( item.zm_intel_icon ) && item.zm_intel_icon != "" )
            objective_icon( i, item.zm_intel_icon );
        item thread use_think();
    }
    level thread on_connect();
    level thread on_end();
}

eligible_profile()
{
    return !self.isbot || getDvarInt( "scr_zm_intel_testclients" );
}

on_connect()
{
    level endon( "end_game" );
    for ( ;; )
    {
        level waittill( "connected", player );
        player init_player();
    }
}

init_player()
{
    if ( !self eligible_profile() || level.zm_intel_ended ) return;
    self setClientDvar( "max_intel", 4 );
    self.zm_intel_count = 0;
    foreach ( item in level.zm_intel_items )
    {
        found = self getPlayerData( "collectibles", item.zm_intel_row );
        if ( item.zm_intel_collected && !found )
        {
            self setPlayerData( "collectibles", item.zm_intel_row, 1 );
            found = true;
        }
        if ( found )
        {
            self.zm_intel_count++;
            if ( isDefined( item.zm_intel_slot ) )
                objective_state( item.zm_intel_slot, "active" );
        }
        item set_hidden( self, found );
    }
}

set_hidden( player, hidden )
{
    self codol_hideFromPlayer( player, hidden );
    if ( hidden ) self disablePlayerUse( player );
    else self enablePlayerUse( player );
    foreach ( model in self.zm_intel_models ) model codol_hideFromPlayer( player, hidden );
}

use_think()
{
    level endon( "end_game" );
    for ( ;; )
    {
        self waittill( "trigger", player );
        self try_collect( player );
    }
}

try_collect( player )
{
    if ( level.zm_intel_ended || level.gameEnded || !is_player_valid( player ) ||
         !player eligible_profile() || !player useButtonPressed() || player in_revive_trigger() ||
         is_true( player.is_drinking ) )
        return false;
    if ( self.zm_intel_collected || player getPlayerData( "collectibles", self.zm_intel_row ) ) return false;
    // Original squad rule (confirmed by the user): one pickup unlocks the
    // item for the whole team. Claim before any wait or threaded feedback.
    self.zm_intel_collected = true;
    if ( isDefined( self.zm_intel_slot ) )
        objective_state( self.zm_intel_slot, "active" );
    players = getPlayers();
    foreach ( member in players )
    {
        if ( !member eligible_profile() ) continue;
        member setPlayerData( "collectibles", self.zm_intel_row, 1 );
        member init_player();
        member notify( "zm_intel_found", self.zm_intel_row );
        if ( isAlive( member ) && is_true( member.zm_audio_started ) )
            member thread maps\mp\gametypes\_zombiemode_audio::priority_line( "fx_zm_gen_intel_0" + member.zm_intel_count );
    }
    return true;
}

on_end()
{
    level waittill( "end_game" );
    level.zm_intel_ended = true;
    foreach ( item in level.zm_intel_items )
    {
        item setHintString( "" );
        item disable_trigger();
    }
}
