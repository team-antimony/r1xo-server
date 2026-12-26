// Authenticated chapter addon Actor -> model binding. SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
    self maps\mp\gametypes\_zhunt_enemies::setupActor( "zhunt_zombie", "actor_zombie_goliath_coliseum", "c_zom_goliath_melee" );
}
precache()
{
    maps\mp\gametypes\_zhunt_enemies::precacheActor( "c_zom_goliath_melee" );
}
spawner()
{
    self setSpawnerTeam( "axis" );
}
