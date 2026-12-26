// Authenticated chapter addon Actor -> model binding. SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
    self maps\mp\gametypes\_zhunt_enemies::setupActor( "zhunt_finalboss", "actor_zombie_finalboss", "c_zh_zombie_titan" );
}
precache()
{
    maps\mp\gametypes\_zhunt_enemies::precacheActor( "c_zh_zombie_titan" );
    maps\mp\animscripts\zhunt_finalboss::precache();
}
spawner()
{
    self setSpawnerTeam( "axis" );
}
