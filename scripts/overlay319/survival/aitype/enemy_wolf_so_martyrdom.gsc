// Clean-room r1xo-server survival spawner binding for actor_enemy_wolf_so_martyrdom.
// SPDX-License-Identifier: AGPL-3.0-or-later

r1_resolve_model()
{
	preferred = "german_shepherd_dog";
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
		self maps\mp\gametypes\_survival::setupActor( "wolf_splode", chosen );
}

precache()
{
	chosen = r1_resolve_model();
	if ( chosen != "" )
		maps\mp\gametypes\_survival::precacheActor( "wolf_splode", chosen );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
