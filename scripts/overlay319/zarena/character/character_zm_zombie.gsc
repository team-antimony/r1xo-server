// Clean-room Zarena zombie character setup for za_island (r1xo-server 3.19).
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	model = "zombie_pirate_female_a_fullbody";
	if ( isDefined( level.za_actor_models ) && level.za_actor_models.size > 0 )
	{
		model = level.za_actor_models[ randomInt( level.za_actor_models.size ) ];
	}
	if ( codol_isModelMounted( model ) )
	{
		self setModel( model );
	}
}

precache()
{
	candidates = [];
	candidates[ 0 ] = "zombie_pirate_female_a_fullbody";
	candidates[ 1 ] = "c_zom_goliath_melee";
	candidates[ 2 ] = "za_island_powderkeg_pirate_fullbody";
	candidates[ 3 ] = "za_island_goliath_cannon_pirate";
	candidates[ 4 ] = "za_island_pirateboss";
	candidates[ 5 ] = "c_zom_ger_body1";

	level.za_actor_models = [];
	for ( i = 0; i < candidates.size; i++ )
	{
		if ( codol_isModelMounted( candidates[ i ] ) )
		{
			precacheModel( candidates[ i ] );
			level.za_actor_models[ level.za_actor_models.size ] = candidates[ i ];
		}
	}
}
