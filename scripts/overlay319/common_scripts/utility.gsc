// Clean-room shared GSC utility library (arrays, vectors, flags, structs, waittills, weapon/usability gates).
// SPDX-License-Identifier: AGPL-3.0-or-later

isSP()
{
	return false;
}

error( msg )
{
	println( "^1SCRIPT ERROR: " + msg );
}

waitframe()
{
	wait( 0.05 );
}

cointoss()
{
	return randomInt( 100 ) >= 50;
}

sign( x )
{
	if ( x >= 0 )
		return 1;
	return -1;
}

string_starts_with( str, prefix )
{
	if ( !isDefined( str ) || !isDefined( prefix ) )
		return false;
	if ( str.size < prefix.size )
		return false;
	return getSubStr( str, 0, prefix.size ) == prefix;
}

flat_angle( angle )
{
	return ( 0, angle[ 1 ], 0 );
}

flat_origin( org )
{
	return ( org[ 0 ], org[ 1 ], 0 );
}

vector_multiply( vec, scale )
{
	return ( vec[ 0 ] * scale, vec[ 1 ] * scale, vec[ 2 ] * scale );
}

draw_line_for_time( org1, org2, r, g, b, duration )
{
}

getfx( fx )
{
	if ( isDefined( level._effect ) && isDefined( level._effect[ fx ] ) )
		return level._effect[ fx ];
	return undefined;
}

assign_unique_id()
{
	if ( !isDefined( level.uniqueIdCounter ) )
		level.uniqueIdCounter = 0;
	self.unique_id = "uid_" + level.uniqueIdCounter;
	level.uniqueIdCounter++;
}

delete_on_death( ent )
{
	ent endon( "death" );
	self waittill( "death" );
	if ( isDefined( ent ) )
		ent delete();
}

// --- Array helpers ---

random( array )
{
	if ( !isDefined( array ) || !array.size )
		return undefined;
	return array[ randomInt( array.size ) ];
}

array_combine( array1, array2 )
{
	out = [];
	if ( isDefined( array1 ) )
	{
		foreach ( item in array1 )
			out[ out.size ] = item;
	}
	if ( isDefined( array2 ) )
	{
		foreach ( item in array2 )
			out[ out.size ] = item;
	}
	return out;
}

array_remove( ents, remover )
{
	out = [];
	foreach ( item in ents )
	{
		if ( item != remover )
			out[ out.size ] = item;
	}
	return out;
}

array_removeUndefined( array )
{
	out = [];
	foreach ( item in array )
	{
		if ( isDefined( item ) )
			out[ out.size ] = item;
	}
	return out;
}

remove_undefined_from_array( array )
{
	return array_removeUndefined( array );
}

array_add( array, item )
{
	if ( !isDefined( array ) )
		array = [];
	array[ array.size ] = item;
	return array;
}

array_randomize( array )
{
	for ( i = 0; i < array.size; i++ )
	{
		j = randomInt( array.size );
		temp = array[ i ];
		array[ i ] = array[ j ];
		array[ j ] = temp;
	}
	return array;
}

is_in_array( array, item )
{
	if ( !isDefined( array ) )
		return false;
	foreach ( entry in array )
	{
		if ( entry == item )
			return true;
	}
	return false;
}

array_thread( entities, process, var1, var2, var3 )
{
	if ( !isDefined( entities ) )
		return;

	if ( isDefined( var3 ) )
	{
		foreach ( ent in entities )
			ent thread [[ process ]]( var1, var2, var3 );
	}
	else if ( isDefined( var2 ) )
	{
		foreach ( ent in entities )
			ent thread [[ process ]]( var1, var2 );
	}
	else if ( isDefined( var1 ) )
	{
		foreach ( ent in entities )
			ent thread [[ process ]]( var1 );
	}
	else
	{
		foreach ( ent in entities )
			ent thread [[ process ]]();
	}
}

getClosest( org, array, dist )
{
	if ( !isDefined( array ) || !array.size )
		return undefined;

	maxDistSq = 999999999;
	if ( isDefined( dist ) )
		maxDistSq = dist * dist;

	best = undefined;
	bestDistSq = maxDistSq;
	foreach ( ent in array )
	{
		if ( !isDefined( ent ) )
			continue;
		d = distanceSquared( org, ent.origin );
		if ( d < bestDistSq )
		{
			bestDistSq = d;
			best = ent;
		}
	}
	return best;
}

// --- Struct registry ---

struct_class_init()
{
	level.struct_class_names = [];
	level.struct_class_names[ "target" ] = [];
	level.struct_class_names[ "targetname" ] = [];
	level.struct_class_names[ "script_noteworthy" ] = [];
	level.struct_class_names[ "script_linkname" ] = [];

	if ( !isDefined( level.struct ) )
		return;

	foreach ( s in level.struct )
	{
		if ( isDefined( s.targetname ) )
		{
			if ( !isDefined( level.struct_class_names[ "targetname" ][ s.targetname ] ) )
				level.struct_class_names[ "targetname" ][ s.targetname ] = [];
			arr = level.struct_class_names[ "targetname" ][ s.targetname ];
			level.struct_class_names[ "targetname" ][ s.targetname ][ arr.size ] = s;
		}
		if ( isDefined( s.target ) )
		{
			if ( !isDefined( level.struct_class_names[ "target" ][ s.target ] ) )
				level.struct_class_names[ "target" ][ s.target ] = [];
			arr = level.struct_class_names[ "target" ][ s.target ];
			level.struct_class_names[ "target" ][ s.target ][ arr.size ] = s;
		}
		if ( isDefined( s.script_noteworthy ) )
		{
			if ( !isDefined( level.struct_class_names[ "script_noteworthy" ][ s.script_noteworthy ] ) )
				level.struct_class_names[ "script_noteworthy" ][ s.script_noteworthy ] = [];
			arr = level.struct_class_names[ "script_noteworthy" ][ s.script_noteworthy ];
			level.struct_class_names[ "script_noteworthy" ][ s.script_noteworthy ][ arr.size ] = s;
		}
		if ( isDefined( s.script_linkname ) )
		{
			if ( !isDefined( level.struct_class_names[ "script_linkname" ][ s.script_linkname ] ) )
				level.struct_class_names[ "script_linkname" ][ s.script_linkname ] = [];
			arr = level.struct_class_names[ "script_linkname" ][ s.script_linkname ];
			level.struct_class_names[ "script_linkname" ][ s.script_linkname ][ arr.size ] = s;
		}
	}
}

getstruct( name, type )
{
	if ( !isDefined( level.struct_class_names ) )
		struct_class_init();

	if ( !isDefined( level.struct_class_names[ type ] ) )
		return undefined;

	arr = level.struct_class_names[ type ][ name ];
	if ( !isDefined( arr ) || !arr.size )
		return undefined;

	return arr[ 0 ];
}

getstructarray( name, type )
{
	if ( !isDefined( level.struct_class_names ) )
		struct_class_init();

	if ( !isDefined( level.struct_class_names[ type ] ) )
		return [];

	arr = level.struct_class_names[ type ][ name ];
	if ( !isDefined( arr ) )
		return [];

	return arr;
}

// --- Flags ---

flag_init( msg )
{
	if ( !isDefined( level.flag ) )
		level.flag = [];
	if ( !isDefined( level.flag[ msg ] ) )
		level.flag[ msg ] = false;
}

flag_exist( msg )
{
	return isDefined( level.flag ) && isDefined( level.flag[ msg ] );
}

flag( msg )
{
	if ( !isDefined( level.flag ) || !isDefined( level.flag[ msg ] ) )
		return false;
	return level.flag[ msg ];
}

flag_set( msg )
{
	if ( !isDefined( level.flag ) )
		level.flag = [];
	level.flag[ msg ] = true;
	level notify( msg );
}

flag_clear( msg )
{
	if ( !isDefined( level.flag ) )
		level.flag = [];
	if ( isDefined( level.flag[ msg ] ) && level.flag[ msg ] )
	{
		level.flag[ msg ] = false;
		level notify( msg );
	}
}

flag_wait( msg )
{
	if ( !isDefined( level.flag ) )
		level.flag = [];
	while ( !isDefined( level.flag[ msg ] ) || !level.flag[ msg ] )
		level waittill( msg );
}

flag_waitopen( msg )
{
	while ( isDefined( level.flag ) && isDefined( level.flag[ msg ] ) && level.flag[ msg ] )
		level waittill( msg );
}

// --- Waittill helpers ---

waittill_either( msg1, msg2 )
{
	self endon( msg1 );
	self waittill( msg2 );
}

waittill_any( str1, str2, str3, str4, str5 )
{
	if ( isDefined( str1 ) ) self endon( str1 );
	if ( isDefined( str2 ) ) self endon( str2 );
	if ( isDefined( str3 ) ) self endon( str3 );
	if ( isDefined( str4 ) ) self endon( str4 );
	if ( isDefined( str5 ) ) self endon( str5 );
	self waittill( "forever" );
}

waittill_any_return( str1, str2, str3, str4, str5, str6 )
{
	if ( ( !isDefined( str1 ) || str1 != "death" ) &&
		 ( !isDefined( str2 ) || str2 != "death" ) &&
		 ( !isDefined( str3 ) || str3 != "death" ) &&
		 ( !isDefined( str4 ) || str4 != "death" ) &&
		 ( !isDefined( str5 ) || str5 != "death" ) &&
		 ( !isDefined( str6 ) || str6 != "death" ) )
		self endon( "death" );

	ent = spawnStruct();
	if ( isDefined( str1 ) ) self thread waittill_string( str1, ent );
	if ( isDefined( str2 ) ) self thread waittill_string( str2, ent );
	if ( isDefined( str3 ) ) self thread waittill_string( str3, ent );
	if ( isDefined( str4 ) ) self thread waittill_string( str4, ent );
	if ( isDefined( str5 ) ) self thread waittill_string( str5, ent );
	if ( isDefined( str6 ) ) self thread waittill_string( str6, ent );

	ent waittill( "returned", msg );
	ent notify( "die" );
	return msg;
}

waittill_any_timeout( timeout, str1, str2, str3, str4, str5 )
{
	if ( ( !isDefined( str1 ) || str1 != "death" ) &&
		 ( !isDefined( str2 ) || str2 != "death" ) &&
		 ( !isDefined( str3 ) || str3 != "death" ) &&
		 ( !isDefined( str4 ) || str4 != "death" ) &&
		 ( !isDefined( str5 ) || str5 != "death" ) )
		self endon( "death" );

	ent = spawnStruct();
	if ( isDefined( str1 ) ) self thread waittill_string( str1, ent );
	if ( isDefined( str2 ) ) self thread waittill_string( str2, ent );
	if ( isDefined( str3 ) ) self thread waittill_string( str3, ent );
	if ( isDefined( str4 ) ) self thread waittill_string( str4, ent );
	if ( isDefined( str5 ) ) self thread waittill_string( str5, ent );
	ent thread waittill_timeout_helper( timeout );

	ent waittill( "returned", msg );
	ent notify( "die" );
	return msg;
}

waittill_notify_or_timeout( msg, timer )
{
	self endon( msg );
	wait( timer );
}

waittill_string( msg, ent )
{
	if ( msg != "death" )
		self endon( "death" );
	ent endon( "die" );
	self waittill( msg );
	ent notify( "returned", msg );
}

waittill_timeout_helper( timeout )
{
	self endon( "die" );
	wait( timeout );
	self notify( "returned", "timeout" );
}

// --- Triggers & exploders ---

trigger_off( name, type )
{
	ent = self;
	if ( isDefined( name ) )
	{
		if ( !isDefined( type ) )
			type = "targetname";
		ent = getEnt( name, type );
	}
	if ( !isDefined( ent ) )
		return;
	if ( !isDefined( ent.realOrigin ) )
		ent.realOrigin = ent.origin;
	if ( ent.origin == ent.realOrigin )
		ent.origin += ( 0, 0, -10000 );
}

trigger_on( name, type )
{
	ent = self;
	if ( isDefined( name ) )
	{
		if ( !isDefined( type ) )
			type = "targetname";
		ent = getEnt( name, type );
	}
	if ( !isDefined( ent ) )
		return;
	if ( isDefined( ent.realOrigin ) )
		ent.origin = ent.realOrigin;
}

createLoopEffect( fxid )
{
	ent = common_scripts\_createfx::createEffect( "loopfx", fxid );
	ent.v[ "delay" ] = 0.5;
	return ent;
}

createOneshotEffect( fxid )
{
	ent = common_scripts\_createfx::createEffect( "oneshotfx", fxid );
	ent.v[ "delay" ] = -15;
	return ent;
}

createExploder( fxid )
{
	ent = common_scripts\_createfx::createEffect( "exploder", fxid );
	ent.v[ "delay" ] = 0;
	ent.v[ "exploder_type" ] = "normal";
	return ent;
}

exploder( num )
{
	level notify( "exploder_" + num );
}

shouldRunServerSideEffects()
{
	return getDvar( "clientSideEffects" ) != "1";
}

// --- Player weapon / offhand / switch / usability reference-counted gates ---

_disableWeapon()
{
	if ( !isDefined( self.disabledWeapon ) )
		self.disabledWeapon = 0;
	self.disabledWeapon++;
	self disableWeapons();
}

_enableWeapon()
{
	if ( !isDefined( self.disabledWeapon ) || self.disabledWeapon <= 0 )
	{
		self.disabledWeapon = 0;
		self enableWeapons();
		return;
	}
	self.disabledWeapon--;
	if ( self.disabledWeapon == 0 )
		self enableWeapons();
}

isWeaponEnabled()
{
	return !isDefined( self.disabledWeapon ) || self.disabledWeapon == 0;
}

_disableOffhandWeapons()
{
	if ( !isDefined( self.disabledOffhandWeapons ) )
		self.disabledOffhandWeapons = 0;
	self.disabledOffhandWeapons++;
	self disableOffhandWeapons();
}

_enableOffhandWeapons()
{
	if ( !isDefined( self.disabledOffhandWeapons ) || self.disabledOffhandWeapons <= 0 )
	{
		self.disabledOffhandWeapons = 0;
		self enableOffhandWeapons();
		return;
	}
	self.disabledOffhandWeapons--;
	if ( self.disabledOffhandWeapons == 0 )
		self enableOffhandWeapons();
}

isOffhandWeaponEnabled()
{
	return !isDefined( self.disabledOffhandWeapons ) || self.disabledOffhandWeapons == 0;
}

_disableWeaponSwitch()
{
	if ( !isDefined( self.disabledWeaponSwitch ) )
		self.disabledWeaponSwitch = 0;
	self.disabledWeaponSwitch++;
	self disableWeaponSwitch();
}

_enableWeaponSwitch()
{
	if ( !isDefined( self.disabledWeaponSwitch ) || self.disabledWeaponSwitch <= 0 )
	{
		self.disabledWeaponSwitch = 0;
		self enableWeaponSwitch();
		return;
	}
	self.disabledWeaponSwitch--;
	if ( self.disabledWeaponSwitch == 0 )
		self enableWeaponSwitch();
}

_disableUsability()
{
	if ( !isDefined( self.disabledUsability ) )
		self.disabledUsability = 0;
	self.disabledUsability++;
	self disableUsability();
}

_enableUsability()
{
	if ( !isDefined( self.disabledUsability ) || self.disabledUsability <= 0 )
	{
		self.disabledUsability = 0;
		self enableUsability();
		return;
	}
	self.disabledUsability--;
	if ( self.disabledUsability == 0 )
		self enableUsability();
}

resetUsability()
{
	self.disabledUsability = 0;
	self enableUsability();
}

getLastWeapon()
{
	if ( isDefined( self.lastWeapon ) )
		return self.lastWeapon;
	return self getCurrentWeapon();
}
