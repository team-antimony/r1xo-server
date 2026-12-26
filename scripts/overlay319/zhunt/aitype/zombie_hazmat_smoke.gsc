// Authenticated chapter addon Actor -> model binding. SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
    self maps\mp\gametypes\_zhunt_enemies::setupActor( "zhunt_zombie", "actor_zombie_hazmat_smoke", "zombie_smoke_hazmat_fullbody", "zombie_smoke_hazmat_head" );
}
precache()
{
    maps\mp\gametypes\_zhunt_enemies::precacheActor( "zombie_smoke_hazmat_fullbody", "zombie_smoke_hazmat_head" );
}
spawner()
{
    self setSpawnerTeam( "axis" );
}
