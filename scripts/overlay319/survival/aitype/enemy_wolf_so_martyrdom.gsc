// Clean-room r1xo-server survival spawner binding for actor_enemy_wolf_so_martyrdom.
// SPDX-License-Identifier: AGPL-3.0-or-later

r1_resolve_model()
{
	if ( codol_isModelMounted( "mp_fullbody_wolf_b" ) )
		return "mp_fullbody_wolf_b";
	if ( codol_isModelMounted( "german_sheperd_dog" ) )
		return "german_sheperd_dog";
	return "mp_fullbody_wolf_b";
}

main()
{
	chosen = r1_resolve_model();
	self maps\mp\gametypes\_survival::setupActor( "wolf_splode", chosen );
}

precache()
{
	chosen = r1_resolve_model();
	maps\mp\gametypes\_survival::precacheActor( "wolf_splode", chosen );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
