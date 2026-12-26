// Authenticated chapter addon Actor -> model binding. SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
    self maps\mp\gametypes\_zhunt_enemies::setupActor( "zhunt_miniboss", "actor_zombie_miniboss", "c_zh_miniboss_tank_body" );
    if ( level.zhunt_ch1_monsters )
        self maps\mp\gametypes\_zhunt_parts::compose();
    // Match the HOG's full-body proportions against the farm encounter footage.
    self.zhunt_model_scale = 2.0;
    self setModelScale( self.zhunt_model_scale );
}
precache()
{
    maps\mp\gametypes\_zhunt_enemies::precacheActor( "c_zh_miniboss_tank_body" );
    maps\mp\animscripts\zhunt_miniboss::precache();
}
spawner()
{
    self setSpawnerTeam( "axis" );
}
