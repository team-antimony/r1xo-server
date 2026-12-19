// Clean-room Zarena zombie character model setup (island body/head pairs).
// SPDX-License-Identifier: AGPL-3.0-or-later

island_bodies()
{
	bodies = [];
	bodies[ 0 ] = "zombie_tourist_male_a_fullbody";
	bodies[ 1 ] = "zombie_tourist_male_b_fullbody";
	bodies[ 2 ] = "zombie_tourist_female_a_fullbody";
	bodies[ 3 ] = "zombie_tourist_female_b_fullbody";
	bodies[ 4 ] = "zombie_pirate_male_a_fullbody";
	bodies[ 5 ] = "zombie_pirate_male_b_fullbody";
	bodies[ 6 ] = "zombie_pirate_female_a_fullbody";
	bodies[ 7 ] = "zombie_pirate_female_b_fullbody";
	return bodies;
}

island_heads()
{
	heads = [];
	heads[ 0 ] = "zombie_tourist_male_a_head";
	heads[ 1 ] = "zombie_tourist_male_b_head";
	heads[ 2 ] = "zombie_tourist_female_a_head";
	heads[ 3 ] = "zombie_tourist_female_b_head";
	heads[ 4 ] = "zombie_pirate_male_a_head";
	heads[ 5 ] = "zombie_pirate_male_b_head";
	heads[ 6 ] = "zombie_pirate_female_a_head";
	heads[ 7 ] = "zombie_pirate_female_b_head";
	return heads;
}

coliseum_bodies()
{
	bodies = [];
	bodies[ 0 ] = "zombie_civ_urban_male_fullbody";
	bodies[ 1 ] = "zombie_civ_female_A_fullbody";
	bodies[ 2 ] = "zombie_zod_male_fullbody";
	bodies[ 3 ] = "zombie_marines_fullbody";
	bodies[ 4 ] = "zombie_smoke_hazmat_fullbody";
	return bodies;
}

apply_variant( body, head )
{
	self detachAll();
	self setModel( body );
	if ( isDefined( head ) && head != "" )
	{
		self attach( head, "", true );
		self.headModel = head;
	}
	self.voice = "zombie";
	self.skeleton = "base";
}

main()
{
	if ( isDefined( level.za_zombie_pairs ) && level.za_zombie_pairs.size > 0 )
	{
		pair = level.za_zombie_pairs[ randomInt( level.za_zombie_pairs.size ) ];
		self apply_variant( pair[ 0 ], pair[ 1 ] );
		return;
	}
	self set_family( false );
}

set_family( pirate )
{
	pair = pick_family_pair( pirate );
	if ( isDefined( pair ) )
	{
		self apply_variant( pair[ 0 ], pair[ 1 ] );
		return;
	}
	apply_unprecached_family( pirate );
}

pick_family_pair( pirate )
{
	if ( !isDefined( level.za_zombie_pairs ) || level.za_zombie_pairs.size < 1 )
	{
		return undefined;
	}
	candidates = [];
	for ( i = 0; i < level.za_zombie_pairs.size; i++ )
	{
		pair = level.za_zombie_pairs[ i ];
		family = 0;
		if ( pair.size > 2 )
		{
			family = pair[ 2 ];
		}
		if ( ( !pirate && family == 0 ) || ( pirate && family == 1 ) )
		{
			candidates[ candidates.size ] = pair;
		}
	}
	if ( candidates.size < 1 )
	{
		candidates = level.za_zombie_pairs;
	}
	return candidates[ randomInt( candidates.size ) ];
}

apply_unprecached_family( pirate )
{
	bodies = island_bodies();
	heads = island_heads();
	order = [];
	start = 0;
	stop = 4;
	if ( pirate )
	{
		start = 4;
		stop = bodies.size;
	}
	for ( i = start; i < stop && i < bodies.size; i++ )
	{
		order[ order.size ] = i;
	}
	for ( i = 0; i < order.size; i++ )
	{
		index = order[ i ];
		if ( codol_isModelMounted( bodies[ index ] ) )
		{
			head = "";
			if ( heads[ index ] != "" && codol_isModelMounted( heads[ index ] ) )
			{
				head = heads[ index ];
			}
			self apply_variant( bodies[ index ], head );
			return;
		}
	}
}

precache()
{
	bodies = island_bodies();
	heads = island_heads();
	level.za_zombie_pairs = [];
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
		family = 0;
		if ( i >= 4 )
		{
			family = 1;
		}
		pair[ 2 ] = family;
		level.za_zombie_pairs[ level.za_zombie_pairs.size ] = pair;
	}
	if ( level.za_zombie_pairs.size > 0 )
	{
		return;
	}
	candidates = coliseum_bodies();
	for ( i = 0; i < candidates.size; i++ )
	{
		if ( !codol_isModelMounted( candidates[ i ] ) )
		{
			continue;
		}
		precacheModel( candidates[ i ] );
		pair = [];
		pair[ 0 ] = candidates[ i ];
		pair[ 1 ] = "";
		level.za_zombie_pairs[ level.za_zombie_pairs.size ] = pair;
	}
}
