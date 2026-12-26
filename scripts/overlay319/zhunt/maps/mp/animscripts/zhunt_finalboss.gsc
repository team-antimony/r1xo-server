// Original ATR and animation definitions, authored scheduling. SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree( "generic_human" );
precache()
{
    level.zhunt_stomp_fx = loadFx( "zombie/fx_finalboss_attack_stomp" );
    level.zhunt_titan_swipe_left = loadFx( "zombie/fx_finalboss_melee01" );
    level.zhunt_titan_swipe_right = loadFx( "zombie/fx_finalboss_melee02" );
    level.zhunt_titan_slam = loadFx( "zombie/fx_finalboss_melee03" );
    level.zhunt_titan_combo_step = loadFx( "zombie/fx_finalboss_meleecombo01" );
    level.zhunt_titan_combo_kick = loadFx( "zombie/fx_finalboss_meleecombo03" );
    level.zhunt_titan_breath = loadFx( "zombie/fx_finalboss" );
    level.zhunt_missile_launch = loadFx( "zombie/fx_finalboss_attack_missile01" );
    level.zhunt_missile_land = loadFx( "zombie/fx_finalboss_attack_missile02" );
    precacheModel( "projectile_rpg7" );
    precacheModel( "tag_origin" );
    level.zhunt_guided_trail = loadFx( "zombie/fx_finalboss_attack_rpg" );
    level.zhunt_guided_blast = loadFx( "zombie/fx_finalboss_attack_bomb2" );
    level.zhunt_guided_intercept = loadFx( "impacts/expround_spark_medium_crackle" );
    level.zhunt_portal_out = loadFx( "zombie/fx_boss_portal_close" );
    level.zhunt_portal_in = loadFx( "zombie/fx_boss_portal_open" );
    level.zhunt_portal_target = loadFx( "zombie/fx_boss_portal_target" );
    precacheShellShock( "radiation_high" );
    level.zhunt_final_summon_fx = loadFx( "zombie/fx_finalboss_summon" );
}
init()
{
    self.zhunt_idle = %zombie_finalboss_idle;
    self.zhunt_run = %zombie_finalboss_walk;
    self.zhunt_melee = %zombie_finalboss_melee01_second;
    self.zhunt_death = %zombie_finalboss_death;
    self.a = spawnStruct();
    self.a.pose = "stand";
    self.a.movement = "run";
    self.animplaybackrate = 1;
    self.moveplaybackrate = 1;
    self.meleeattackdist = 100;
    self.pathEnemyFightDist = self.meleeattackdist;
    self.stopAnimDistSq = 1024;
    self.safeToChangeScript = true;
    self.zhunt_boss_attack = ::attack;
    self.zhunt_at_firing_post = false;
    self.zhunt_shot_target = 0;
    self.zhunt_titan_right = [];
    self.zhunt_next_attack = getTime() + 2000;
}

attack()
{
    if ( self.zhunt_at_firing_post )
        self animmode( "zonly_physics" );
    if ( getTime() < self.zhunt_next_attack || level.zhunt_stage_finished )
        return false;
    victim = self maps\mp\gametypes\_zhunt_enemies::target();
    if ( !isDefined( victim ) || distanceSquared( self.origin, victim.origin ) > 3000 * 3000 )
        return false;
    skill = self maps\mp\gametypes\_zhunt_enemies::pendingSkill();
    // An HP group can change in the middle of a bombardment chain.
    if ( self.zhunt_at_firing_post && skill != "firingmortar" && skill != "laserguidedmissile" &&
         skill != "teleport" && skill != "teleportnode" )
    {
        self.safeToChangeScript = false;
        self warp( "teleport", victim );
        self.safeToChangeScript = true;
    }
    range = distance2D( self.origin, victim.origin );
    if ( ( skill == "melee1" && range > 300 ) || ( skill == "melee2" && range > 200 ) ||
         ( skill == "meleecombo" && range > 270 ) )
        return false;
    self.safeToChangeScript = false;
    self animmode( "zonly_physics" );
    self orientmode( "face enemy" );
    if ( skill == "melee1" || skill == "melee2" )
    {
        self melee( skill );
    }
    else if ( skill == "warstomp" )
    {
        if ( self alternateSide( skill ) )
            self stomp( %zombie_finalboss_attack_stomp_right_first, %zombie_finalboss_attack_stomp_right_second,
                %zombie_finalboss_attack_stomp_right_third, "tag_foot_rt" );
        else
            self stomp( %zombie_finalboss_attack_stomp_left_first, %zombie_finalboss_attack_stomp_left_second,
                %zombie_finalboss_attack_stomp_left_third, "tag_foot_lt" );
    }
    else if ( skill == "firingmortar" )
    {
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_finalboss_attack_missile_start );
        self maps\mp\gametypes\_zhunt_enemies::pose( %zombie_finalboss_attack_missile_loop );
        self mortar();
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_finalboss_attack_missile_end );
    }
    else if ( skill == "laserguidedmissile" )
    {
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_finalboss_attack_gun_start );
        self guided();
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_finalboss_attack_gun_end );
    }
    else if ( skill == "summon" )
    {
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_finalboss_attack_summon_start );
        level thread portalField( self, level.zhunt_final_summon_fx, self.origin, self facing(),
            getAnimLength( %zombie_finalboss_attack_summon_loop ) );
        maps\mp\gametypes\_zhunt_enemies::activate( "finalboss_summon" );
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_finalboss_attack_summon_loop );
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_finalboss_attack_summon_end );
    }
    else if ( skill == "teleport" || skill == "teleportnode" )
    {
        self warp( skill, victim );
    }
    else if ( skill == "meleecombo" )
    {
        self animmode( "pos deltas" );
        self comboHit( "meleecombo_1", %zombie_finalboss_meleecombo_first_prep, %zombie_finalboss_meleecombo_first_cast,
            "sndnt#zh_bigboss_stomp", "tag_foot_rt", level.zhunt_titan_combo_step );
        self comboHit( "meleecombo_2", %zombie_finalboss_meleecombo_second_prep, %zombie_finalboss_meleecombo_second_cast,
            "sndnt#zh_bigboss_stomp", "tag_foot_lt", level.zhunt_titan_combo_step );
        self comboHit( "meleecombo_3", %zombie_finalboss_meleecombo_third_prep, %zombie_finalboss_meleecombo_third_cast,
            "sndnt#zh_bigboss_kickgrnd", "tag_foot_rt", level.zhunt_titan_combo_kick );
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_finalboss_meleecombo_third_end );
    }
    else if ( skill == "roar" )
    {
        clip = %zombie_finalboss_attack_roar_start;
        self maps\mp\gametypes\_zhunt_enemies::pose( clip );
        call = getNotetrackTimes( clip, "sndnt#zh_bigboss_vox_roar" )[0] * getAnimLength( clip );
        wait( call );
        mouth = self maps\mp\animscripts\zhunt_boss_actions::tagPoint( "tag_mouth", (0,0,300) );
        level thread display( level.zhunt_titan_breath, mouth, self facing(), (0,0,1) );
        self maps\mp\animscripts\zhunt_boss_actions::roar();
        wait( getAnimLength( clip ) - call );
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_finalboss_attack_roar_loop );
        self maps\mp\gametypes\_zhunt_enemies::play( %zombie_finalboss_attack_roar_end );
    }
    self maps\mp\gametypes\_zhunt_enemies::advanceSkill();
    self.zhunt_next_attack = getTime() + 3500;
    if ( self.zhunt_at_firing_post ) self.zhunt_next_attack = getTime() + 350;
    self.safeToChangeScript = true;
    if ( self.zhunt_at_firing_post ) self animmode( "zonly_physics" );
    else self animmode( "normal" );
    self maps\mp\gametypes\_zhunt_enemies::pose( self.zhunt_idle );
    return true;
}
facing()
{
    return anglesToForward( (0,self.angles[1],0) );
}

// Finite retail emitters run their complete authored life, including children
// emitted on contact/death. Keep the trigger in snapshots across multiple frames.
display( effect, point, forward, up )
{
    fx = spawnFx( effect, point, forward, up );
    triggerFx( fx );
    wait( 3 );
    fx delete();
}

portalField( boss, effect, point, forward, seconds )
{
    field = spawnFx( effect, point, forward, (0,0,1) );
    codol_fxKillOnDelete( field );
    triggerFx( field );
    endTime = getTime() + int( 1000 * seconds );
    while ( getTime() < endTime && maps\mp\animscripts\zhunt_boss_actions::active( boss ) )
        wait( 0.05 );
    field delete();
}

alternateSide( skill )
{
    right = isDefined( self.zhunt_titan_right[skill] ) && self.zhunt_titan_right[skill];
    self.zhunt_titan_right[skill] = !right;
    return right;
}

groundContact( tag )
{
    point = self maps\mp\animscripts\zhunt_boss_actions::tagPoint( tag, (0,0,0) );
    ground = maps\mp\animscripts\zhunt_boss_actions::floorAt( point, self );
    if ( isDefined( ground ) ) return ground + (0,0,2);
    return point;
}

melee( skill )
{
    right = self alternateSide( skill );
    if ( skill == "melee1" )
    {
        prep = %zombie_finalboss_melee01_first;
        swing = %zombie_finalboss_melee01_second;
        recover = %zombie_finalboss_melee01_third;
        effect = level.zhunt_titan_swipe_left;
        if ( right )
        {
            prep = %zombie_finalboss_melee02_first;
            swing = %zombie_finalboss_melee02_second;
            recover = %zombie_finalboss_melee02_third;
            effect = level.zhunt_titan_swipe_right;
        }
        self maps\mp\gametypes\_zhunt_enemies::play( prep );
        self maps\mp\gametypes\_zhunt_enemies::pose( swing );
        // The swipe draws its arc 170-185 units above the root, 300 ms into the cast.
        level thread display( effect, self.origin, self facing(), (0,0,1) );
        wait( 0.3 );
        self maps\mp\gametypes\_zhunt_enemies::skillStrike( skill );
        wait( getAnimLength( swing ) - 0.3 );
    }
    else
    {
        prep = %zombie_finalboss_melee03_first;
        swing = %zombie_finalboss_melee03_second;
        recover = %zombie_finalboss_melee03_third;
        hand = "tag_fx_palm_le";
        if ( right )
        {
            prep = %zombie_finalboss_melee04_first;
            swing = %zombie_finalboss_melee04_second;
            recover = %zombie_finalboss_melee04_third;
            hand = "tag_fx_palm_ri";
        }
        self maps\mp\gametypes\_zhunt_enemies::play( prep );
        self maps\mp\gametypes\_zhunt_enemies::pose( swing );
        hit = getNotetrackTimes( swing, "sndnt#zh_bigboss_stomp" )[0] * getAnimLength( swing );
        wait( hit );
        impact = self groundContact( hand );
        level thread display( level.zhunt_titan_slam, impact, self facing(), (0,0,1) );
        self maps\mp\gametypes\_zhunt_enemies::skillStrike( skill, impact );
        wait( getAnimLength( swing ) - hit );
    }
    self maps\mp\gametypes\_zhunt_enemies::play( recover );
}

stomp( prep, cast, recover, foot )
{
    self maps\mp\gametypes\_zhunt_enemies::play( prep );
    self maps\mp\gametypes\_zhunt_enemies::pose( cast );
    strike = getNotetrackTimes( cast, "sndnt#zh_bigboss_stomp_huge" )[0] * getAnimLength( cast );
    wait( strike );
    impact = self groundContact( foot );
    // The ground ring and cracks are authored across the emitter's Y/Z plane.
    level thread display( level.zhunt_stomp_fx, impact, (0,0,1), self facing() );
    self maps\mp\gametypes\_zhunt_enemies::skillStrike( "warstomp", impact );
    wait( getAnimLength( cast ) - strike );
    self maps\mp\gametypes\_zhunt_enemies::play( recover );
}

comboHit( skill, prep, cast, track, foot, effect )
{
    self maps\mp\gametypes\_zhunt_enemies::play( prep );
    self maps\mp\gametypes\_zhunt_enemies::pose( cast );
    hit = getNotetrackTimes( cast, track )[0] * getAnimLength( cast );
    wait( hit );
    impact = self groundContact( foot );
    if ( effect == level.zhunt_titan_combo_step )
        level thread display( effect, impact, (0,0,1), self facing() );
    else
        level thread display( effect, impact, self facing(), (0,0,1) );
    self maps\mp\gametypes\_zhunt_enemies::skillStrike( skill, impact );
    wait( getAnimLength( cast ) - hit );
}

shotTarget()
{
    players = [];
    foreach ( player in level.players )
        if ( isAlive( player ) && player.sessionstate == "playing" )
            players[players.size] = player;
    if ( !players.size ) return undefined;
    target = players[self.zhunt_shot_target % players.size];
    self.zhunt_shot_target++;
    return target;
}

mortar()
{
    volumes = maps\mp\gametypes\_zhunt_enemies::points( "boss_teleport" );
    if ( !volumes.size ) return;
    arena = volumes[0];
    params = strTok( self maps\mp\gametypes\_zhunt_enemies::skill( "firingmortar", 20 ), "|" );
    tags = strTok( params[4], ";" );
    damage = int( self maps\mp\gametypes\_zhunt_enemies::skill( "firingmortar", 13 ) );
    for ( i = 0; i < tags.size; i++ )
    {
        dest = self mortarGround( arena, i );
        if ( isDefined( dest ) )
        {
            source = self maps\mp\animscripts\zhunt_boss_actions::tagPoint( tags[i], (0,0,140) );
            self playSound( "zh_bigboss_mortarfire" );
            level thread display( level.zhunt_missile_launch, source, (0,0,1), self facing() );
            level thread incoming( self, dest, float(params[3]), float(params[0]), damage );
        }
        wait( float(params[1]) );
    }
}

mortarGround( arena, shot )
{
    // Spread the six shells across the plaza, independently of player positions.
    // Retry within a section when a sample does not land on the ground.
    column = shot % 3;
    row = int( shot / 3 );
    for ( attempt = 0; attempt < 6; attempt++ )
    {
        x = -0.9 + 0.6 * column + randomFloat( 0.6 );
        y = -0.9 + 0.9 * row + randomFloat( 0.9 );
        point = arena getPointInBounds( x, y, 0 );
        dest = maps\mp\animscripts\zhunt_boss_actions::floorAt( point, self );
        if ( isDefined( dest ) ) return dest;
    }
    return undefined;
}

guided()
{
    subs = strTok( self maps\mp\gametypes\_zhunt_enemies::skill( "laserguidedmissile", 2 ), "|" );
    for ( i = 0; i < subs.size; i++ )
    {
        target = self shotTarget();
        if ( !isDefined( target ) ) return;
        child = subs[i];
        clip = %zombie_finalboss_attack_gun_fire01;
        if ( i % 2 ) clip = %zombie_finalboss_attack_gun_fire02;
        self maps\mp\gametypes\_zhunt_enemies::pose( clip );
        params = strTok( self maps\mp\gametypes\_zhunt_enemies::skill( child, 20 ), "|" );
        source = self maps\mp\animscripts\zhunt_boss_actions::tagPoint( "cannon_vfx_01", (0,0,150) );
        level thread guidedFlight( self, source, target, float(params[0]), self.zhunt_attack_damage );
        wait( 0.85 );
    }
}

// Retail 43:58-44:05: arm-cannon missiles fly slowly and directly toward the
// player, tracking their movement, and detonate in mid-air when shot.
guidedFlight( boss, source, target, radius, damage )
{
    if ( !maps\mp\animscripts\zhunt_boss_actions::active( boss ) || !isDefined( target ) ) return;
    missile = spawn( "script_model", source );
    missile setModel( "projectile_rpg7" );
    missile notSolid();
    hitbox = spawn( "trigger_radius", source - (0,0,24), 8, 28, 48 );
    hitbox enableLinkTo();
    hitbox linkTo( missile, "tag_origin", (0,0,-24), (0,0,0) );
    hitbox setContents( 8192 ); // clipshot
    hitbox setCanDamage( true );
    hitbox.health = 100000;
    hitbox.zhunt_missile = missile;
    hitbox codol_setDamageCallback( ::guidedHit );
    missile.zhunt_intercepted = false;
    aim = target.origin + (0,0,44);
    dir = vectorNormalize( aim - source );
    missile.angles = vectorToAngles( dir );
    // Keep the engine plume on an independent, networked tail carrier. The
    // original RPG effect contains its flame and continuous smoke elements.
    trail = spawn( "script_model", source );
    trail setModel( "tag_origin" );
    trail linkTo( missile, "tag_fx", (0,0,0), (0,0,0) );
    wait( 0.05 );
    playFxOnTag( level.zhunt_guided_trail, trail, "tag_origin" );
    speed = 360.0;
    tick = 0.05;
    step = speed * tick;
    deadline = getTime() + 12000;
    hit = false;
    impact = undefined;
    while ( !missile.zhunt_intercepted && maps\mp\animscripts\zhunt_boss_actions::active( boss ) && getTime() < deadline )
    {
        if ( isDefined( target ) && isAlive( target ) && target.sessionstate == "playing" )
        {
            aim = target.origin + (0,0,44);
            if ( distanceSquared( missile.origin, aim ) <= 48 * 48 )
            {
                impact = aim;
                hit = true;
                break;
            }
            dir = vectorNormalize( aim - missile.origin );
            missile.angles = vectorToAngles( dir );
        }
        if ( maps\mp\gametypes\_zhunt_devices::intercept( missile, hitbox ) )
        {
            missile.zhunt_intercepted = true;
            break;
        }
        next = missile.origin + dir * step;
        if ( isDefined( target ) && isAlive( target ) && target.sessionstate == "playing" &&
             distanceSquared( next, aim ) <= 48 * 48 )
        {
            impact = aim;
            hit = true;
            break;
        }
        trace = bulletTrace( missile.origin, next, false, hitbox );
        if ( trace["fraction"] < 1 && ( !isDefined( trace["entity"] ) || !isDefined( trace["entity"].zhunt_missile ) ) )
        {
            impact = trace["position"] - dir * 8;
            hit = true;
            break;
        }
        missile moveTo( next, tick );
        wait( tick );
    }
    point = missile.origin;
    if ( hit && !missile.zhunt_intercepted && isDefined( impact ) )
        point = impact;
    intercepted = missile.zhunt_intercepted;
    if ( intercepted && isDefined( missile.zhunt_interceptor ) )
    {
        payer = maps\mp\gametypes\_zhunt_enemies::combatWallet( missile.zhunt_interceptor );
        if ( isDefined( payer ) )
            payer maps\mp\gametypes\_zhunt_player::credit( 100, "missile_intercept" );
    }
    hitbox delete();
    stopFxOnTag( level.zhunt_guided_trail, trail, "tag_origin" );
    trail delete();
    missile delete();
    if ( !maps\mp\animscripts\zhunt_boss_actions::active( boss ) ) return;
    if ( intercepted )
    {
        // A mid-air interception leaves a flash and sparks in the trail.
        level thread display( level.zhunt_guided_intercept, point, (0,0,1), (1,0,0) );
        sound = spawn( "script_origin", point );
        sound playSound( "zh_bigboss_mortar_exp" );
        wait( 1.5 );
        sound delete();
        return;
    }
    level thread display( level.zhunt_guided_blast, point, (0,0,1), (1,0,0) );
    if ( hit )
        groundBlast( boss, point, radius, damage );
}

guidedHit( amount, attacker, direction, point, mod, model, tag, part, flags, weapon )
{
    if ( amount > 0 && isDefined( attacker ) && isPlayer( attacker ) )
    {
        self.zhunt_missile.zhunt_intercepted = true;
        self.zhunt_missile.zhunt_interceptor = attacker;
    }
}

incoming( boss, dest, seconds, radius, damage )
{
    // missile02 mounts its warning sprites at world Z -797. Its falling
    // particle starts at 800 ms and travels down the emitter's forward axis.
    // Its emission and death children already own the RPG trail and explosion.
    flight = 0.8 + 800.0 / 1500.0;
    if ( seconds > flight ) wait( seconds - flight );
    if ( !maps\mp\animscripts\zhunt_boss_actions::active( boss ) ) return;
    level thread display( level.zhunt_missile_land, dest + (0,0,800), (0,0,1), (1,0,0) );
    sound = spawn( "script_origin", dest );
    sound playSound( "zh_bigboss_redring_warn" );
    wait( flight );
    if ( !maps\mp\animscripts\zhunt_boss_actions::active( boss ) )
    {
        sound delete();
        return;
    }
    groundBlast( boss, dest, radius, damage, sound );
}

groundBlast( boss, dest, radius, damage, sound )
{
    if ( !isDefined( sound ) ) sound = spawn( "script_origin", dest );
    sound playSound( "zh_bigboss_mortar_exp" );
    foreach ( player in level.players )
    {
        if ( !isAlive( player ) || player.sessionstate != "playing" ||
             distanceSquared( dest, player.origin ) > radius * radius ) continue;
        if ( !bulletTracePassed( dest + (0,0,16), player.origin + (0,0,35), false, boss ) ) continue;
        player doDamage( damage, dest, boss, boss, 0, "MOD_EXPLOSIVE", 0, "none" );
    }
    wait( 2 );
    sound delete();
}

warp( skill, victim )
{
    out = skill == "teleportnode";
    name = "boss_teleport";
    if ( out ) name = "boss_teleport_out";
    points = maps\mp\gametypes\_zhunt_enemies::points( name );
    if ( !points.size ) return;
    point = points[0];
    dest = undefined;
    if ( !out )
    {
        // boss_teleport is an info_volume; boss_teleport_out is a single
        // script_origin. Sample the arena volume toward the current target.
        lo = point getPointInBounds( -0.85, -0.85, 0 );
        hi = point getPointInBounds( 0.85, 0.85, 0 );
        if ( distance2D( lo, hi ) > 1 )
        {
            near = victim.origin + anglesToForward( (0,randomFloat(360),0) ) * 140;
            near = (max(lo[0],min(hi[0],near[0])), max(lo[1],min(hi[1],near[1])), victim.origin[2]);
            dest = maps\mp\animscripts\zhunt_boss_actions::floorAt( near, self );
        }
    }
    if ( !isDefined( dest ) ) dest = maps\mp\animscripts\zhunt_boss_actions::floorAt( point.origin, self );
    if ( !isDefined( dest ) ) return;
    self animmode( "zonly_physics" );
    oldCenter = self.origin + (0,0,300);
    outTime = getAnimLength( %zombie_finalboss_teleport_out );
    forward = self facing();
    level thread portalField( self, level.zhunt_portal_target, oldCenter, forward, outTime );
    self maps\mp\gametypes\_zhunt_enemies::pose( %zombie_finalboss_teleport_out );
    wait( outTime - 1.15 );
    level thread display( level.zhunt_portal_out, oldCenter, forward, (0,0,1) );
    wait( 1.15 );
    self hide();
    dest += (0,0,2);
    yaw = self.angles;
    if ( isDefined( victim ) ) yaw = vectorToAngles( victim.origin - dest );
    self teleport( dest, (0,yaw[1],0) );
    // The portal's light is authored 300 units below its center, at the feet.
    center = dest + (0,0,300);
    forward = anglesToForward( (0,yaw[1],0) );
    enter = getAnimLength( %zombie_finalboss_teleport_in );
    level thread portalField( self, level.zhunt_portal_target, center, forward, 1 + enter );
    level thread display( level.zhunt_portal_in, center, forward, (0,0,1) );
    wait( 1 );
    self show();
    self maps\mp\gametypes\_zhunt_enemies::play( %zombie_finalboss_teleport_in );
    self.zhunt_at_firing_post = out;
}

stop() { self maps\mp\gametypes\_zhunt_enemies::stop(); }
move() { self maps\mp\gametypes\_zhunt_enemies::move(); }
combat() { self maps\mp\gametypes\_zhunt_enemies::combat(); }
death() { self maps\mp\animscripts\zhunt_boss_actions::finishDeath(); }
// Retail 40:52 and 42:33: the first support rocket a salvo lands outside an
// attack holds the Titan in place through its weakened clips. Later rockets
// of the same salvo still damage without restarting the reaction.
pain()
{
    if ( !isDefined( self.zhunt_support_hit ) || getTime() - self.zhunt_support_hit > 1000 ||
         !isDefined( self.zhunt_support_wave ) ||
         ( isDefined( self.zhunt_support_staggered ) && self.zhunt_support_staggered == self.zhunt_support_wave ) )
    {
        self maps\mp\animscripts\zhunt_boss_actions::shortReaction();
        return;
    }
    self endon( "killanimscript" );
    self endon( "death" );
    self.zhunt_support_staggered = self.zhunt_support_wave;
    self.safeToChangeScript = false;
    self animmode( "zonly_physics" );
    self orientmode( "face current" );
    self maps\mp\gametypes\_zhunt_enemies::play( %zombie_finalboss_weakened_start );
    self maps\mp\gametypes\_zhunt_enemies::play( %zombie_finalboss_weakened_loop );
    self maps\mp\gametypes\_zhunt_enemies::play( %zombie_finalboss_weakened_end );
    self.safeToChangeScript = true;
    if ( self.zhunt_at_firing_post ) self animmode( "zonly_physics" );
    else self animmode( "normal" );
    self orientmode( "face enemy" );
    self maps\mp\gametypes\_zhunt_enemies::pose( self.zhunt_idle );
}
flashed() { self setFlashBanged( false ); self maps\mp\animscripts\zhunt_boss_actions::shortReaction(); }
turn() { self maps\mp\animscripts\zhunt_boss_actions::shortReaction(); }
jump( begin, begin_angles, end, animscript ) { self maps\mp\animscripts\zhunt_boss_actions::shortReaction(); }
