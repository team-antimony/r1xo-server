// zarena enemy zombie body.
//
// Resolves mounted zombie body (+ optional head) models for whichever zarena
// map is loaded: za_island's 8 tourist/pirate body+head pairs, or za_coliseum's
// mounted zombie_*_fullbody / c_zom_* bodies.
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

zombie_bodies()
{
	island = island_bodies();
	if ( codol_isModelMounted( island[ 0 ] ) )
		return island;

	mounted = [];
	candidates = coliseum_bodies();
	for ( i = 0; i < candidates.size; i++ )
	{
		if ( codol_isModelMounted( candidates[ i ] ) )
			mounted[ mounted.size ] = candidates[ i ];
	}
	return mounted;
}

zombie_heads()
{
	island = island_bodies();
	if ( codol_isModelMounted( island[ 0 ] ) )
		return island_heads();
	return [];
}

main()
{
	bodies = zombie_bodies();
	if ( bodies.size < 1 )
		return;
	heads = zombie_heads();
	index = randomInt( bodies.size );
	self apply_variant( bodies, heads, index );
}

set_family( pirate )
{
	bodies = zombie_bodies();
	if ( bodies.size < 1 )
		return;
	heads = zombie_heads();
	if ( bodies.size >= 8 )
	{
		index = randomInt( 4 );
		if ( pirate )
			index += 4;
	}
	else
		index = randomInt( bodies.size );
	self detachAll();
	self apply_variant( bodies, heads, index );
}

apply_variant( bodies, heads, index )
{
	self setModel( bodies[ index ] );
	if ( isDefined( heads ) && index < heads.size && heads[ index ] != "" )
	{
		/* attach() is what puts the head's bones into the entity's DObj; the
		   third argument marks the attachment as a head (tag_eye lives there). */
		self attach( heads[ index ], "", true );
		self.headModel = heads[ index ];
	}
	self.voice = "zombie";
	self.skeleton = "base";
}

precache()
{
	bodies = zombie_bodies();
	for ( i = 0; i < bodies.size; i++ )
		precacheModel( bodies[ i ] );

	heads = zombie_heads();
	for ( i = 0; i < heads.size; i++ )
		precacheModel( heads[ i ] );
}
