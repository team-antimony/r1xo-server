// Authenticated chapter addon Actor -> model binding. SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
    self maps\mp\gametypes\_zhunt_enemies::setupActor( "zhunt_zombie", "actor_zombie_human_worker", "c_zom_human_worker_body", "c_zom_human_worker_head" );
}
precache()
{
    maps\mp\gametypes\_zhunt_enemies::precacheActor( "c_zom_human_worker_body", "c_zom_human_worker_head" );
}
spawner()
{
    self setSpawnerTeam( "axis" );
}
