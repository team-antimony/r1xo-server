// Clean-room Tower Defence (td) actor binding for zombie_goliath_zhunt.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self maps\mp\gametypes\_r1xo_td319::setupActor( "za_island_goliath_heavy_tourist", "", 650 );
}

precache()
{
	maps\mp\gametypes\_r1xo_td319::precacheActor( "za_island_goliath_heavy_tourist", "" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
