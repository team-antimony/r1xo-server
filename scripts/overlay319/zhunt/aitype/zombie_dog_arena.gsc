// Authenticated chapter addon Actor -> model binding. SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
    self maps\mp\gametypes\_zhunt_enemies::setupActor( "zhunt_dog", "actor_zombie_dog_arena", "zombie_dog_dlc" );
}
precache()
{
    maps\mp\gametypes\_zhunt_enemies::precacheActor( "zombie_dog_dlc" );
}
spawner()
{
    self setSpawnerTeam( "axis" );
}
