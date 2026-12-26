// Modified for r1xo-server (2026-12): guard optional survival models with codol_isModelMounted and drop MP-only killstreakTable lookup.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self maps\mp\gametypes\_survival::setupActor( "scrambler", "body_work_civ_male_b" );
	self attach( "head_airport_b", "", true );
}

precache()
{
	maps\mp\gametypes\_survival::precacheActor( "scrambler", "body_work_civ_male_b" );
	if ( codol_isModelMounted( "head_airport_b" ) )
		precacheModel( "head_airport_b" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
