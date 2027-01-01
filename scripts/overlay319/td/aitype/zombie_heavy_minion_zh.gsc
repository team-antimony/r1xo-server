// Clean-room Tower Defence (td) actor binding for zombie_heavy_minion_zh.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self maps\mp\gametypes\_r1xo_td319::setupActor( "c_zom_heavy02_body", "c_zom_heavy02_head", 260 );
}

precache()
{
	maps\mp\gametypes\_r1xo_td319::precacheActor( "c_zom_heavy02_body", "c_zom_heavy02_head" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
