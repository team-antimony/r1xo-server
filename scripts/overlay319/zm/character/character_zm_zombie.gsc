// Clean-room ZM zombie character model setup (retail c_zom eye/core variants + body/head pairs).
// SPDX-License-Identifier: AGPL-3.0-or-later

zombie_color_bodies()
{
	list = [];
	list[ 0 ] = "c_zom_ger_body_BLUE";
	list[ 1 ] = "c_zom_ger_body_YEL";
	list[ 2 ] = "c_zom_ger_body_ORANGE";
	list[ 3 ] = "c_zom_ger_body_RED";
	return list;
}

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

pick_color_variant()
{
	if ( !isDefined( level.zm_color_bodies ) || level.zm_color_bodies.size < 1 )
	{
		return undefined;
	}
	roundNum = 1;
	if ( isDefined( level.round_number ) )
	{
		roundNum = level.round_number;
	}
	diff = 0;
	if ( isDefined( level.zm_difficulty ) )
	{
		diff = level.zm_difficulty;
	}
	chance = 40;
	if ( diff >= 2 || roundNum >= 4 )
	{
		chance = 65;
	}
	if ( randomInt( 100 ) >= chance )
	{
		return undefined;
	}
	if ( diff < 2 && roundNum < 4 && isDefined( level.zm_color_blue ) && level.zm_color_blue )
	{
		if ( randomInt( 100 ) < 70 )
		{
			return "c_zom_ger_body_BLUE";
		}
	}
	return level.zm_color_bodies[ randomInt( level.zm_color_bodies.size ) ];
}

main()
{
	variant = pick_color_variant();
	if ( isDefined( variant ) )
	{
		self setModel( variant );
		self.zm_eye_variant = variant;
		if ( isDefined( level.zm_color_head ) && level.zm_color_head != "" )
		{
			self attach( level.zm_color_head, "", true );
			self.headModel = level.zm_color_head;
		}
		self.voice = "zombie";
		self.skeleton = "base";
		return;
	}
	bodies = zombie_bodies();
	heads = zombie_heads();
	index = randomInt( bodies.size );
	if ( isDefined( level.zm_zombie_pairs ) && level.zm_zombie_pairs.size > 0 )
	{
		index = randomInt( level.zm_zombie_pairs.size );
		pair = level.zm_zombie_pairs[ index ];
		self setModel( pair[ 0 ] );
		self.zm_eye_variant = pair[ 0 ];
		if ( pair[ 1 ] != "" )
		{
			self attach( pair[ 1 ], "", true );
			self.headModel = pair[ 1 ];
		}
	}
	else if ( codol_isModelMounted( bodies[ index ] ) )
	{
		self setModel( bodies[ index ] );
		self.zm_eye_variant = bodies[ index ];
		if ( heads[ index ] != "" && codol_isModelMounted( heads[ index ] ) )
		{
			self attach( heads[ index ], "", true );
			self.headModel = heads[ index ];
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
	level.zm_color_head = "";
	if ( codol_isModelMounted( "c_zom_ger_head" ) )
	{
		precacheModel( "c_zom_ger_head" );
		level.zm_color_head = "c_zom_ger_head";
	}
	colors = zombie_color_bodies();
	level.zm_color_bodies = [];
	level.zm_color_blue = false;
	for ( i = 0; i < colors.size; i++ )
	{
		if ( !codol_isModelMounted( colors[ i ] ) )
		{
			continue;
		}
		precacheModel( colors[ i ] );
		level.zm_color_bodies[ level.zm_color_bodies.size ] = colors[ i ];
		if ( colors[ i ] == "c_zom_ger_body_BLUE" )
		{
			level.zm_color_blue = true;
		}
	}
}
