// Modified for r1xo-server (2026-12): match base maps/mp/_compass::setupMiniMap 1-arg signature.
// SPDX-License-Identifier: AGPL-3.0-or-later
// Shared retail HUD contract for every zhunt chapter. The original Scaleform
// controls consume PS3834 slots; no parallel text/cash/boss widgets are created.
init()
{
    precacheString( &"MP_DEFEAT" );
    precacheString( &"MP_VICTORY" );
    level.zhunt_result_places = [];
    level.zhunt_result_places[0] = &"MP_FIRSTPLACE_NAME";
    level.zhunt_result_places[1] = &"MP_SECONDPLACE_NAME";
    level.zhunt_result_places[2] = &"MP_THIRDPLACE_NAME";
    foreach ( label in level.zhunt_result_places )
        precacheString( label );
    precacheMenu( "splash" );
    precacheMenu( "kiosk_zhunter_locker" );
    precacheMenu( "sf_zhunt_boss_result" );
    precacheString( &"ZHUNT_BOSS_MISSION_START_HINT" );
    precacheMenu( "zhunt_boss_intro" );
    precacheMenu( "zhunt_boss_intro_roof" );
    precacheMenu( "respawnpopupmenurevive" );
    precacheMenu( "changeclass_marines" );
    precacheShader( "white" );
    precacheShader( "objective_onscreen" );
    precacheShader( "waypoint_zhunt_target" );
    precacheShader( "waypoint_zhunt_protect" );
    precacheShader( "kiosk_support_zhunt_minimap" );
    if ( getDvar( "mapname" ) == "mp_deathmarch_chap1_b" )
    {
        precacheShader( "compassping_white" );
        precacheShader( "hud_dpad_arrow" );
        precacheString( &"ZHUNT_DATA_UPLOADING" );
        precacheString( &"ZHUNT_SIGNAL_WEAK" );
        level.zhunt_upload_fx = loadFx( "misc/dm_ui_dom_circle" );
    }
    if ( level.zhunt_chapter == 1 )
        precacheString( &"ZHUNT_KILL_COUNTER" );
    level.zhunt_hud_values = [];
    for ( i = 0; i < 16; i++ )
        level.zhunt_hud_values[i] = 8191;
    level.zhunt_hud_values[5] = 0;
    initMapMarkers();
    level thread timer();
}

initPlayer()
{
    self.zhunt.reward_notifications = [];
    self.zhunt.part_notifications = [];
    self thread rewardNotifications();
    self thread rewardNotificationQueue();
    self thread partNotificationQueue();
    self.zhunt.hud_weapon_rank = undefined;
    self.zhunt_hud_last = [];
    for ( i = 0; i < 16; i++ )
        self publish( i, level.zhunt_hud_values[i] );
    self setClientDvar( "ui_zhunt_boss_hp_base_stage", 0 );
    if ( getDvar( "mapname" ) == "mp_deathmarch_chap1_b" )
    {
        self.zhunt_titan_health = "0|0";
        self setClientDvar( "ui_zhunt_zombie_hp", self.zhunt_titan_health );
    }
    self setClientDvar( "ui_zhunt_wait_revive", 0 );
}

updatePlayer( cash, rank, health, maxHealth, charge, skillActive )
{
    rank = int( rank );
    self codol_publishZhuntPlayer( int( cash ), rank );
    // The legacy HUD dvar is a reliable command. Queue it only when it changes.
    if ( !isDefined( self.zhunt.hud_weapon_rank ) || self.zhunt.hud_weapon_rank != rank )
    {
        self setClientDvar( "zhunter_weapon_level", rank );
        self.zhunt.hud_weapon_rank = rank;
    }
    // HP is already the real PS stats0/2; do not change gameplay here.
    // Character/weapon abilities own charge, activation and buff presentation.
}

publish( slot, value )
{
    if ( !isDefined( self.zhunt_hud_last ) )
        self.zhunt_hud_last = [];
    value = int( value );
    if ( isDefined( self.zhunt_hud_last[slot] ) && self.zhunt_hud_last[slot] == value )
        return;
    self codol_publishZhuntHud( slot, value );
    self.zhunt_hud_last[slot] = value;
}

publishAll( slot, value )
{
    level.zhunt_hud_values[slot] = int( value );
    foreach ( player in getPlayers() )
        player publish( slot, value );
}

setObjective( text, icon, origin )
{
    // C1 713620 resolves the chapter's own mission CSV and localized guide.
    id = 0;
    // The obstacle row also enables the client's elapsed-time display.
    // Keep it hidden while the APC is still driving up to the crystals.
    if ( isDefined( level.zhunt_task ) && isDefined( level.zhunt_task.id ) && level.zhunt_task.kind != "obstacle" )
        id = int( level.zhunt_task.id );
    publishAll( 2, id );
    publishAll( 3, 0 );
    publishAll( 4, 0 );
    publishAll( 6, 0 );
    publishAll( 7, 0 );
    setObjectiveMarker( origin );
}

initMapMarkers()
{
    setupMiniMap();
    level.zhunt_supply_markers = [];
    supplyMarkers( "supply_ammo", "misc/ui_kiosk_ammo" );
    supplyMarkers( "supply_heal", "misc/ui_kiosk_health" );
    supplyMarkers( "kiosk_zhunt", "misc/ui_kiosk_support" );

    // Slot 0 is the mission. Enemy contacts use the client radar sweep.
    slot = 1;
    foreach ( kiosk in getEntArray( "kiosk_zhunt", "targetname" ) )
    {
        if ( slot == 32 )
            break;
        objective_add( slot, "active", kiosk.origin, "kiosk_support_zhunt_minimap" );
        slot++;
    }
    level.zhunt_kiosk_end_slot = slot;
    setTeamSpyplane( "allies", 1 );
    level thread cleanupMapMarkers();
}

setupMiniMap()
{
    // Chapter 1's base MapEnts and addon each contain the same corner pair.
    // Deduplicate before using the shared north-relative corner projection.
    corners = [];
    foreach ( corner in getEntArray( "minimap_corner", "targetname" ) )
    {
        duplicate = false;
        foreach ( previous in corners )
            if ( distanceSquared( corner.origin, previous.origin ) == 0 )
                duplicate = true;
        if ( !duplicate )
            corners[corners.size] = corner;
    }
    map = getDvar( "mapname" );
    // Both Chapter 1 compass images are square with the shorter world
    // axis padded equally on either side of the authored corner pair.
    level.requiredMapAspectRatio = 0;
    if ( map == "mp_deathmarch_chap1" || map == "mp_deathmarch_chap1_b" )
        level.requiredMapAspectRatio = 1;
    maps\mp\_compass::setupMiniMap( "compass_map_" + map );
}

supplyMarkers( targetname, effectName )
{
    // The signed zone's type-30 names are pooled strings. Its inline
    // gfx_ui_kiosk_* strings belong to the child materials.
    effect = loadFx( effectName );
    foreach ( station in getEntArray( targetname, "targetname" ) )
    {
        icon = spawnFx( effect, supplyMarkerPosition( station ) );
        codol_fxKillOnDelete( icon );
        // Map setup can run at time zero, the client sentinel for dormant FX.
        triggerFx( icon, ( getTime() + 50 ) / 1000.0 );
        level.zhunt_supply_markers[level.zhunt_supply_markers.size] = icon;
    }
}

supplyMarkerPosition( station )
{
    height = 32;
    if ( isDefined( station.model ) )
    {
        bounds = codol_modelBounds( station.model );
        if ( isDefined( bounds ) )
        {
            // Non-solid script models report an origin-sized linked bound.
            // Rotate the mounted model bounds to find the top of a tilted box.
            low = bounds[0];
            high = bounds[1];
            forward = anglesToForward( station.angles );
            left = anglesToRight( station.angles ) * -1;
            up = anglesToUp( station.angles );
            height = max( low[0] * forward[2], high[0] * forward[2] ) +
                max( low[1] * left[2], high[1] * left[2] ) +
                max( low[2] * up[2], high[2] * up[2] );
        }
    }
    return station.origin + ( 0, 0, height + 12 );
}

setObjectiveMarker( origin, protect )
{
    // At the farm the crash-site supplies stay marked throughout preparation.
    if ( isDefined( level.zhunt_task ) && level.zhunt_task.kind == "boss" &&
         getDvar( "mapname" ) == "mp_deathmarch_chap1" )
        return;
    clearObjectiveMarker();
    if ( !isDefined( origin ) || !isDefined( level.zhunt_task ) || level.zhunt_task.kind == "boss" )
        return;
    shader = "waypoint_zhunt_target";
    if ( level.zhunt_task.kind == "protect" || ( isDefined( protect ) && protect ) )
        shader = "waypoint_zhunt_protect";
    objective_add( 0, "current", origin, shader );
    marker = newHudElem();
    marker.x = origin[0];
    marker.y = origin[1];
    marker.z = origin[2];
    marker.archived = false;
    marker.foreground = true;
    marker.hidewheninmenu = true;
    marker.color = ( 1, 1, 1 );
    // The retail objective_onscreen material draws a 22/64-width disc.
    // Its native waypoint dimensions are 36 virtual pixels before scaling.
    marker.alpha = 0.65;
    if ( isDefined( protect ) && protect )
        marker setShader( shader );
    else
        marker setShader( "objective_onscreen" );
    marker setWaypoint( true, true, true );
    marker codolShowWaypointDistance();
    marker setWaypointEdgeStyle_SecondaryArrow();
    level.zhunt_objective_marker = marker;
}

clearObjectiveMarker()
{
    if ( isDefined( level.zhunt_objective_marker ) )
        level.zhunt_objective_marker destroy();
    level.zhunt_objective_marker = undefined;
    if ( isDefined( level.zhunt_boss_marker ) )
        level.zhunt_boss_marker codol_setZhuntBossRadar( false );
    level.zhunt_boss_marker = undefined;
    objective_delete( 0 );
}

cleanupMapMarkers()
{
    level waittill( "game_ended" );
    clearCityUpload();
    clearObjectiveMarker();
    setTeamSpyplane( "allies", 0 );
    for ( slot = 1; slot < level.zhunt_kiosk_end_slot; slot++ )
        objective_delete( slot );
    foreach ( marker in level.zhunt_supply_markers )
        if ( isDefined( marker ) )
            marker delete();
}

setProgress( kind, percent, visible )
{
    if ( isCityUpload( kind ) )
    {
        if ( !visible )
        {
            clearCityUpload();
            return;
        }
        // The city HUD receives the mission slots but can omit the top panel.
        showCityUpload( percent );
    }
    if ( kind == "obstacle" )
    {
        if ( !visible )
            publishAll( 2, 0 );
        else if ( level.zhunt_hud_values[2] != int( level.zhunt_task.id ) )
        {
            // startProgress sets updated_at when the drill engages. The
            // client reads this base-8190 timestamp as soon as it sees the ID.
            start = level.zhunt_task.updated_at;
            publishAll( 3, start % 8190 );
            publishAll( 4, int( start / 8190 ) );
            publishAll( 2, int( level.zhunt_task.id ) );
        }
        return;
    }
    if ( !visible )
        return;
    percent = clamp( percent, 0, 100 );
    if ( kind == "domination" )
    {
        // 6d2b80: state1 active, state2 contested; slot4 is integer percent.
        if ( !isDefined( level.zhunt_hud_running ) || level.zhunt_hud_running )
            publishAll( 3, 1 );
        else
            publishAll( 3, 2 );
        publishAll( 4, int( percent ) );
    }
    else if ( kind == "protect" )
    {
        // 6d2720: 4095 denotes the scripted timer, with start in slots6/7.
        // The packed pair is completion and protected health, each /63.
        publishAll( 3, 4095 );
        health = 1;
        if ( isDefined( level.zhunt_defend_target ) && isDefined( level.zhunt_defend_target.zhunt_maxhealth ) && level.zhunt_defend_target.zhunt_maxhealth > 0 )
            health = clamp( float( level.zhunt_defend_target.health ) / level.zhunt_defend_target.zhunt_maxhealth, 0, 1 );
        publishAll( 4, int( percent * 63 / 100 ) + int( health * 63 ) * 64 );
        start = taskStart();
        publishAll( 6, start % 8190 );
        publishAll( 7, int( start / 8190 ) );
    }
}

taskStart()
{
    elapsed = 0;
    if ( isDefined( level.zhunt_task ) && isDefined( level.zhunt_task.elapsed_ms ) )
        elapsed = level.zhunt_task.elapsed_ms;
    return int( getTime() - elapsed );
}

setProgressState( running )
{
    level.zhunt_hud_running = running;
    if ( isDefined( level.zhunt_upload ) )
        uploadStatus( running );
    if ( isDefined( level.zhunt_task ) && level.zhunt_task.kind == "domination" )
    {
        if ( running ) publishAll( 3, 1 );
        else publishAll( 3, 2 );
    }
}

isCityUpload( kind )
{
    return kind == "domination" && getDvar( "mapname" ) == "mp_deathmarch_chap1_b" &&
        isDefined( level.zhunt_task ) && level.zhunt_task.id == "4";
}

// Use the same 480-high, top-centred space as the chapter HUD. Keep the
// shared elements alive for the whole capture, including when nobody is in it.
uploadElement( x, y )
{
    elem = newHudElem();
    elem.horzAlign = "center";
    elem.vertAlign = "top";
    elem.alignX = "center";
    elem.alignY = "middle";
    elem.x = x;
    elem.y = y;
    elem.foreground = true;
    elem.hideWhenInMenu = true;
    elem.archived = false;
    elem.color = ( 0.94, 0.95, 0.86 );
    elem.sort = 10 + level.zhunt_upload.elements.size;
    level.zhunt_upload.elements[level.zhunt_upload.elements.size] = elem;
    return elem;
}

uploadLayer( shader, y, width, height, dark )
{
    elem = uploadElement( 0, y );
    if ( dark )
        elem.color = ( 0.025, 0.035, 0.04 );
    elem setShader( shader, width, height );
}

uploadAntenna()
{
    // The disc and arrow textures have transparent margins. Size the
    // visible badge to 38 units, with two open arcs above the mast.
    disc = "compassping_white";
    mast = "hud_dpad_arrow";
    uploadLayer( disc, 55, 42, 42, false );
    uploadLayer( disc, 55, 40, 40, true );
    uploadLayer( disc, 52, 26, 24, false );
    uploadLayer( disc, 52, 22, 20, true );
    uploadLayer( disc, 52, 16, 15, false );
    uploadLayer( disc, 52, 12, 11, true );
    uploadLayer( "white", 56, 25, 16, true );
    uploadLayer( mast, 60, 28, 23, false );
    uploadLayer( mast, 61, 21, 16, true );
    uploadLayer( mast, 68, 18, 6, true );
    uploadLayer( "white", 60, 10, 1, false );
    uploadLayer( "white", 64, 15, 1, false );
    uploadLayer( disc, 51.5, 5, 5, false );
}

uploadText( anchor, scale )
{
    elem = uploadElement( 0, 83 );
    elem.alignX = anchor;
    elem.font = "objective";
    elem.fontScale = scale;
    return elem;
}

uploadStatus( running )
{
    display = level.zhunt_upload;
    if ( isDefined( display.running ) && display.running == running )
        return;
    display.running = running;
    if ( running )
        display.caption setText( &"ZHUNT_DATA_UPLOADING" );
    else
        display.caption setText( &"ZHUNT_SIGNAL_WEAK" );
}

showCityUpload( percent )
{
    if ( !isDefined( level.zhunt_upload ) )
    {
        origin = level.zhunt_task.origin;
        setObjectiveMarker( origin, true );
        display = spawnStruct();
        display.elements = [];
        level.zhunt_upload = display;
        if ( isDefined( level.zhunt_upload_fx ) )
        {
            display.ring = spawnFx( level.zhunt_upload_fx, origin + ( 0, 0, 2 ), ( 1, 0, 0 ), ( 0, 0, 1 ) );
            codol_fxKillOnDelete( display.ring );
            triggerFx( display.ring );
        }
        uploadAntenna();
        display.caption = uploadText( "right", 1.0 );
        display.number = uploadText( "right", 1.5 );
        display.suffix = uploadText( "left", 1.5 );
        // The client replaces ASCII percent with a period in network strings.
        display.suffix setText( codol_legacyHudText( "％" ) );
        uploadStatus( level.zhunt_task.running );
    }

    display = level.zhunt_upload;
    value = int( clamp( percent, 0, 100 ) );
    if ( isDefined( display.percent ) && display.percent == value )
        return;
    display.percent = value;
    // Reserve room for the digits when crossing 9% and 99%.
    right = 19;
    if ( value >= 10 ) right += 5;
    if ( value == 100 ) right += 5;
    display.caption.x = 23 - right;
    display.number.x = right;
    display.suffix.x = right;
    display.number setValue( value );
}

clearCityUpload()
{
    if ( !isDefined( level.zhunt_upload ) ) return;
    display = level.zhunt_upload;
    foreach ( elem in display.elements )
        if ( isDefined( elem ) )
            elem destroy();
    if ( isDefined( display.ring ) )
        display.ring delete();
    level.zhunt_upload = undefined;
    level.zhunt_hud_running = undefined;
    publishAll( 3, 0 );
    publishAll( 4, 0 );
    clearObjectiveMarker();
}

markBoss( boss )
{
    // Retire the previous mission waypoint. Only the actor radar draws both
    // the hunter skull and its rotating direction layer in this game type.
    clearObjectiveMarker();
    boss codol_setZhuntBossRadar( true );
    level.zhunt_boss_marker = boss;
}

unmarkBoss( actor )
{
    if ( isDefined( level.zhunt_boss_marker ) && level.zhunt_boss_marker == actor )
        clearObjectiveMarker();
}

setBoss( name, health, maxHealth, parts )
{
    publishAll( 3, int( name ) );
    ratio = 0;
    if ( maxHealth > 0 )
        ratio = clamp( float( health ) / maxHealth, 0, 1 );
    publishAll( 4, int( ratio * 8190 ) );
    mask = 0;
    if ( isDefined( parts ) )
        foreach ( part in parts )
            if ( isDefined( part.broken ) && part.broken && part.index >= 0 && part.index < 3 )
                mask = mask | ( 2 << part.index );
    publishAll( 6, mask );
    if ( int( name ) == 5002 && getDvar( "mapname" ) == "mp_deathmarch_chap1_b" )
        publishTitanHealth( "5002|" + ratio );
}

publishTitanHealth( value )
{
    // C1 6D15B0 uses the string when its mission row does not enter
    // the packed boss path. Its fallback parses the ID and ratio with "%d|%f".
    foreach ( player in getPlayers() )
    {
        if ( isDefined( player.zhunt_titan_health ) && player.zhunt_titan_health == value )
            continue;
        player.zhunt_titan_health = value;
        player setClientDvar( "ui_zhunt_zombie_hp", value );
    }
}

clearBoss()
{
    publishAll( 3, 0 );
    publishAll( 4, 0 );
    publishAll( 6, 0 );
    if ( getDvar( "mapname" ) == "mp_deathmarch_chap1_b" )
        publishTitanHealth( "0|0" );
}

setSpeaker( storyID, visible )
{
    if ( visible )
        self publish( 5, int( storyID ) );
    else
        self publish( 5, 0 );
}

setInteraction( text, visible )
{
    if ( visible )
        self forceUseHintOn( codol_localizedText( text ) );
    else
        self forceUseHintOff();
}

openShop()
{
    self openMenu( "kiosk_zhunter_locker" );
}

closeShop()
{
    self closeMenu( "kiosk_zhunter_locker" );
}

showBossPreparation( deadline )
{
    level.zhunt_prep_title = maps\mp\gametypes\_zhunt_entry::centerText( -110, "objective", 1.6 );
    level.zhunt_prep_title.color = ( 0.12, 0.60, 1 );
    level.zhunt_prep_title setText( &"ZHUNT_BOSS_MISSION_START_HINT" );
    level.zhunt_prep_number = maps\mp\gametypes\_zhunt_entry::centerText( -80, "hudbig", 1.6 );
    shown = 0;
    while ( getTime() < deadline && !level.zhunt_stage_finished )
    {
        remaining = int( ceil( ( deadline - getTime() ) / 1000.0 ) );
        if ( shown != remaining )
        {
            level.zhunt_prep_number setValue( remaining );
            if ( remaining > 0 && remaining <= 10 )
                foreach ( player in level.players )
                    player playLocalSound( "countdown" );
            shown = remaining;
        }
        wait( 0.05 );
    }
    clearBossPreparation();
}

clearBossPreparation()
{
    if ( isDefined( level.zhunt_prep_title ) )
        level.zhunt_prep_title destroy();
    if ( isDefined( level.zhunt_prep_number ) )
        level.zhunt_prep_number destroy();
    level.zhunt_prep_title = undefined;
    level.zhunt_prep_number = undefined;
}

openBossIntro( suffix )
{
    // 5F0743 skips exactly the 16 bytes in "zhunt_boss_intro". Everything
    // after them is appended to mapname for the original Bink table lookup.
    if ( !isDefined( suffix ) ) suffix = "";
    self.zhunt_boss_intro_menu = "zhunt_boss_intro" + suffix;
    if ( isDefined( self.zhunt.shop_open ) && self.zhunt.shop_open )
    {
        self.zhunt.shop_open = false;
        self.zhunt.bag_purchase = undefined;
        self closeShop();
    }
    // Menu publication can be deferred behind reliable configstrings.
    self endon( "disconnect" );
    self endon( "zhunt_close_intro" );
    while ( self openMenu( self.zhunt_boss_intro_menu ) != 1 )
        wait( 0.05 );
}

closeBossIntro()
{
    self notify( "zhunt_close_intro" );
    // The matching special close dispatcher stops Bink and closes its menu.
    if ( isDefined( self.zhunt_boss_intro_menu ) )
        self closeMenu( self.zhunt_boss_intro_menu );
    self.zhunt_boss_intro_menu = undefined;
}

setRevive( waitSeconds, coins, usesRemaining )
{
    // Retail713d50 owns its fixed25s timer from the PS10 bit11 transition.
    // Zero seconds may still allow a token rescue; only clearRevive closes it.
    self codol_setZhuntRevive( true );
    if ( coins < 0 || usesRemaining < 0 ) return;
    limit = getDvarInt( "scr_zhunt_max_revives" );
    spent = int( clamp( limit - usesRemaining, 0, limit ) );
    canBuy = int( usesRemaining > 0 );
    info = spent + "," + int( coins ) + ",0," + limit + "," + canBuy + ",0,0";
    if ( !isDefined( self.zhunt_revive_info ) || self.zhunt_revive_info != info )
    {
        // showRevivePrompt selects the single-coin Zhunt view when this
        // selector is on and the rampage-use field (last CSV field) is zero.
        self setClientDvar( "ui_tok_info", info );
        self setClientDvar( "ui_allow_ingamepurchase", 1 );
        self.zhunt_revive_info = info;
    }
    if ( !isDefined( self.zhunt_revive_panel ) || !self.zhunt_revive_panel )
        self.zhunt_revive_panel = ( self openMenuNoMouse( "respawnpopupmenurevive" ) == 1 );
}

clearRevive()
{
    self codol_setZhuntRevive( false );
    if ( isDefined( self.zhunt_revive_panel ) && self.zhunt_revive_panel )
        self closeMenu( "respawnpopupmenurevive" );
    self.zhunt_revive_panel = false;
    // The movie also reads the selector to choose which page to close.
    self setClientDvar( "ui_allow_ingamepurchase", 0 );
    self setClientDvar( "ui_tok_info", "0,0,0,0,0,0,0" );
    self.zhunt_revive_info = undefined;
}

showResult( result )
{
    // Retail 6dbe00 / 6dbea0 / 6dbff0 snapshot these inputs when the movie opens.
    body = "" + result.boss_id;
    foreach ( part in result.parts )
        body += "|" + part;
    self setClientDvars( "ui_zhunt_boss_fight_stats", "" + int( result.damage_score ) + "|" + int( result.survival_score ) + "|" + int( result.time_score ) + "|" + int( result.combat_time ) + "|" + int( result.deaths ) + "|" + int( result.elapsed ),
        "ui_bossBodyDestroyedInfo", body, "zhunt_damage_to_boss", result.ranking,
        "ui_playlist_difficulty", result.difficulty );
    self endon( "disconnect" );
    self endon( "zhunt_close_result" );
    while ( self openMenu( "sf_zhunt_boss_result" ) != 1 )
        wait( 0.05 );
}

closeResult()
{
    self notify( "zhunt_close_result" );
    self closeMenu( "sf_zhunt_boss_result" );
}

stageVictory( ranked )
{
    headline = newHudElem();
    headline.horzAlign = "center";
    headline.vertAlign = "top";
    headline.alignX = "center";
    headline.y = 32;
    headline.font = "hudbig";
    headline.fontScale = 2;
    headline.foreground = true;
    headline.archived = false;
    headline.glowColor = ( 0.12, 0.45, 0.72 );
    headline.glowAlpha = 1;
    headline setText( &"MP_VICTORY" );
    for ( i = 0; i < min( ranked.size, level.zhunt_result_places.size ); i++ )
    {
        if ( !isDefined( ranked[i] ) ) continue;
        line = newHudElem();
        line.horzAlign = "center";
        line.vertAlign = "top";
        line.alignX = "center";
        line.y = 82 + i * 28;
        line.font = "objective";
        line.fontScale = 1.3;
        line.foreground = true;
        line.archived = false;
        line.label = level.zhunt_result_places[i];
        line setPlayerNameString( ranked[i] );
    }

    wait( 6 );
    fade = newHudElem();
    fade.horzAlign = "fullscreen";
    fade.vertAlign = "fullscreen";
    fade.color = ( 0, 0, 0 );
    fade.alpha = 0;
    fade.sort = -5;
    fade.archived = false;
    fade setShader( "white", 640, 480 );
    fade fadeOverTime( 1 );
    fade.alpha = 1;
    wait( 2 );
}

showDefeat( reason )
{
    // The captured footage has no failure. Reuse MP's localized outcome
    // title and placement; this is a reconstruction, not a recovered zhunt
    // failure movie. Keep internal reason identifiers out of player text.
    self closeResult();
    if ( isDefined( self.zhunt.defeat_title ) )
        return;
    title = newClientHudElem( self );
    title.font = "hudbig";
    title.fontScale = 1.5;
    title.horzAlign = "center";
    title.vertAlign = "middle";
    title.alignX = "center";
    title.alignY = "middle";
    title.y = -134;
    title.foreground = true;
    title.hideWhenInMenu = false;
    title.archived = false;
    title.glowColor = ( 0.9, 0.6, 0.6 );
    title.glowAlpha = 1;
    title setText( &"MP_DEFEAT" );
    self.zhunt.defeat_title = title;
}

showMissionComplete( payout )
{
    showTeamSplash( "zhunt_mission_complete", payout );
}

showTeamSplash( splash, payout )
{
    sound = tableLookup( "mp/splashTable.csv", 0, splash, 9 );
    foreach ( player in level.players )
    {
        if ( player.sessionstate != "playing" ) continue;
        player showHudSplash( splash, 0, payout );
        player playLocalSound( sound );
    }
}

showPartBroken( splash, payout )
{
    notice = spawnStruct();
    notice.splash = splash;
    notice.payout = payout;
    self.zhunt.part_notifications[self.zhunt.part_notifications.size] = notice;
}

partNotificationQueue()
{
    self endon( "disconnect" );
    level endon( "zhunt_travel" );
    index = 0;
    while ( !level.zhunt_travelling )
    {
        if ( index >= self.zhunt.part_notifications.size )
        {
            wait( 0.05 );
            continue;
        }
        notice = self.zhunt.part_notifications[index];
        index++;
        self showHudSplash( notice.splash, 0, int( notice.payout ) );
        sound = tableLookup( "mp/splashTable.csv", 0, notice.splash, 9 );
        if ( sound != "" )
            self playLocalSound( sound );
        wait( float( tableLookup( "mp/splashTable.csv", 0, notice.splash, 4 ) ) );
    }
}

showRewardCrate( actorID, eventID )
{
    // 6ddb70 consumes and clears this two-integer notification. Call only for
    // a committed grant; the reward owner sequences multiple notifications.
    self setClientDvar( "ui_zhunt_obtain_crate_info", "" + int( actorID ) + "|" + int( eventID ) );
}

rewardNotifications()
{
    self endon( "disconnect" );
    for ( ;; )
    {
        self waittill( "zhunt_reward_committed", record );
        self.zhunt.reward_notifications[self.zhunt.reward_notifications.size] = record;
    }
}

rewardNotificationQueue()
{
    self endon( "disconnect" );
    cursor = 0;
    while ( !level.zhunt_travelling )
    {
        if ( cursor < self.zhunt.reward_notifications.size )
        {
            record = self.zhunt.reward_notifications[cursor];
            cursor++;
            self showRewardCrate( record.actor, record.part );
            // The retail consumer clears the dvar on receipt. Space committed
            // grants so simultaneous part/kill awards cannot overwrite it.
            wait( 2 );
        }
        else
            wait( 0.05 );
    }
}

shutdownPlayer()
{
    if ( !isDefined( self.zhunt ) )
        return;
    if ( isDefined( self.zhunt.defeat_title ) )
    {
        self.zhunt.defeat_title destroy();
        self.zhunt.defeat_title = undefined;
    }
    self closeShop();
    self closeBossIntro();
    self clearRevive();
    self closeMenu( "sf_zhunt_boss_result" );
    self forceUseHintOff();
    self setClientDvar( "ui_zhunt_wait_revive", 0 );
    self publish( 5, 0 );
}

timer()
{
    level endon( "game_ended" );
    previous = -1;
    for ( ;; )
    {
        if ( isDefined( level.zhunt_deadline ) && previous != level.zhunt_deadline )
        {
            previous = level.zhunt_deadline;
            setGameEndTime( previous );
        }
        wait 0.2;
    }
}

clamp( value, low, high )
{
    if ( value < low ) return low;
    if ( value > high ) return high;
    return value;
}
