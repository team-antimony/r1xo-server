// Clean-room r1xo-server survival spawner binding for actor_enemy_juggernaut_riotshield.
// SPDX-License-Identifier: AGPL-3.0-or-later

r1_resolve_model()
{
	if ( codol_isModelMounted( "fullbody_juggernaut_c_blk" ) )
		return "fullbody_juggernaut_c_blk";
	if ( codol_isModelMounted( "body_work_civ_male_a" ) )
		return "body_work_civ_male_a";
	return "fullbody_juggernaut_c_blk";
}

main()
{
	chosen = r1_resolve_model();
	self maps\mp\gametypes\_survival::setupActor( "jug_riotshield", chosen );
}

precache()
{
	chosen = r1_resolve_model();
	maps\mp\gametypes\_survival::precacheActor( "jug_riotshield", chosen );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
