// Clean-room Tower Defence (td) actor binding for zombie_elitebiter.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self maps\mp\gametypes\_r1xo_td319::setupActor( "zombie_zod_male_fullbody", "c_zom_der_head_5", 300 );
}

precache()
{
	maps\mp\gametypes\_r1xo_td319::precacheActor( "zombie_zod_male_fullbody", "c_zom_der_head_5" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
