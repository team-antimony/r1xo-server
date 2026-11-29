// Smoke grenades in Zombies: draw the cloud and suspend target acquisition
// while a hunting zombie is inside it.  The engine still owns the grenade
// trajectory, fuse and explosion; this module starts at its explode notify.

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

	// The native smoke event does not reliably draw the cloud in the ZM client.
	// This is the mounted 11-second MP smoke FX, played at the real detonation.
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
		active = [];
		now = getTime();
		for ( i = 0; i < level.zombie_smoke_clouds.size; i++ )
		{
			cloud = level.zombie_smoke_clouds[ i ];
			if ( cloud.expires > now )
				active[ active.size ] = cloud;
		}
		level.zombie_smoke_clouds = active;

		for ( i = 0; i < level.zombies.size; i++ )
		{
			zombie = level.zombies[ i ];
			if ( !isDefined( zombie ) || !isAlive( zombie ) )
				continue;
			inside = false;
			for ( j = 0; j < active.size; j++ )
			{
				delta = zombie.origin - active[ j ].origin;
				if ( abs( delta[ 2 ] ) <= 128 && delta[ 0 ] * delta[ 0 ] + delta[ 1 ] * delta[ 1 ] <= 65536 )
				{
					inside = true;
					break;
				}
			}

			if ( inside && zombie.zm_path_phase == "hunt" && !is_true( zombie.zm_smoke_suppressed ) && !is_true( zombie.ignoreall ) )
			{
				zombie.zm_smoke_suppressed = true;
				zombie.zm_smoke_intent = zombie maps\mp\gametypes\_zombiemode_locomotion::claim( "smoke", zombie.origin, 32, 0.5 );
			}
			else if ( inside && is_true( zombie.zm_smoke_suppressed ) )
				zombie maps\mp\gametypes\_zombiemode_locomotion::renew( zombie.zm_smoke_intent );
			else if ( !inside && is_true( zombie.zm_smoke_suppressed ) )
			{
				zombie.zm_smoke_suppressed = false;
				zombie maps\mp\gametypes\_zombiemode_locomotion::release( zombie.zm_smoke_intent );
				zombie.zm_smoke_intent = undefined;
			}
		}
		if ( active.size == 0 )
			return;
		wait( 0.1 );
	}
}
