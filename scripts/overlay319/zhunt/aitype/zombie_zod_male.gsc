// Authenticated chapter addon Actor -> model binding. SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
    self maps\mp\gametypes\_zhunt_enemies::setupActor( "zhunt_zombie", "actor_zombie_zod_male", "zombie_zod_male_fullbody", "c_zom_der_head_5" );
}
precache()
{
    maps\mp\gametypes\_zhunt_enemies::precacheActor( "zombie_zod_male_fullbody", "c_zom_der_head_5" );
}
spawner()
{
    self setSpawnerTeam( "axis" );
}
