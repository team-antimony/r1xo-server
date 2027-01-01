// Clean-room Tower Defence (td) actor binding for zombie_flaming_sprinter.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self maps\mp\gametypes\_r1xo_td319::setupActor( "c_zom_sprinter_body", "c_zom_sprinter_head", 210 );
}

precache()
{
	maps\mp\gametypes\_r1xo_td319::precacheActor( "c_zom_sprinter_body", "c_zom_sprinter_head" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
