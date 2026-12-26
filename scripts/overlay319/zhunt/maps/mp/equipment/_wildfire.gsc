// SPDX-License-Identifier: AGPL-3.0-or-later

precache()
{
    if ( !codol_isWeaponMounted( "molotovtdreward_mp" ) )
        return false;

    precacheItem( "molotovtdreward_mp" );
    level.codolWildfireFX = loadFX( "weapon/grenade/fx_molotov_mp_blue" );
    return true;
}

initMultiplayer()
{
    if ( precache() )
        level thread watchConnections();
}

watchConnections()
{
    level endon( "game_ended" );
    for ( ;; )
    {
        level waittill( "connected", player );
        player thread watchMultiplayerThrows();
    }
}

watchMultiplayerThrows()
{
    self endon( "disconnect" );
    level endon( "game_ended" );
    for ( ;; )
    {
        self waittill( "grenade_fire", missile, weapon );
        if ( isDefined( missile ) && weapon == "molotovtdreward_mp" )
            level thread waitForImpact( missile, self, weapon, ::multiplayerTargets );
    }
}

survivalThrow( owner, weapon )
{
    level thread waitForImpact( self, owner, weapon, ::survivalTargets );
}

zombieThrow( owner, weapon )
{
    level thread waitForImpact( self, owner, weapon, ::zombieTargets );
}

multiplayerTargets()
{
    return level.players;
}

survivalTargets()
{
    return level.survival_live;
}

zombieTargets()
{
    return level.zombies;
}

waitForImpact( missile, owner, weapon, targets )
{
    level endon( "game_ended" );
    // Native detonation can free the bottle in the same frame.
    missile waittill( "explode", position );
    if ( isDefined( position ) && isDefined( owner ) && !codol_isPointInWater( position ) )
        level thread burnArea( owner, position, weapon, targets );
}

burnArea( owner, position, weapon, targets )
{
    fx = spawnFX( level.codolWildfireFX, position );
    triggerFX( fx );
    // The original molotov_fx_tdreward_mp defines radius 300 and damage 10.
    // Use the Siege Molotov's existing burn duration and tick interval.
    for ( tick = 0; tick < 6 && !level.gameEnded && isDefined( owner ); tick++ )
    {
        foreach ( target in [[ targets ]]() )
        {
            if ( !isDefined( target ) || !isAlive( target ) || isDefined( target.survival_air_goal ) )
                continue;
            if ( isPlayer( target ) && target.sessionstate != "playing" )
                continue;
            if ( abs( target.origin[2] - position[2] ) > 72 ||
                 distanceSquared( target.origin, position ) > 300 * 300 ||
                 !bulletTracePassed( position + ( 0, 0, 8 ), target.origin + ( 0, 0, 40 ), false, target ) )
                continue;

            target doDamage( 10, position, owner, owner, 0, "MOD_EXPLOSIVE", 0, weapon );
        }
        wait 1;
    }
    if ( isDefined( fx ) )
        fx delete();
}
