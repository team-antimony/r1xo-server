// Clean-room ZM zombie character model setup for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	model = "c_zom_ger_body1";
	if ( isDefined( self.zm_body_model ) && codol_isModelMounted( self.zm_body_model ) )
	{
		model = self.zm_body_model;
	}
	else if ( isDefined( level.zm_zombie_models ) && level.zm_zombie_models.size > 0 )
	{
		model = level.zm_zombie_models[ randomInt( level.zm_zombie_models.size ) ];
	}
	if ( codol_isModelMounted( model ) )
	{
		self setModel( model );
	}
}

precache()
{
	candidates = [];
	candidates[ 0 ] = "c_zom_ger_body1";
	candidates[ 1 ] = "c_zom_ger_body_BLUE";
	candidates[ 2 ] = "c_zom_ger_body_ORANGE";
	candidates[ 3 ] = "c_zom_ger_body_RED";
	candidates[ 4 ] = "c_zom_ger_body_YEL";

	level.zm_zombie_models = [];
	for ( i = 0; i < candidates.size; i++ )
	{
		if ( codol_isModelMounted( candidates[ i ] ) )
		{
			precacheModel( candidates[ i ] );
			level.zm_zombie_models[ level.zm_zombie_models.size ] = candidates[ i ];
		}
	}
}
