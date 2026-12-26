// Modified for r1xo-server (2026-12): guard optional survival models with codol_isModelMounted and drop MP-only killstreakTable lookup.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self maps\mp\gametypes\_survival::setupActor( "demolitionist", "body_opforce_fsb_smg" );
	self attach( "head_opforce_fsb_a", "", true );
}

precache()
{
	maps\mp\gametypes\_survival::precacheActor( "demolitionist", "body_opforce_fsb_smg" );
	if ( codol_isModelMounted( "head_opforce_fsb_a" ) )
		precacheModel( "head_opforce_fsb_a" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
