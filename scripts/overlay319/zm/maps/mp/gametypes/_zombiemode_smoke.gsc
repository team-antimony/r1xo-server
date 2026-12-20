// SPDX-License-Identifier: AGPL-3.0-or-later
// Clean-room Zombies smoke-grenade handling: renders the cloud and suppresses
// hunting actors inside it through the locomotion controller.

#include maps\mp\gametypes\_zombiemode_utility;

init()
{
	level.zombie_smoke_clouds = [];
	level.zombie_smoke_fx = loadfx( "smoke/smoke_grenade_11sec_mp" );

	weapons = [];
	weapons[ 0 ] = "smoke_grenade_mp";
	weapons[ 1 ] = "smoke_grenade_bdiamond_mp";
	weapons[ 2 ] = "smoke_grenade_bluing_mp";
	weapons[ 3 ] = "smoke_grenade_holiday_mp";
	weapons[ 4 ] = "smoke_grenade_pink_mp";
	weapons[ 5 ] = "smoke_grenade_red_mp";
	weapons[ 6 ] = "smoke_grenade_wolf_mp";
	weapons[ 7 ] = "silver_smokegrenade_mp";

	for ( i = 0; i < weapons.size; i++ )
		maps\mp\gametypes\_zombiemode_equipment::register_equipment( weapons[ i ], ::smoke_fired );

	level thread smoke_watch();
}

smoke_fired( player, weapon )
{
	self waittill( "explode", position );
	if ( !isDefined( position ) )
		return;

	playFx( level.zombie_smoke_fx, position );
	cloud = spawnStruct();
	cloud.origin = position;
	cloud.expires = getTime() + 11000;
	level.zombie_smoke_clouds[ level.zombie_smoke_clouds.size ] = cloud;
	level notify( "zm_smoke_started" );
	codolprintln( "CoDOL zm smoke: " + weapon + " at " + position );
}

smoke_watch()
{
	for ( ;; )
	{
		level waittill( "zm_smoke_started" );
		smoke_watch_active();
	}
}

smoke_watch_active()
{
	for ( ;; )
	{
		clouds = [];
		now = getTime();
		for ( i = 0; i < level.zombie_smoke_clouds.size; i++ )
		{
			cloud = level.zombie_smoke_clouds[ i ];
			if ( cloud.expires > now )
				clouds[ clouds.size ] = cloud;
		}
		level.zombie_smoke_clouds = clouds;

		for ( i = 0; i < level.zombies.size; i++ )
			smoke_update_zombie( level.zombies[ i ], clouds );

		if ( clouds.size == 0 )
			return;
		wait( 0.1 );
	}
}

smoke_zombie_inside( zombie, clouds )
{
	for ( j = 0; j < clouds.size; j++ )
	{
		delta = zombie.origin - clouds[ j ].origin;
		if ( abs( delta[ 2 ] ) <= 128 &&
			delta[ 0 ] * delta[ 0 ] + delta[ 1 ] * delta[ 1 ] <= 65536 )
			return true;
	}
	return false;
}

smoke_update_zombie( zombie, clouds )
{
	if ( !isDefined( zombie ) || !isAlive( zombie ) )
		return;

	inside = smoke_zombie_inside( zombie, clouds );

	if ( inside && zombie.zm_path_phase == "hunt" &&
		!is_true( zombie.zm_smoke_suppressed ) && !is_true( zombie.ignoreall ) )
	{
		zombie.zm_smoke_suppressed = true;
		zombie.zm_smoke_intent = zombie maps\mp\gametypes\_zombiemode_locomotion::claim( "smoke", zombie.origin, 32, 0.5 );
	}
	else if ( inside && is_true( zombie.zm_smoke_suppressed ) )
	{
		zombie maps\mp\gametypes\_zombiemode_locomotion::renew( zombie.zm_smoke_intent );
	}
	else if ( !inside && is_true( zombie.zm_smoke_suppressed ) )
	{
		zombie.zm_smoke_suppressed = false;
		zombie maps\mp\gametypes\_zombiemode_locomotion::release( zombie.zm_smoke_intent );
		zombie.zm_smoke_intent = undefined;
	}
}
