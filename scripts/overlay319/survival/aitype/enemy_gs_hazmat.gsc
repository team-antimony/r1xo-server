// Modified for r1xo-server (2026-12): guard optional survival models with codol_isModelMounted and drop MP-only killstreakTable lookup.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self maps\mp\gametypes\_survival::setupActor( "gs_hazmat", "body_shadow_co_assault" );
	self attach( "head_russian_gas_mask", "", true );
}

precache()
{
	maps\mp\gametypes\_survival::precacheActor( "gs_hazmat", "body_shadow_co_assault" );
	if ( codol_isModelMounted( "head_russian_gas_mask" ) )
		precacheModel( "head_russian_gas_mask" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
