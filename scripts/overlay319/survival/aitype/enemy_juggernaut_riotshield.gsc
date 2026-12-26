// Clean-room r1xo-server survival spawner binding for actor_enemy_juggernaut_riotshield.
// SPDX-License-Identifier: AGPL-3.0-or-later

r1_resolve_model()
{
	preferred = "fullbody_juggernaut_c_blk";
	if ( codol_isModelMounted( preferred ) )
		return preferred;
	if ( codol_isModelMounted( "body_opforce_fsb_smg" ) )
		return "body_opforce_fsb_smg";
	return "";
}

main()
{
	chosen = r1_resolve_model();
	if ( chosen != "" )
		self maps\mp\gametypes\_survival::setupActor( "jug_riotshield", chosen );
}

precache()
{
	chosen = r1_resolve_model();
	if ( chosen != "" )
		maps\mp\gametypes\_survival::precacheActor( "jug_riotshield", chosen );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
