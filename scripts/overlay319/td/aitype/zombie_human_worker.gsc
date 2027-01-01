// Clean-room Tower Defence (td) actor binding for zombie_human_worker.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self maps\mp\gametypes\_r1xo_td319::setupActor( "c_zom_human_worker_body", "c_zom_human_worker_head", 180 );
}

precache()
{
	maps\mp\gametypes\_r1xo_td319::precacheActor( "c_zom_human_worker_body", "c_zom_human_worker_head" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
