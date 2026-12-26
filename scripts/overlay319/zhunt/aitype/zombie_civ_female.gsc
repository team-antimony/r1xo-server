// Authenticated chapter addon Actor -> model binding. SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
    self maps\mp\gametypes\_zhunt_enemies::setupActor( "zhunt_zombie", "actor_zombie_civ_female", "zombie_civ_female_A_fullbody", "zombie_civ_female_a_head" );
}
precache()
{
    maps\mp\gametypes\_zhunt_enemies::precacheActor( "zombie_civ_female_A_fullbody", "zombie_civ_female_a_head" );
}
spawner()
{
    self setSpawnerTeam( "axis" );
}
