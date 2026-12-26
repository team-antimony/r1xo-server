// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self maps\mp\gametypes\_survival::setupActor( "gs_kingpin", "fullbody_juggernaut_c" );
}

precache()
{
	maps\mp\gametypes\_survival::precacheActor( "gs_kingpin", "fullbody_juggernaut_c" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
