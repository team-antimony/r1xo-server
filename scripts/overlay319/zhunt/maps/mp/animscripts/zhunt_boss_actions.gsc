// SPDX-License-Identifier: AGPL-3.0-or-later
// Chapter-one HOG/Titan attack presentation and world-space contacts.
active( boss )
{
    return isDefined( boss ) && boss.health > 0 && !level.gameEnded &&
        !level.zhunt_travelling && !level.zhunt_stage_finished;
}

floorAt( point, ignore )
{
    contact = floorContact( point, ignore );
    if ( isDefined( contact ) ) return contact["position"];
    return undefined;
}

floorContact( point, ignore )
{
    trace = bulletTrace( point + ( 0, 0, 48 ), point - ( 0, 0, 512 ), false, ignore );
    if ( trace["fraction"] < 1 && trace["normal"][2] > 0.45 )
        return trace;
    return undefined;
}

tagPoint( name, fallback )
{
    if ( codol_hasTag( self, name ) )
    {
        point = self getTagOrigin( name );
        // The script tag query returns unscaled positions.
        if ( isDefined( self.zhunt_model_scale ) )
            point = self.origin + ( point - self.origin ) * self.zhunt_model_scale;
        return point;
    }
    return self.origin + fallback;
}

// Keep the projectile's networked parent alive for both legs, including when
// its caster dies. The caller checks the caster again before applying damage.
flight( start, apex, finish, seconds, effect )
{
    carrier = spawn( "script_model", start );
    carrier setModel( "tag_origin" );
    carrier.angles = vectorToAngles( apex - start );
    wait( 0.05 );
    playFxOnTag( effect, carrier, "tag_origin" );
    carrier moveTo( apex, seconds * 0.5, 0, seconds * 0.15 );
    wait( seconds * 0.5 );
    carrier.angles = vectorToAngles( finish - apex );
    carrier moveTo( finish, seconds * 0.5, seconds * 0.15, 0 );
    wait( seconds * 0.5 );
    stopFxOnTag( effect, carrier, "tag_origin" );
    carrier delete();
}

// Some boss FX have an authored looping lifetime of INT_MAX. A world event
// alone cannot remove them when a pool dries or its caster dies.
pulse( boss, effect, point, seconds, forward, up )
{
    if ( !isDefined( forward ) ) forward = (0,0,1);
    if ( isDefined( up ) )
        fx = spawnFx( effect, point, forward, up );
    else
        fx = spawnFx( effect, point, forward );
    codol_fxKillOnDelete( fx );
    triggerFx( fx );
    until = getTime() + int( seconds * 1000 );
    while ( getTime() < until && active( boss ) ) wait( 0.1 );
    fx delete();
}

roar()
{
    foreach ( player in level.players )
        if ( isAlive( player ) && player.sessionstate == "playing" )
            player shellShock( "radiation_high", 2.5 );
}

shortReaction()
{
    self.safeToChangeScript = true;
    self animmode( "normal" );
    self orientmode( "face enemy" );
}

finishDeath()
{
    self endon( "killanimscript" );
    self show();
    self animmode( "pos deltas" );
    self maps\mp\gametypes\_zhunt_enemies::play( self.zhunt_death );
}
