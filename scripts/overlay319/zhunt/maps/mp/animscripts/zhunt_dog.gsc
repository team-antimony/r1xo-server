// Original ATR and animation definitions, authored scheduling. SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree( "zombie_dog" );
init()
{
    self.zhunt_idle = %zombie_dog_idle;
    self.zhunt_run = %zombie_dog_run;
    self.zhunt_melee = %zombie_dog_run_attack;
    self.zhunt_death = %zombie_dog_death_front;
    self.a = spawnStruct();
    self.a.pose = "stand";
    self.a.movement = "run";
    self.animplaybackrate = 1;
    self.moveplaybackrate = 1;
    self.pathEnemyFightDist = self.meleeattackdist;
    self.stopAnimDistSq = 1024;
    self.safeToChangeScript = true;
    if ( !maps\mp\gametypes\_zhunt_ch1_melee::chapterMap() )
        return;
    self.zhunt_ch1_melee = true;
    // Native attack admission adds 15 units to this code-goal distance.
    // Keep even its outer edge inside the bite's 62-unit contact envelope.
    self.meleeattackdist = 46;
    self.pathEnemyFightDist = self.meleeattackdist;
    self.zhunt_run_group = %zombie_dog_run_knob;
    self.zhunt_dog_turn = [];
    self.zhunt_dog_turn[0] = %zombie_dog_turn_90_left;
    self.zhunt_dog_turn[1] = %zombie_dog_turn_90_right;
    self.zhunt_dog_turn[2] = %zombie_dog_turn_180_left;
    self.zhunt_dog_turn[3] = %zombie_dog_turn_180_right;
    self.zhunt_dog_low = %zombie_dog_run_attack_low;
    self.zhunt_dog_miss = %zombie_dog_run_attack_miss;
}
stop() { self maps\mp\gametypes\_zhunt_enemies::stop(); }
move() { self maps\mp\gametypes\_zhunt_enemies::move(); }
combat() { self maps\mp\gametypes\_zhunt_enemies::combat(); }
hitSide()
{
    yaw = angleClamp180( self.damageYaw );
    if ( abs( yaw ) >= 135 )
        return "back";
    if ( yaw >= 45 )
        return "left";
    if ( yaw <= -45 )
        return "right";
    return "front";
}

death()
{
    if ( isDefined( self.zhunt_ch1_melee ) )
    {
        switch ( self hitSide() )
        {
        case "left": self.zhunt_death = %zombie_dog_death_hit_left; break;
        case "right": self.zhunt_death = %zombie_dog_death_hit_right; break;
        case "back": self.zhunt_death = %zombie_dog_death_hit_back; break;
        }
    }
    self maps\mp\gametypes\_zhunt_enemies::death();
}

pain()
{
    if ( !isDefined( self.zhunt_ch1_melee ) )
    {
        self maps\mp\gametypes\_zhunt_enemies::stop();
        return;
    }
    clip = %zombie_dog_pain_hit_front;
    switch ( self hitSide() )
    {
    case "left": clip = %zombie_dog_pain_hit_left; break;
    case "right": clip = %zombie_dog_pain_hit_right; break;
    case "back": clip = %zombie_dog_pain_hit_back; break;
    }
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
    self maps\mp\gametypes\_zhunt_ch1_melee::reaction( %zombie_dog_pain_hit_front );
    if ( isDefined( self ) ) self setFlashBanged( false );
}

turn()
{
    if ( !isDefined( self.zhunt_ch1_melee ) )
    {
        self maps\mp\gametypes\_zhunt_enemies::stop();
        return;
    }
    delta = self getDeltaTurnYaw();
    self maps\mp\gametypes\_zhunt_ch1_melee::turnToward( self.angles[1] + delta, delta );
}

jump( begin, begin_angles, end, animscript )
{
    if ( !isDefined( self.zhunt_ch1_melee ) )
    {
        self maps\mp\gametypes\_zhunt_enemies::move();
        return;
    }
    self maps\mp\gametypes\_zhunt_ch1_melee::reaction( %zombie_dog_run_jump_30 );
}
