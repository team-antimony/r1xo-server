// Clean-room zm_factory_sh hinged bridge halves that lower when power comes on.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zm_util;

zm_unique_brush( name )
{
	ents = getEntArray( name, "targetname" );
	if ( ents.size != 1 || ents[ 0 ].classname != "script_brushmodel" )
	{
		return undefined;
	}
	return ents[ 0 ];
}

init()
{
	if ( getDvar( "mapname" ) != "zm_factory_sh" )
	{
		return;
	}
	bridge = spawnStruct();
	bridge.parts = [];
	bridge.attached = true;
	level.zm_factory_bridge = bridge;

	names = strTok( "warehouse_bridge,wnuen_bridge", "," );
	for ( i = 0; i < names.size; i++ )
	{
		name = names[ i ];
		part = spawnStruct();
		part.body = zm_unique_brush( name );
		part.clip = zm_unique_brush( name + "_clip" );
		part.coils = getEntArray( name + "_coils", "targetname" );
		if ( !isDefined( part.body ) || !isDefined( part.clip ) || part.coils.size != 3 )
		{
			zm_log( "factory bridge binding failed for " + name );
			return;
		}
		part.lowered_angles = part.body.angles;
		bridge.parts[ bridge.parts.size ] = part;
	}
	// Raise the halves while unpowered.
	for ( i = 0; i < bridge.parts.size; i++ )
	{
		part = bridge.parts[ i ];
		for ( j = 0; j < part.coils.size; j++ )
		{
			part.coils[ j ] linkTo( part.body );
		}
		pitch = -90;
		if ( part.body.targetname == "wnuen_bridge" )
		{
			pitch = 90;
		}
		part.body.angles = part.lowered_angles + ( pitch, 0, 0 );
	}
	level thread bridge_lower_on_power();
}

bridge_lower_on_power()
{
	level endon( "end_game" );
	zm_flag_wait( "power_on" );
	bridge = level.zm_factory_bridge;
	if ( !isDefined( bridge ) || !bridge.attached )
	{
		return;
	}
	bridge.attached = false;
	for ( i = 0; i < bridge.parts.size; i++ )
	{
		part = bridge.parts[ i ];
		part.body rotateTo( part.lowered_angles, 2.0, 0.25, 0.25 );
	}
	wait( 2.2 );
	for ( i = 0; i < bridge.parts.size; i++ )
	{
		part = bridge.parts[ i ];
		if ( isDefined( part.clip ) )
		{
			part.clip delete();
		}
	}
	zm_log( "factory bridge lowered" );
}
