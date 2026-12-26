// Modified for r1xo-server (2026-12): guard optional survival models with codol_isModelMounted and drop MP-only killstreakTable lookup.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self maps\mp\gametypes\_survival::setupActor( "gs_coindropper", "body_work_civ_male_a" );
	self attach( "head_airport_a", "", true );
}

precache()
{
	maps\mp\gametypes\_survival::precacheActor( "gs_coindropper", "body_work_civ_male_a" );
	if ( codol_isModelMounted( "head_airport_a" ) )
		precacheModel( "head_airport_a" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
