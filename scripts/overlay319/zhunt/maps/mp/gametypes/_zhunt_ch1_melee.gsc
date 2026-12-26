// SPDX-License-Identifier: AGPL-3.0-or-later
// Chapter one. Damage comes from the spawned stats row. The approach and contact
// envelopes are reconstruction; strike timing is read from the mounted XAnim.
chapterMap()
{
    map = getDvar( "mapname" );
    return map == "mp_deathmarch_chap1" || map == "mp_deathmarch_chap1_b";
}

validTarget( victim )
{
    if ( !isDefined( victim ) || level.gameEnded || level.zhunt_travelling || level.zhunt_stage_finished )
        return false;
    if ( isPlayer( victim ) )
        return isAlive( victim ) && victim.sessionstate == "playing";
    return isDefined( level.zhunt_defend_target ) && victim == level.zhunt_defend_target && victim.health > 0;
}

// Called after the attack's own contact/visibility test, including by elites.
dealHit( victim, amount, means, origin )
{
    if ( amount <= 0 || !validTarget( victim ) )
        return false;
    if ( isPlayer( victim ) )
    {
        flags = 0;
        if ( means == "MOD_EXPLOSIVE" && isDefined( origin ) )
            flags = level.iDFLAGS_RADIUS;
        else
            origin = victim.origin;
        victim doDamage( amount, origin, self, self, 0, means, flags, "none" );
    }
    else
    {
        victim.health = int( max( 0, victim.health - amount ) );
        victim notify( "damage", amount, self );
    }
    return true;
}

playClip( clip )
{
    if ( isDefined( self.zhunt_anim ) )
        self clearAnim( self.zhunt_anim, 0.08 );
    self.zhunt_anim = clip;
    if ( isDefined( self.zhunt_body ) )
        self setAnimKnobAllRestart( clip, self.zhunt_body, 1, 0.08, 1 );
    else
        self setAnimKnobRestart( clip, 1, 0.08, 1 );
}

locomotion( moving, victim )
{
    clip = self.zhunt_idle;
    if ( moving )
    {
        clip = self.zhunt_run;
        if ( isDefined( self.zhunt_walk ) && isDefined( victim ) &&
             distanceSquared( victim.origin, self.origin ) <= 104 * 104 )
            clip = self.zhunt_walk;
    }
    if ( !isDefined( self.zhunt_anim ) || self.zhunt_anim != clip )
        self playClip( clip );
    else if ( moving && isDefined( self.zhunt_run_group ) && clip == self.zhunt_run )
    {
        // Native loop group and leaf have distinct client clocks.
        phase = self getAnimTime( clip );
        self setAnimTime( self.zhunt_run_group, phase );
        self setAnimTime( clip, phase );
    }
}

waitingForPhase( clip, phase, deadline, startHealth )
{
    return self.health == startHealth && self.health > 0 && !level.gameEnded &&
        !level.zhunt_travelling && !level.zhunt_stage_finished &&
        getTime() < deadline && self getAnimTime( clip ) < phase;
}

turnToward( yaw, difference )
{
    self orientMode( "face angle", yaw );
    if ( !isDefined( self.zhunt_dog_turn ) )
    {
        wait( 0.05 );
        return;
    }
    self.safeToChangeScript = false;
    self animMode( "nophysics", false );
    side = 0;
    if ( difference < 0 )
        side = 1;
    if ( abs( difference ) >= 135 )
        side += 2;
    clip = self.zhunt_dog_turn[side];
    self playClip( clip );
    hp = self.health;
    deadline = getTime() + int( getAnimLength( clip ) * 1000 ) + 100;
    while ( self waitingForPhase( clip, 1, deadline, hp ) )
        wait( 0.05 );
    self.safeToChangeScript = true;
    self animMode( "normal", false );
}

inContact( victim, reach, height )
{
    if ( !validTarget( victim ) )
        return false;
    delta = victim.origin - self.origin;
    flat = ( delta[0], delta[1], 0 );
    if ( abs( delta[2] ) > height || lengthSquared( flat ) > reach * reach ||
        vectorDot( flat, anglesToForward( ( 0, self.angles[1], 0 ) ) ) < 0.50 * length( flat ) )
        return false;
    return bulletTracePassed( self.origin + ( 0, 0, height ), victim.origin + ( 0, 0, 15 ), false, self );
}

// The low bite has no dog_melee note. Test its animated jaw against a low
// player's body on each evaluated frame and consume the first contact.
lowContact( victim )
{
    if ( !self inContact( victim, 68, 38 ) )
        return false;
    jaw = self getTagOrigin( "j_jaw" );
    offset = jaw - victim.origin;
    top = 28;
    if ( victim getStance() == "crouch" )
        top = 48;
    return offset[2] >= 0 && offset[2] <= top && offset[0]*offset[0] + offset[1]*offset[1] <= 20*20;
}

combat( victim )
{
    self endon( "death" );
    self endon( "killanimscript" );
    if ( !isDefined( self.zhunt_ch1_melee ) || !validTarget( victim ) || self.health <= 0 )
        return false;
    dog = isDefined( self.zhunt_dog_turn );
    reach = 54;
    height = 45;
    approach = 82;
    if ( dog )
    {
        // The primary bite has no root translation; its jaw and chest advance
        // on the skeleton. Run right up to the target before starting it.
        reach = 62;
        height = 38;
        approach = reach;
    }
    delta = victim.origin - self.origin;
    flat = ( delta[0], delta[1], 0 );
    dist = length( flat );
    if ( dist > approach || abs( delta[2] ) > height ||
         !bulletTracePassed( self.origin + ( 0, 0, height ), victim.origin + ( 0, 0, 15 ), false, self ) )
        return false;
    yaw = self.angles[1];
    if ( dist > 1 )
        yaw = vectorToYaw( flat );
    difference = angleClamp180( yaw - self.angles[1] );
    if ( abs( difference ) > 45 )
    {
        self turnToward( yaw, difference );
        return true;
    }
    clip = self.zhunt_melee;
    low = false;
    note = "fire";
    if ( dog )
    {
        note = "dog_melee";
        low = isPlayer( victim ) && victim getStance() != "stand" && codol_hasTag( self, "j_jaw" );
        if ( low )
            clip = self.zhunt_dog_low;
    }
    else if ( isDefined( self.zhunt_run_swing ) && dist > 60 )
        clip = self.zhunt_run_swing;
    else if ( isDefined( self.zhunt_walk_swing ) && self.zhunt_attack_cycle % 2 )
        clip = self.zhunt_walk_swing;
    // Use only single-contact actions. Repeated notes can never double-hit.
    contacts = getNotetrackTimes( clip, note );
    if ( !low && contacts.size == 0 )
        return false;
    self.zhunt_attack_cycle++;
    self.safeToChangeScript = false;
    self orientMode( "face angle", yaw );
    self animMode( "zonly_physics", false );
    self playClip( clip );
    hp = self.health;
    deadline = getTime() + int( getAnimLength( clip ) * 1000 ) + 100;
    if ( dog && !low )
    {
        // The original primary bite stops following at frame 7 of 45.
        stop = getNotetrackTimes( clip, "stop_tracking" );
        if ( stop.size > 0 )
        {
            while ( self waitingForPhase( clip, stop[0], deadline, hp ) && validTarget( victim ) )
            {
                aim = victim.origin - self.origin;
                if ( aim[0]*aim[0] + aim[1]*aim[1] > 1 )
                    self orientMode( "face angle", vectorToYaw( aim ) );
                wait( 0.05 );
            }
            self orientMode( "face angle", self.angles[1] );
        }
    }
    hit = false;
    if ( low )
    {
        while ( self waitingForPhase( clip, 1, deadline, hp ) && validTarget( victim ) && !hit )
        {
            wait( 0.05 );
            if ( self.health == hp && validTarget( victim ) && self lowContact( victim ) )
                hit = self dealHit( victim, self.zhunt_attack_damage, "MOD_MELEE" );
        }
    }
    else
    {
        while ( self waitingForPhase( clip, contacts[0], deadline, hp ) )
            wait( 0.05 );
        if ( self.health == hp && self getAnimTime( clip ) >= contacts[0] && self inContact( victim, reach, height ) )
            hit = self dealHit( victim, self.zhunt_attack_damage, "MOD_MELEE" );
    }
    if ( dog && !hit && self.health == hp && !level.gameEnded && !level.zhunt_stage_finished && !level.zhunt_travelling )
    {
        // This clip carries its own forward landing delta (~140 units).
        clip = self.zhunt_dog_miss;
        self playClip( clip );
        deadline = getTime() + int( getAnimLength( clip ) * 1000 ) + 100;
    }
    while ( self waitingForPhase( clip, 1, deadline, hp ) )
        wait( 0.05 );
    self.safeToChangeScript = true;
    self animMode( "normal", false );
    return true;
}

reaction( clip )
{
    self endon( "killanimscript" );
    self endon( "death" );
    self.safeToChangeScript = true;
    self animMode( "zonly_physics", false );
    self playClip( clip );
    wait( max( 0.05, getAnimLength( clip ) ) );
    self animMode( "normal", false );
}
