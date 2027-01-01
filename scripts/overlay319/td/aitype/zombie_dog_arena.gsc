// Clean-room Tower Defence (td) actor binding for zombie_dog_arena.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self maps\mp\gametypes\_r1xo_td319::setupActor( "zombie_dog_dlc", "", 150 );
}

precache()
{
	maps\mp\gametypes\_r1xo_td319::precacheActor( "zombie_dog_dlc", "" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
