// SPDX-License-Identifier: AGPL-3.0-or-later

precache()
{
    if ( !codol_isWeaponMounted( "molotovtdreward_mp" ) )
        return false;

    precacheItem( "molotovtdreward_mp" );
    level.codolWildfireFX = loadFX( "weapon/grenade/fx_molotov_mp_blue" );
    return true;
}

precacheMolotov()
{
    if ( !codol_isWeaponMounted( "molotovcocktail_mp" ) )
        return false;

    precacheItem( "molotovcocktail_mp" );
    level.codolMolotovFX = loadFX( "weapon/grenade/fx_molotov_mp" );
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
    // Native notifications queue VM waiters: G_ExplodeMissile raises explode
    // and death before the VM resumes, so retire an unexploded missile after
    // one scheduling turn instead of cancelling synchronously on death.
    pending = spawnStruct();
    pending endon( "cancelled" );
    level thread cancelUnexploded( missile, pending );
    // Native detonation can free the bottle in the same frame.
    missile waittill( "explode", position );
    pending notify( "resolved" );
    if ( isDefined( position ) && isDefined( owner ) && !codol_isPointInWater( position ) )
        level thread burnArea( owner, position, weapon, targets );
}

cancelUnexploded( missile, pending )
{
    level endon( "game_ended" );
    pending endon( "resolved" );
    missile waittill( "death" );
    wait 0.05;
    pending notify( "cancelled" );
}

burnArea( owner, position, weapon, targets )
{
    // Wildfire uses the radius and damage of molotov_fx_tdreward_mp.
    effect = level.codolWildfireFX;
    radius = 300;
    damage = 10;
    if ( weapon == "molotovcocktail_mp" )
    {
        // Match the existing Molotov fire area in Zombie Siege.
        effect = level.codolMolotovFX;
        radius = 150;
        damage = 25;
    }
    fx = undefined;
    if ( isDefined( effect ) )
    {
        fx = spawnFX( effect, position );
        triggerFX( fx );
    }
    for ( tick = 0; tick < 6 && !level.gameEnded && isDefined( owner ); tick++ )
    {
        foreach ( target in [[ targets ]]() )
        {
            if ( !isDefined( target ) || !isAlive( target ) || isDefined( target.survival_air_goal ) )
                continue;
            if ( isPlayer( target ) && target.sessionstate != "playing" )
                continue;
            if ( abs( target.origin[2] - position[2] ) > 72 ||
                 distanceSquared( target.origin, position ) > radius * radius ||
                 !bulletTracePassed( position + ( 0, 0, 8 ), target.origin + ( 0, 0, 40 ), false, target ) )
                continue;

            hitPoint = position;
            if ( !isPlayer( target ) )
                hitPoint = target.origin;
            target doDamage( damage, hitPoint, owner, owner, 0, "MOD_EXPLOSIVE", 0, weapon );
        }
        wait 1;
    }
    if ( isDefined( fx ) )
        fx delete();
}
