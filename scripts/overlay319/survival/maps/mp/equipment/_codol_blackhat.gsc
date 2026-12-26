// SPDX-License-Identifier: AGPL-3.0-or-later
#include common_scripts\utility;
#include maps\mp\_utility;
#include maps\mp\gametypes\_hud_util;

init()
{
    level.codolBlackHatDrones = [];
    foreach ( weapon in strTok( "pda_hack_mp pda_hack_silver_mp pda_hack_pink_mp", " " ) )
        if ( codol_isWeaponMounted( weapon ) )
            precacheItem( weapon );
    precacheString( &"WEAPON_PDA_HACK" );
    precacheString( &"SPLASHES_PDA_HACK" );
}

trackDrone()
{
    drones = [];
    if ( isDefined( level.codolBlackHatDrones ) )
        foreach ( drone in level.codolBlackHatDrones )
            if ( isDefined( drone ) )
                drones[drones.size] = drone;
    drones[drones.size] = self;
    level.codolBlackHatDrones = drones;
}

watch()
{
    self endon( "disconnect" );
    for ( ;; )
    {
        self waittill( "grenade_pullback", weapon );
        if ( self codol_blackHat() == weapon )
            self hold( weapon );
        if ( level.gameEnded )
            return;
    }
}

hold( weapon )
{
    previous = undefined;
    previousOwner = undefined;
    bar = undefined;
    label = undefined;
    started = 0;
    while ( !level.gameEnded && isReallyAlive( self ) && self codol_blackHat() == weapon )
    {
        lock = self findTarget();
        if ( isDefined( lock ) )
        {
            if ( !isDefined( previous ) || previous != lock.entity ||
                 !isDefined( previousOwner ) || previousOwner != lock.owner )
            {
                destroyProgress( bar, label );
                bar = self createPrimaryProgressBar();
                bar updateBar( 0.01, 1000.0 / lock.duration );
                label = self createPrimaryProgressBarText();
                label setText( &"WEAPON_PDA_HACK" );
                started = getTime();
            }
            else if ( getTime() - started >= lock.duration && self codol_blackHat( 1 ) == weapon )
            {
                self applyHack( lock, weapon );
                self iPrintLnBold( &"SPLASHES_PDA_HACK" );
                break;
            }
            previous = lock.entity;
            previousOwner = lock.owner;
        }
        else if ( isDefined( bar ) )
        {
            destroyProgress( bar, label );
            previous = undefined;
            previousOwner = undefined;
            bar = undefined;
            label = undefined;
        }
        wait 0.05;
    }
    destroyProgress( bar, label );
}

destroyProgress( bar, label )
{
    if ( isDefined( bar ) )
        bar destroyElem();
    if ( isDefined( label ) )
        label destroyElem();
}

findTarget()
{
    aim = spawnStruct();
    aim.eye = self getEye();
    aim.forward = anglesToForward( self getPlayerAngles() );
    aim.score = 0.99;
    aim.lock = undefined;

    foreach ( owner in level.players )
    {
        if ( !self enemyOwner( owner ) )
            continue;
        self considerMines( aim, owner.claymorearray, "claymore" );
        self considerMines( aim, owner.c4array, "c4" );
        self considerMines( aim, owner.equipmentMines, "betty" );
        device = owner.deployedScrambler;
        if ( isDefined( device ) && !isDefined( device.codolScramblerDestroying ) )
            self consider( aim, device, owner, "scrambler", 1400, 900, 10 );
    }
    if ( isDefined( level.turrets ) )
        foreach ( turret in level.turrets )
            if ( isDefined( turret ) && isDefined( turret.sentryType ) &&
                 !isDefined( turret.carriedBy ) && turret.health > 0 )
                self consider( aim, turret, turret.owner, "sentry", 2000, 900, 25 );

    foreach ( crate in getEntArray( "care_package", "targetname" ) )
        if ( isDefined( crate.mode ) && crate.mode == "all" && !isDefined( crate.codolBlackHatClaimed ) &&
             !isDefined( crate.codolTrapper ) )
            self consider( aim, crate, crate.owner, "crate", 1800, 1100, 18 );

    if ( isDefined( level.UAVModels ) )
    {
        uavs = level.UAVModels;
        if ( level.teamBased )
            uavs = level.UAVModels[level.otherTeam[self.team]];
        if ( isDefined( uavs ) )
            foreach ( uav in uavs )
                if ( isDefined( uav ) && uav.health > 0 )
                {
                    duration = 2300;
                    if ( uav.codolBlackHatCounterUAV )
                        duration = 2600;
                    self consider( aim, uav, uav.owner, "uav", duration, 10500, 0, uav.maxhealth );
                }
    }
    if ( isDefined( level.helis ) )
        foreach ( heli in level.helis )
            self considerAirframe( aim, heli );
    if ( isDefined( level.littleBird ) )
        foreach ( heli in level.littleBird )
            self considerAirframe( aim, heli );
    if ( isDefined( level.harriers ) )
        foreach ( harrier in level.harriers )
            self considerAirframe( aim, harrier );

    if ( isDefined( level.ac130player ) && isDefined( level.ac130.planeModel ) &&
         level.ac130.planeModel.health > 0 )
        self consider( aim, level.ac130.planeModel, level.ac130player, "aircraft", 4500, 13500, 0, 334 );
    foreach ( drone in level.codolBlackHatDrones )
        if ( isDefined( drone ) )
            self consider( aim, drone, drone.owner, "drone", 1700, 6500, 0 );
    return aim.lock;
}

enemyOwner( owner )
{
    return isDefined( owner ) && owner != self && ( !level.teamBased || owner.team != self.team );
}

considerMines( aim, mines, kind )
{
    if ( !isDefined( mines ) )
        return;
    foreach ( device in mines )
    {
        if ( !isDefined( device ) || isDefined( device.codolPickupClosed ) ||
             isDefined( device.codolPickupClaimed ) )
            continue;
        if ( kind != "betty" && !isDefined( device.codolHackTrigger ) )
            continue;
        self consider( aim, device, device.owner, kind, 1200, 900, 10 );
    }
}

considerAirframe( aim, heli )
{
    if ( !isDefined( heli ) || heli.health <= 0 || !isDefined( heli.maxhealth ) )
        return;
    duration = 3200;
    uses = 2;
    if ( isDefined( heli.heliType ) && ( heli.heliType == "flares" || heli.heliType == "minigun" ) )
    {
        duration = 4200;
        uses = 3;
    }
    // Existing attack helicopter damage monitoring crashes at > maxhealth.
    self consider( aim, heli, heli.owner, "aircraft", duration, 10500, 0, int( heli.maxhealth / uses ) + 1 );
}

consider( aim, entity, owner, kind, duration, range, height, damage )
{
    if ( !self enemyOwner( owner ) )
        return;
    point = entity.origin + (0,0,height);
    delta = point - aim.eye;
    if ( lengthSquared( delta ) > range * range )
        return;
    score = vectorDot( vectorNormalize( delta ), aim.forward );
    if ( score <= aim.score )
        return;
    // Original player reports describe taking enemy mines through
    // map geometry. Other target categories require a visible aim point.
    if ( kind != "claymore" && kind != "c4" && kind != "betty" )
    {
        trace = bulletTrace( aim.eye, point, false, self );
        if ( trace["fraction"] < 1 && ( !isDefined( trace["entity"] ) || trace["entity"] != entity ) )
            return;
    }
    lock = spawnStruct();
    lock.entity = entity;
    lock.owner = owner;
    lock.kind = kind;
    lock.duration = duration;
    lock.damage = damage;
    aim.score = score;
    aim.lock = lock;
}

applyHack( lock, weapon )
{
    target = lock.entity;
    switch ( lock.kind )
    {
        case "claymore":
        case "c4":
            target maps\mp\perks\_codol_equipperks::takeOver( self, lock.kind );
            break;
        case "betty":
            target maps\mp\equipment\_bouncingbetty::takeOver( self );
            break;
        case "scrambler":
            target maps\mp\equipment\_scrambler::takeOver( self );
            break;
        case "sentry":
            target maps\mp\killstreaks\_autosentry::takeOver( self );
            break;
        case "crate":
            target.codolBlackHatClaimed = true;
            // All three ordinary package types already grant their contents
            // through captured, then retire the model and HUD for everyone.
            target notify( "captured", self );
            break;
        case "drone":
            target delete();
            self notify( "destroyed_killstreak" );
            break;
        case "uav":
        case "aircraft":
            target doDamage( lock.damage, target.origin, self, self, 0, "MOD_EXPLOSIVE", 0, weapon );
            break;
    }
}
