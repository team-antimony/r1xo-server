// Modified for r1xo-server (2026-12): guard optional survival models with codol_isModelMounted and drop MP-only killstreakTable lookup.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self maps\mp\gametypes\_survival::setupActor( "gs_assassin", "body_opforce_sniper_ghillie" );
	self attach( "head_opforce_sniper_ghillie", "", true );
}

precache()
{
	maps\mp\gametypes\_survival::precacheActor( "gs_assassin", "body_opforce_sniper_ghillie" );
	if ( codol_isModelMounted( "head_opforce_sniper_ghillie" ) )
		precacheModel( "head_opforce_sniper_ghillie" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
