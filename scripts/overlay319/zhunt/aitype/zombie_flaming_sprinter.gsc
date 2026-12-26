// Authenticated chapter addon Actor -> model binding. SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
    self.zhunt_elite = "runner";
    self maps\mp\gametypes\_zhunt_enemies::setupActor( "zhunt_zombie", "actor_zombie_flaming_sprinter", "c_zom_sprinter_body", "c_zom_sprinter_head" );
}
precache()
{
    maps\mp\gametypes\_zhunt_enemies::precacheActor( "c_zom_sprinter_body", "c_zom_sprinter_head" );
    maps\mp\gametypes\_zhunt_ch1_elites::precacheRunner();
}
spawner()
{
    self setSpawnerTeam( "axis" );
}
