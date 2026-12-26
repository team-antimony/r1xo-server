// Authenticated chapter addon Actor -> model binding. SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
    self maps\mp\gametypes\_zhunt_enemies::setupActor( "zhunt_zombie", "actor_zombie_heavy02", "c_zom_heavy02_body", "c_zom_heavy02_head" );
}
precache()
{
    maps\mp\gametypes\_zhunt_enemies::precacheActor( "c_zom_heavy02_body", "c_zom_heavy02_head" );
}
spawner()
{
    self setSpawnerTeam( "axis" );
}
