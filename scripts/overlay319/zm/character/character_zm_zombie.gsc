// Clean-room ZM zombie character model setup (retail c_zom body/head pairs).
// SPDX-License-Identifier: AGPL-3.0-or-later

zombie_bodies()
{
	bodies = [];
	bodies[ 0 ] = "c_zom_ger_body1";
	bodies[ 1 ] = "c_zom_garbageman_body";
	bodies[ 2 ] = "c_zom_worker_body";
	bodies[ 3 ] = "c_zom_secunityguard_body";
	return bodies;
}

zombie_heads()
{
	heads = [];
	heads[ 0 ] = "c_zom_ger_head";
	heads[ 1 ] = "c_zom_garbageman_head";
	heads[ 2 ] = "c_zom_worker_head";
	heads[ 3 ] = "c_zom_secunityguard_head";
	return heads;
}

main()
{
	bodies = zombie_bodies();
	heads = zombie_heads();
	index = randomInt( bodies.size );
	if ( isDefined( level.zm_zombie_pairs ) && level.zm_zombie_pairs.size > 0 )
	{
		index = randomInt( level.zm_zombie_pairs.size );
		pair = level.zm_zombie_pairs[ index ];
		self setModel( pair[ 0 ] );
		if ( pair[ 1 ] != "" )
		{
			self attach( pair[ 1 ], "", true );
			self.headModel = pair[ 1 ];
		}
	}
	else
	{
		body = bodies[ index ];
		if ( codol_isModelMounted( body ) )
		{
			self setModel( body );
			head = heads[ index ];
			if ( head != "" && codol_isModelMounted( head ) )
			{
				self attach( head, "", true );
				self.headModel = head;
			}
		}
	}
	self.voice = "zombie";
	self.skeleton = "base";
}

precache()
{
	bodies = zombie_bodies();
	heads = zombie_heads();
	level.zm_zombie_pairs = [];
	for ( i = 0; i < bodies.size; i++ )
	{
		if ( !codol_isModelMounted( bodies[ i ] ) )
		{
			continue;
		}
		precacheModel( bodies[ i ] );
		head = heads[ i ];
		if ( head != "" && codol_isModelMounted( head ) )
		{
			precacheModel( head );
		}
		else
		{
			head = "";
		}
		pair = [];
		pair[ 0 ] = bodies[ i ];
		pair[ 1 ] = head;
		level.zm_zombie_pairs[ level.zm_zombie_pairs.size ] = pair;
	}
}
