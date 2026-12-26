// Clean-room r1xo-server survival spawner binding for actor_enemy_dog_so_martyrdom.
// SPDX-License-Identifier: AGPL-3.0-or-later

r1_resolve_model()
{
	if ( codol_isModelMounted( "german_sheperd_dog" ) )
		return "german_sheperd_dog";
	if ( codol_isModelMounted( "german_sheperd_dog" ) )
		return "german_sheperd_dog";
	return "german_sheperd_dog";
}

main()
{
	chosen = r1_resolve_model();
	self maps\mp\gametypes\_survival::setupActor( "dog_splode", chosen );
}

precache()
{
	chosen = r1_resolve_model();
	maps\mp\gametypes\_survival::precacheActor( "dog_splode", chosen );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
