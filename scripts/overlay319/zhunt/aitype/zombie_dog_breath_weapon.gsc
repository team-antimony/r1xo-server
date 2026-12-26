// Authenticated chapter addon Actor -> model binding. SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
    self maps\mp\gametypes\_zhunt_enemies::setupActor( "zhunt_dog", "actor_zombie_dog_breath_weapon", "zm_cham_breath_weapon_dog" );
}
precache()
{
    maps\mp\gametypes\_zhunt_enemies::precacheActor( "zm_cham_breath_weapon_dog" );
}
spawner()
{
    self setSpawnerTeam( "axis" );
}
