// Clean-room Tower Defence (td) actor binding for zombie_hazmat_smoke.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self maps\mp\gametypes\_r1xo_td319::setupActor( "zombie_smoke_hazmat_fullbody", "zombie_smoke_hazmat_head", 380 );
}

precache()
{
	maps\mp\gametypes\_r1xo_td319::precacheActor( "zombie_smoke_hazmat_fullbody", "zombie_smoke_hazmat_head" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
