// zarena enemy zombie body.
//
// The zm category's character_zm_zombie.gsc binds the c_zom_* families, which
// ship only in the zm map zones. A zarena match mounts common_mp,
// common_gametype_zombie_arena, za_island and the island addon instead, so the
// same module name resolves to this file and must name models that exist
// there.
//
// MEASURED in za_island.ff.zone: the island ships eight tourist/pirate bodies
// as a *_fullbody model PLUS a separate *_head model:
//
//     zombie_tourist_male_a_fullbody   + zombie_tourist_male_a_head
//     zombie_tourist_male_b_fullbody   + zombie_tourist_male_b_head
//     zombie_tourist_female_a_fullbody + zombie_tourist_female_a_head
//     zombie_tourist_female_b_fullbody + zombie_tourist_female_b_head
//     zombie_pirate_male_a_fullbody    + zombie_pirate_male_a_head
//     zombie_pirate_male_b_fullbody    + zombie_pirate_male_b_head
//     zombie_pirate_female_a_fullbody  + zombie_pirate_female_a_head
//     zombie_pirate_female_b_fullbody  + zombie_pirate_female_b_head
//
// The "fullbody" name does not mean the head is part of the mesh: the shipped
// bodies carry no tag_eye, and every *_head carries it. Setting .headModel
// alone is inert bookkeeping -- the engine never reads that field -- so the
// head has to be attached, exactly as codescripts/character.gsc does. Without
// the attach() the zombie spawns headless, which is what the live match showed.

zombie_bodies()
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

zombie_heads()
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

main()
{
	bodies = zombie_bodies();
	heads = zombie_heads();
	index = randomInt( bodies.size );
	self apply_variant( bodies, heads, index );
}

set_family( pirate )
{
	index = randomInt( 4 );
	if ( pirate )
		index += 4;
	self detachAll();
	self apply_variant( zombie_bodies(), zombie_heads(), index );
}

apply_variant( bodies, heads, index )
{
	self setModel( bodies[ index ] );
	/* attach() is what puts the head's bones into the entity's DObj; the
	   third argument marks the attachment as a head (tag_eye lives there). */
	self attach( heads[ index ], "", true );
	self.headModel = heads[ index ];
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
