// Modified for r1xo-server (2026-12): guard optional survival models with codol_isModelMounted and drop MP-only killstreakTable lookup.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self maps\mp\gametypes\_survival::setupActor( "gs_cowgirl", "body_composite_smg" );
	self attach( "head_composite_a", "", true );
}

precache()
{
	maps\mp\gametypes\_survival::precacheActor( "gs_cowgirl", "body_composite_smg" );
	if ( codol_isModelMounted( "head_composite_a" ) )
		precacheModel( "head_composite_a" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
