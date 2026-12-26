// Modified for r1xo-server (2026-12): guard optional survival models with codol_isModelMounted and drop MP-only killstreakTable lookup.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self maps\mp\gametypes\_survival::setupActor( "emp", "body_work_civ_male_c" );
	self attach( "head_airport_c", "", true );
}

precache()
{
	maps\mp\gametypes\_survival::precacheActor( "emp", "body_work_civ_male_c" );
	if ( codol_isModelMounted( "head_airport_c" ) )
		precacheModel( "head_airport_c" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
