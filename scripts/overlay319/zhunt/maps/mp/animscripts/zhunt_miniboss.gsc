// Original ATR and animation definitions, authored scheduling. SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree( "generic_human" );
precache()
{
    level.zhunt_acid_fx = loadFx( "zombie/fx_miniboss_acid02" );
    level.zhunt_acid_spit_fx = loadFx( "zombie/fx_miniboss_acid01" );
    level.zhunt_roll_fx = loadFx( "maps/zombie_arena/fx_za_hellhound_fire_plume" );
    level.zhunt_roll_dust = loadFx( "impacts/footstep_dust_dark" );
    precacheModel( "tag_origin" );
    level.zhunt_weak_fx = loadFx( "zombie/fx_miniboss_weak" );
    level.zhunt_summon_fx = loadFx( "zombie/fx_miniboss_summon" );
    precacheShellShock( "radiation_high" );
}
init()
{
    self.zhunt_idle = %zombie_miniboss_idle;
    self.zhunt_run = %zombie_miniboss_walk;
    self.zhunt_melee = %zombie_miniboss_melee01_second;
    self.zhunt_death = %zombie_miniboss_death;
    self.a = spawnStruct();
    self.a.pose = "stand";
    self.a.movement = "run";
    self.animplaybackrate = 1;
    self.moveplaybackrate = 1;
    // The close-range entry in the HOG melee row is 60. At the shared
    // 180-unit stand-off the scheduler could wait outside its 130-unit arc.
    self.meleeattackdist = 60;
    self.pathEnemyFightDist = self.meleeattackdist;
    self.stopAnimDistSq = 1024;
    self.safeToChangeScript = true;
    self.zhunt_boss_attack = ::attack;
    self.zhunt_next_attack = getTime() + 2000;
}

// HP thresholds and skill strings use the original sequence. Scheduling and
// cooldown interpretation remain reconstruction for retail timing acceptance.
attack()
{
    if ( getTime() < self.zhunt_next_attack || level.zhunt_stage_finished )
        return false;
    victim = self maps\mp\gametypes\_zhunt_enemies::target();
    if ( !isDefined( victim ) || distanceSquared( self.origin, victim.origin ) > 1500 * 1500 )
        return false;
    skill = self maps\mp\gametypes\_zhunt_enemies::pendingSkill();
    if ( skill == "walk" || skill == "run" )
    {
        previous = self.zhunt_run;
        self.zhunt_run = %zombie_miniboss_run;
        if ( skill == "walk" )
            self.zhunt_run = %zombie_miniboss_walk;
        if ( isDefined( self.zhunt_anim ) && self.zhunt_anim == previous )
            self maps\mp\gametypes\_zhunt_enemies::pose( self.zhunt_run );
        self maps\mp\gametypes\_zhunt_enemies::advanceSkill();
        self.zhunt_next_attack = getTime() + 1000;
        return false;
    }
    if ( skill == "melee" && distance2D( self.origin, victim.origin ) > 130 )
        return false;
    self.safeToChangeScript = false;
    self animmode( "zonly_physics" );
    self orientmode( "face enemy" );
    if ( skill == "melee" )
    {
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_miniboss_melee01_first );
        self maps\mp\gametypes\_zhunt_enemies::pose( %zombie_miniboss_melee01_second );
        wait( getAnimLength( %zombie_miniboss_melee01_second ) * 0.5 );
        self maps\mp\gametypes\_zhunt_enemies::skillStrike( "melee" );
        wait( getAnimLength( %zombie_miniboss_melee01_second ) * 0.5 );
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_miniboss_melee01_third );
    }
    else if ( skill == "rollingthunder" )
    {
        self roll( victim );
    }
    else if ( skill == "acid" )
    {
        self maps\mp\gametypes\_zhunt_enemies::pose( %zombie_miniboss_attack_acid_first );
        // The authored spit cue is at frame 20 of the 24-frame preparation.
        wait( getAnimLength( %zombie_miniboss_attack_acid_first ) * (20.0 / 24) );
        self spit( victim );
        wait( getAnimLength( %zombie_miniboss_attack_acid_first ) * (4.0 / 24) );
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_miniboss_attack_acid_second );
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_miniboss_attack_acid_third );
    }
    else if ( skill == "summon" )
    {
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_miniboss_attack_summon_start );
        level thread maps\mp\animscripts\zhunt_boss_actions::pulse( self, level.zhunt_summon_fx, self.origin,
            10, anglesToForward( self.angles ) );
        maps\mp\gametypes\_zhunt_enemies::activate( "miniboss_summon" );
        summonEnd = getTime() + 10000;
        loopLength = max( 0.05, getAnimLength( %zombie_miniboss_attack_summon_loop ) );
        while ( getTime() < summonEnd && maps\mp\animscripts\zhunt_boss_actions::active( self ) )
        {
            self maps\mp\gametypes\_zhunt_enemies::pose( %zombie_miniboss_attack_summon_loop );
            wait( min( loopLength, (summonEnd - getTime()) / 1000.0 ) );
        }
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_miniboss_attack_summon_end );
    }
    else if ( skill == "weak" )
    {
        level thread maps\mp\animscripts\zhunt_boss_actions::pulse( self, level.zhunt_weak_fx, self.origin,
            getAnimLength( %zombie_miniboss_weakened_start ) + getAnimLength( %zombie_miniboss_weakened_loop ) );
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_miniboss_weakened_start );
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_miniboss_weakened_loop );
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_miniboss_weakened_end );
    }
    else if ( skill == "roar" )
    {
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_miniboss_attack_roar_start );
        self maps\mp\animscripts\zhunt_boss_actions::roar();
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_miniboss_attack_roar_loop );
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_miniboss_attack_roar_end );
    }
    self maps\mp\gametypes\_zhunt_enemies::advanceSkill();
    self.zhunt_next_attack = getTime() + 3500;
    self.safeToChangeScript = true;
    self animmode( "normal" );
    self maps\mp\gametypes\_zhunt_enemies::pose( self.zhunt_idle );
    return true;
}

spit( victim )
{
    if ( !isDefined( victim ) ) return;
    source = self maps\mp\animscripts\zhunt_boss_actions::tagPoint( "j_jaw", ( 0, 0, 85 ) );
    forward = anglesToForward( ( 0, self.angles[1], 0 ) );
    side = anglesToRight( ( 0, self.angles[1], 0 ) );
    level thread maps\mp\animscripts\zhunt_boss_actions::pulse( self, level.zhunt_acid_spit_fx, source, 0.2, forward );
    // The footage resolves several deposits; their spacing and flight time
    // are fitted to that view. Each deposit stays at its traced ground point.
    for ( i = -1; i <= 1; i++ )
    {
        contact = maps\mp\animscripts\zhunt_boss_actions::floorContact( victim.origin + side * (i * 112) - forward * (abs( i ) * 104), self );
        if ( isDefined( contact ) )
            level thread acidDrop( self, source, contact["position"], contact["normal"] );
    }
}

acidDrop( boss, source, dest, normal )
{
    apex = (source + dest) * 0.5 + ( 0, 0, 94 );
    maps\mp\animscripts\zhunt_boss_actions::flight( source, apex, dest, 0.6, level.zhunt_acid_spit_fx );
    if ( !maps\mp\animscripts\zhunt_boss_actions::active( boss ) ) return;
    // Acid02 lies in local XY. Align its up axis to the same surface
    // used for the landing, without changing the flight or exposure point.
    tangent = anglesToRight( vectorToAngles( normal ) );
    level thread maps\mp\animscripts\zhunt_boss_actions::pulse( boss, level.zhunt_acid_fx, dest, 5, tangent, normal );
    boss thread acidPool( dest );
}

acidPool( origin )
{
    self endon( "death" );
    level endon( "zhunt_stage_finished" );
    amount = int( self maps\mp\gametypes\_zhunt_enemies::skill( "acid", 13 ) );
    for ( tick = 0; tick < 10 && maps\mp\animscripts\zhunt_boss_actions::active( self ); tick++ )
    {
        foreach ( player in level.players )
        {
            if ( player.sessionstate != "playing" || !isAlive( player ) ||
                 abs( origin[2] - player.origin[2] ) > 5 || distance2D( origin, player.origin ) > 200 )
                continue;
            // Overlapping patches are one acid exposure for this half-second.
            if ( isDefined( player.zhunt_acid_due ) && player.zhunt_acid_due > getTime() ) continue;
            player.zhunt_acid_due = getTime() + 500;
            player doDamage( amount, origin, self, self, 0, "MOD_GAS", 0, "none" );
        }
        wait( 0.5 );
    }
}

roll( victim )
{
    heading = vectorToAngles( victim.origin - self.origin );
    heading = ( 0, heading[1], 0 );
    forward = anglesToForward( heading );
    right = anglesToRight( heading );
    params = strTok( self maps\mp\gametypes\_zhunt_enemies::skill( "rollingthunder", 19 ), "|" );
    shape = strTok( self maps\mp\gametypes\_zhunt_enemies::skill( "rollingthunder", 12 ), "|" );
    front = float( shape[0] );
    side = float( shape[1] );
    height = float( shape[2] );
    amount = int( self maps\mp\gametypes\_zhunt_enemies::skill( "rollingthunder", 13 ) );
    arena = rollBounds( params[4] );
    ground = maps\mp\animscripts\zhunt_boss_actions::floorAt( self.origin, self );
    if ( !isDefined( ground ) || abs( ground[2] - self.origin[2] ) > 36 ) return;
    self orientmode( "face angle", heading[1] );
    // The sweep owns each grounded move. Native zonly_physics still applies
    // the recovery clip's horizontal root delta after the last checked step.
    self animmode( "nophysics" );
    self teleport( ground + (0,0,1), heading );
    self maps\mp\gametypes\_zhunt_enemies::play( %zombie_miniboss_attack_roll_start );
    self maps\mp\gametypes\_zhunt_enemies::pose( %zombie_miniboss_attack_roll_loop );
    hit = [];
    // The 12-frame loop has no translation track. Advance it in server
    // ticks along the locked heading. A victim can be swept once per pass.
    stride = float( params[2] ) * 0.05;
    for ( travel = 0; travel < float( params[0] ) && maps\mp\animscripts\zhunt_boss_actions::active( self ); travel += stride )
    {
        start = self.origin;
        dest = start + forward * min( stride, float( params[0] ) - travel );
        if ( isDefined( arena ) && !rollInsideArena( arena, dest, 38 ) ) break;
        ground = maps\mp\animscripts\zhunt_boss_actions::floorAt( dest, self );
        if ( !isDefined( ground ) || abs( ground[2] - start[2] ) > 36 ) break;
        dest = ground + (0,0,1);
        if ( !rollPathClear( start, dest, forward, right ) ) break;
        self teleport( dest, heading );
        level thread rollFire( dest, forward );
        foreach ( player in level.players )
        {
            if ( !isAlive( player ) || player.sessionstate != "playing" ) continue;
            id = player getEntityNumber();
            if ( isDefined( hit[id] ) ) continue;
            delta = player.origin - start;
            along = vectorDot( delta, forward );
            if ( along < 0 - front || along > distance2D( start, dest ) + front ||
                 abs( vectorDot( delta, right ) ) > side || abs( delta[2] ) > height ) continue;
            if ( !bulletTracePassed( dest + (0,0,48), player.origin + (0,0,32), false, self ) ) continue;
            hit[id] = true;
            player doDamage( amount, player.origin, self, self, 0, "MOD_MELEE", 0, "none" );
        }
        wait( 0.05 );
    }
    self maps\mp\gametypes\_zhunt_enemies::play( %zombie_miniboss_attack_roll_end );
}
// Each swept point keeps emitting briefly after the HOG has passed it.
rollFire( point, forward )
{
    fire = spawnFx( level.zhunt_roll_fx, point + (0,0,8), forward, (0,0,1) );
    for ( pulse = 0; pulse < 3; pulse++ )
    {
        triggerFx( fire );
        wait( 0.45 );
    }
    playFx( level.zhunt_roll_dust, point, (0,0,1) );
    wait( 0.45 );
    fire delete();
}

rollBounds( name )
{
    volumes = getEntArray( name, "targetname" );
    if ( !volumes.size ) return undefined;
    volume = volumes[0];
    center = volume getPointInBounds( 0, 0, 0 );
    x = ( volume getPointInBounds( 1, 0, 0 ) ) - center;
    y = ( volume getPointInBounds( 0, 1, 0 ) ) - center;
    if ( lengthSquared( x ) < 1 || lengthSquared( y ) < 1 ) return undefined;
    bounds = spawnStruct();
    bounds.center = center;
    bounds.x = vectorNormalize( x );
    bounds.y = vectorNormalize( y );
    bounds.halfWidth = length( x );
    bounds.halfDepth = length( y );
    return bounds;
}

rollInsideArena( bounds, point, margin )
{
    offset = point - bounds.center;
    offset = ( offset[0], offset[1], 0 );
    return abs( vectorDot( offset, bounds.x ) ) + margin <= bounds.halfWidth &&
           abs( vectorDot( offset, bounds.y ) ) + margin <= bounds.halfDepth;
}

rollPathClear( start, dest, forward, right )
{
    // The player clip mask covers invisible map barriers missed by bullet traces.
    for ( flank = -1; flank <= 1; flank++ )
    {
        offset = (0,0,2) + right * (flank * 38);
        end = dest + offset + forward * 36;
        if ( distanceSquared( playerPhysicsTrace( start + offset, end ), end ) > 1 ||
             !bulletTracePassed( start + offset + (0,0,30), end + (0,0,30), false, self ) )
            return false;
    }
    return true;
}

stop() { self maps\mp\gametypes\_zhunt_enemies::stop(); }
move() { self maps\mp\gametypes\_zhunt_enemies::move(); }
combat() { self maps\mp\gametypes\_zhunt_enemies::combat(); }
death()
{
    self maps\mp\animscripts\zhunt_boss_actions::finishDeath();
}
pain() { self maps\mp\animscripts\zhunt_boss_actions::shortReaction(); }
flashed() { self setFlashBanged( false ); self maps\mp\animscripts\zhunt_boss_actions::shortReaction(); }
turn() { self maps\mp\animscripts\zhunt_boss_actions::shortReaction(); }
jump( begin, begin_angles, end, animscript ) { self maps\mp\animscripts\zhunt_boss_actions::shortReaction(); }
