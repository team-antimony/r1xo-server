// Original ATR and animation definitions, authored scheduling. SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree( "generic_human" );
init()
{
    self.zhunt_idle = %ai_zombie_idle_01;
    self.zhunt_run = %ai_zombie_run_v1;
    self.zhunt_melee = %ai_zombie_walk_attack_v1;
    self.zhunt_death = %ai_zombie_death_v1;
    self.a = spawnStruct();
    self.a.pose = "stand";
    self.a.movement = "run";
    self.animplaybackrate = 1;
    self.moveplaybackrate = 1;
    self.pathEnemyFightDist = self.meleeattackdist;
    self.stopAnimDistSq = 1024;
    self.safeToChangeScript = true;
    if ( !self.zhunt_chapter_combat )
        return;
    self.zhunt_ch1_melee = true;
    self.zhunt_body = %body;
    if ( isDefined( self.zhunt_elite ) && self.zhunt_elite == "runner" )
        self maps\mp\gametypes\_zhunt_ch1_elites::initRunner();
    if ( self.zhunt_kind == "minion" )
    {
        self.zhunt_walk = %ai_zombie_walk_v2_t5;
        self.zhunt_run_swing = %ai_zombie_run_attack_v1;
        self.zhunt_walk_swing = %ai_zombie_walk_attack_v3;
    }
}
stop() { self maps\mp\gametypes\_zhunt_enemies::stop(); }
move() { self maps\mp\gametypes\_zhunt_enemies::move(); }
combat() { self maps\mp\gametypes\_zhunt_enemies::combat(); }
death() { self maps\mp\gametypes\_zhunt_enemies::death(); }

pain()
{
    if ( !isDefined( self.zhunt_ch1_melee ) )
    {
        self maps\mp\gametypes\_zhunt_enemies::stop();
        return;
    }
    clip = %ai_zombie_shot_arm_right;
    if ( angleClamp180( self.damageYaw ) >= 0 )
        clip = %ai_zombie_shot_arm_left;
    self maps\mp\gametypes\_zhunt_ch1_melee::reaction( clip );
}

flashed()
{
    self endon( "death" );
    self endon( "killanimscript" );
    if ( !isDefined( self.zhunt_ch1_melee ) )
    {
        self maps\mp\gametypes\_zhunt_enemies::stop();
        return;
    }
    self maps\mp\gametypes\_zhunt_ch1_melee::reaction( %ai_zombie_flash_react_01 );
    if ( isDefined( self ) ) self setFlashBanged( false );
}

turn()
{
    if ( !isDefined( self.zhunt_ch1_melee ) )
    {
        self maps\mp\gametypes\_zhunt_enemies::stop();
        return;
    }
    self orientMode( "face motion" );
    wait( 0.05 );
}

jump( begin, begin_angles, end, animscript )
{
    if ( !isDefined( self.zhunt_ch1_melee ) )
    {
        self maps\mp\gametypes\_zhunt_enemies::move();
        return;
    }
    if ( isDefined( level.zhunt_city_climb ) && animscript == "jump_up_80" )
    {
        self climbStreetWall( end, level.zhunt_city_climb );
        return;
    }
    self maps\mp\gametypes\_zhunt_ch1_melee::reaction( self.zhunt_run );
}

// The city planter links end 96 units above the street. Fit the authored
// cyborg vault's root trajectory to the two path nodes, including the rise.
climbStreetWall( end, clip )
{
    self endon( "killanimscript" );
    self endon( "death" );
    start = self.origin;
    height = end[2] - start[2];
    horizontal = ( end[0] - start[0], end[1] - start[1], 0 );
    root = getMoveDelta( clip, 0, 1 );
    self.safeToChangeScript = false;
    self animMode( "nophysics", false );
    self maps\mp\gametypes\_zhunt_ch1_melee::playClip( clip );
    duration = getAnimLength( clip ) * 1000;
    began = getTime();
    while ( getTime() - began < duration )
    {
        phase = ( getTime() - began ) / duration;
        travel = getMoveDelta( clip, 0, phase );
        self teleport( start + horizontal * ( travel[0] / root[0] ) + ( 0, 0, height * travel[2] / root[2] ) );
        wait( 0.05 );
    }
    self teleport( end );
    self animMode( "normal", false );
    self.safeToChangeScript = true;
}
