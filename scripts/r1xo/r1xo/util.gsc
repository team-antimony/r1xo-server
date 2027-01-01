// r1xo\util: array and string helpers for r1-server GSC. In a script: #include r1xo\util;
// Arrays here are lists indexed 0 .. size - 1 (what [] and arr[arr.size] = x build); every helper returns a new
// array and leaves its argument alone. Elements are compared with ==, so compare values of one kind (two strings,
// two numbers, two entities). Predicates and mappers are function pointers: arrayFilter( list, ::isAlivePlayer ).

// true when the list holds value
arrayContains( list, value )
{
	for ( i = 0; i < list.size; i++ )
		if ( list[ i ] == value )
			return true;
	return false;
}

// the first index of value, -1 when it is not there
arrayIndexOf( list, value )
{
	for ( i = 0; i < list.size; i++ )
		if ( list[ i ] == value )
			return i;
	return -1;
}

// the list without every element equal to value
arrayRemoveValue( list, value )
{
	out = [];
	for ( i = 0; i < list.size; i++ )
		if ( list[ i ] != value )
			out[ out.size ] = list[ i ];
	return out;
}

// the list without the element at index
arrayRemoveIndex( list, index )
{
	out = [];
	for ( i = 0; i < list.size; i++ )
		if ( i != index )
			out[ out.size ] = list[ i ];
	return out;
}

// a then b
arrayCombine( a, b )
{
	out = [];
	for ( i = 0; i < a.size; i++ )
		out[ out.size ] = a[ i ];
	for ( i = 0; i < b.size; i++ )
		out[ out.size ] = b[ i ];
	return out;
}

arrayReverse( list )
{
	out = [];
	for ( i = list.size - 1; i >= 0; i-- )
		out[ out.size ] = list[ i ];
	return out;
}

// elements start .. end - 1 (end left out: to the end)
arraySlice( list, start, end )
{
	if ( !isDefined( end ) || end > list.size )
		end = list.size;
	if ( start < 0 )
		start = 0;
	out = [];
	for ( i = start; i < end; i++ )
		out[ out.size ] = list[ i ];
	return out;
}

// the elements for which [[ predicate ]]( element ) is true
arrayFilter( list, predicate )
{
	out = [];
	for ( i = 0; i < list.size; i++ )
		if ( [[ predicate ]]( list[ i ] ) )
			out[ out.size ] = list[ i ];
	return out;
}

// [[ fn ]]( element ) for every element; a result of undefined is left out (an array cannot hold undefined), so
// the list can come back shorter
arrayMap( list, fn )
{
	out = [];
	for ( i = 0; i < list.size; i++ )
	{
		value = [[ fn ]]( list[ i ] );
		if ( isDefined( value ) )
			out[ out.size ] = value;
	}
	return out;
}

// a random element (undefined for an empty list)
arrayRandom( list )
{
	if ( !list.size )
		return undefined;
	return list[ randomInt( list.size ) ];
}

// the elements in a random order
arrayShuffle( list )
{
	out = [];
	for ( i = 0; i < list.size; i++ )
		out[ i ] = list[ i ];
	for ( i = out.size - 1; i > 0; i-- )
	{
		j = randomInt( i + 1 );
		t = out[ i ];
		out[ i ] = out[ j ];
		out[ j ] = t;
	}
	return out;
}

// the elements joined into one string with separator between them
strJoin( list, separator )
{
	if ( !isDefined( separator ) )
		separator = "";
	s = "";
	for ( i = 0; i < list.size; i++ )
	{
		if ( i )
			s += separator;
		s += list[ i ];
	}
	return s;
}

strRepeat( s, count )
{
	out = "";
	for ( i = 0; i < count; i++ )
		out += s;
	return out;
}

// s padded on the left with pad (" " if left out) to at least length characters
strPadLeft( s, length, pad )
{
	if ( !isDefined( pad ) || pad == "" )
		pad = " ";
	s = "" + s;
	while ( s.size < length )
		s = pad + s;
	return s;
}

clampValue( value, low, high )
{
	if ( value < low )
		return low;
	if ( value > high )
		return high;
	return value;
}
