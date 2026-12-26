// Authenticated chapter addon Actor -> model binding. SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
    self maps\mp\gametypes\_zhunt_enemies::setupActor( "zhunt_zombie", "actor_zombie_civ_urban_male", "zombie_civ_urban_male_fullbody", "c_zom_der_head_4" );
}
precache()
{
    maps\mp\gametypes\_zhunt_enemies::precacheActor( "zombie_civ_urban_male_fullbody", "c_zom_der_head_4" );
}
spawner()
{
    self setSpawnerTeam( "axis" );
}
