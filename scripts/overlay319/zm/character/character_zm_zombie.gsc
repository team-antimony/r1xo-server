// Clean-room ZM zombie character & dismemberment model registry across all 4 retail archetypes.
// SPDX-License-Identifier: AGPL-3.0-or-later

zombie_archetypes()
{
	list = [];
	list[ 0 ] = "c_zom_ger";
	list[ 1 ] = "c_zom_garbageman";
	list[ 2 ] = "c_zom_worker";
	list[ 3 ] = "c_zom_secunityguard";
	return list;
}

zombie_base_body( prefix )
{
	if ( prefix == "c_zom_ger" )
	{
		return "c_zom_ger_body1";
	}
	return prefix + "_body";
}

zombie_color_suffixes()
{
	list = [];
	list[ 0 ] = "blue";
	list[ 1 ] = "yel";
	list[ 2 ] = "orange";
	list[ 3 ] = "red";
	return list;
}

zombie_gib_suffixes()
{
	list = [];
	list[ 0 ] = "_body_behead";
	list[ 1 ] = "_body_larmoff_1";
	list[ 2 ] = "_body_rarmoff_1";
	list[ 3 ] = "_body_llegoff_1";
	list[ 4 ] = "_body_rlegoff_1";
	list[ 5 ] = "_body_legsoff_1";
	list[ 6 ] = "_body_larmspawn";
	list[ 7 ] = "_body_rarmspawn";
	list[ 8 ] = "_body_llegspawn";
	list[ 9 ] = "_body_rlegspawn";
	return list;
}

pick_eye_color_key()
{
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
	r = randomInt( 100 );
	if ( diff >= 2 || roundNum >= 10 )
	{
		if ( r < 25 )
		{
			return "red";
		}
		if ( r < 55 )
		{
			return "orange";
		}
		if ( r < 80 )
		{
			return "yel";
		}
		return "blue";
	}
	if ( roundNum >= 5 )
	{
		if ( r < 35 )
		{
			return "yel";
		}
		if ( r < 55 )
		{
			return "orange";
		}
		return "blue";
	}
	if ( r < 20 )
	{
		return "yel";
	}
	return "blue";
}

color_suffix_to_eye( suffix )
{
	if ( suffix == "yel" )
	{
		return "yellow";
	}
	if ( suffix == "orange" )
	{
		return "orange";
	}
	if ( suffix == "red" )
	{
		return "red";
	}
	return "blue";
}

main()
{
	if ( !isDefined( level.zm_archetype_list ) || level.zm_archetype_list.size < 1 )
	{
		precache();
	}
	prefix = "c_zom_ger";
	if ( isDefined( level.zm_archetype_list ) && level.zm_archetype_list.size > 0 )
	{
		prefix = level.zm_archetype_list[ randomInt( level.zm_archetype_list.size ) ];
	}
	colorSuffix = pick_eye_color_key();
	body = prefix + "_body_" + colorSuffix;
	if ( !codol_isModelMounted( body ) )
	{
		body = zombie_base_body( prefix );
	}
	head = prefix + "_head";
	self.zm_archetype = prefix;
	self.zm_eye_color = color_suffix_to_eye( colorSuffix );
	self.zm_eye_variant = body;
	if ( codol_isModelMounted( body ) )
	{
		self setModel( body );
	}
	if ( codol_isModelMounted( head ) )
	{
		self attach( head, "", true );
		self.headModel = head;
	}
	self.voice = "zombie";
	self.skeleton = "base";
}

precache_archetype_models( prefix )
{
	base = zombie_base_body( prefix );
	mounted = false;
	if ( codol_isModelMounted( base ) )
	{
		precacheModel( base );
		mounted = true;
	}
	head = prefix + "_head";
	if ( codol_isModelMounted( head ) )
	{
		precacheModel( head );
	}
	colors = zombie_color_suffixes();
	for ( c = 0; c < colors.size; c++ )
	{
		colBody = prefix + "_body_" + colors[ c ];
		if ( codol_isModelMounted( colBody ) )
		{
			precacheModel( colBody );
			mounted = true;
		}
	}
	gibs = zombie_gib_suffixes();
	for ( g = 0; g < gibs.size; g++ )
	{
		gibMdl = prefix + gibs[ g ];
		if ( codol_isModelMounted( gibMdl ) )
		{
			precacheModel( gibMdl );
		}
	}
	return mounted;
}

precache_juggernaut_models()
{
	list = [];
	list[ 0 ] = "c_zom_juggernaut_body1";
	list[ 1 ] = "c_zom_juggernaut_body_blue";
	list[ 2 ] = "c_zom_juggernaut_body_yel";
	list[ 3 ] = "c_zom_juggernaut_body_orange";
	list[ 4 ] = "c_zom_juggernaut_body_red";
	list[ 5 ] = "c_zom_juggernaut_head";
	list[ 6 ] = "c_zom_juggernaut_head_blue";
	list[ 7 ] = "c_zom_juggernaut_head_yel";
	list[ 8 ] = "c_zom_juggernaut_head_orange";
	list[ 9 ] = "c_zom_juggernaut_head_red";
	for ( i = 0; i < list.size; i++ )
	{
		if ( codol_isModelMounted( list[ i ] ) )
		{
			precacheModel( list[ i ] );
		}
	}
}

precache()
{
	if ( isDefined( level.zm_char_precached ) && level.zm_char_precached )
	{
		return;
	}
	level.zm_char_precached = true;
	level.zm_archetype_list = [];
	archs = zombie_archetypes();
	for ( i = 0; i < archs.size; i++ )
	{
		if ( precache_archetype_models( archs[ i ] ) )
		{
			level.zm_archetype_list[ level.zm_archetype_list.size ] = archs[ i ];
		}
	}
	precache_juggernaut_models();
}
