// Clean-room PvE helper bridge for r1xo-server Zarena Kaiju Boss.
// SPDX-License-Identifier: AGPL-3.0-or-later

closest_player( origin )
{
	players = getEntArray( "player", "classname" );
	best = undefined;
	best_dist = 999999999;
	if ( !isDefined( players ) )
		return undefined;
	for ( i = 0; i < players.size; i++ )
	{
		p = players[i];
		if ( !isDefined( p ) || !isAlive( p ) )
			continue;
		d = distanceSquared( origin, p.origin );
		if ( d < best_dist )
		{
			best_dist = d;
			best = p;
		}
	}
	return best;
}

health_for_wave( wave )
{
	if ( !isDefined( wave ) || wave < 1 )
		wave = 1;
	return int( 150 + ( wave - 1 ) * 75 );
}

spawn_candidates()
{
	pts = getEntArray( "mp_tdm_spawn", "classname" );
	if ( !isDefined( pts ) || pts.size == 0 )
		pts = getEntArray( "info_player_start", "classname" );
	if ( !isDefined( pts ) )
		pts = [];
	return pts;
}

pick_spawn_origin( points )
{
	if ( isDefined( points ) && points.size > 0 )
		return points[randomInt( points.size )].origin;
	return ( 0, 0, 64 );
}

spawn_enemy( origin, health, species )
{
	if ( !isDefined( species ) || species == "" )
		species = "actor_enemy_zombie_zm";
	spawner = spawnActorSpawner( species, origin, ( 0, 0, 0 ) );
	if ( !isDefined( spawner ) )
		return undefined;
	ai = spawner spawnActor();
	if ( isDefined( ai ) && isDefined( health ) && health > 0 )
	{
		ai.maxhealth = health;
		ai.health = health;
	}
	return ai;
}

finish_match( won, reason )
{
	if ( isDefined( level.gameEnded ) && level.gameEnded )
		return;
	level.gameEnded = true;
	level notify( "game_ended" );
	if ( isDefined( won ) && won )
		codol_recordFinalOutcome( "allies" );
	else
		codol_recordFinalOutcome( "axis" );
}
