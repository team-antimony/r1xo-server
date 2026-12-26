// Clean-room r1xo-server survival spawner binding for actor_enemy_so_hardened.
// SPDX-License-Identifier: AGPL-3.0-or-later

r1_resolve_model()
{
	if ( codol_isModelMounted( "body_airborne_assault_a" ) )
		return "body_airborne_assault_a";
	if ( codol_isModelMounted( "body_work_civ_male_a" ) )
		return "body_work_civ_male_a";
	return "body_airborne_assault_a";
}

main()
{
	chosen = r1_resolve_model();
	self maps\mp\gametypes\_survival::setupActor( "hardened", chosen );
}

precache()
{
	chosen = r1_resolve_model();
	maps\mp\gametypes\_survival::precacheActor( "hardened", chosen );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
