/* Build164 native arena root5 generic Boss bar publisher.
 * Exact client09c2a3e7:3448 selects a movie frame;3449 is Xscale percent.
 * Authored sprite2813 has two generic bar frames; live pixels are NOT verified.
 * Frame is explicit, never defaulted. Same actor HP drives scale0..100.
 * The retired ui_zhunt/type10 research route is not this consumer.
 */

/* Fresh match state is known empty before this call. Register zero values
 * through the existing wave-Dvar path so a reused client cannot keep a bar
 * after an abnormal previous worker exit. Never reset an active owner. */
init()
{
	if ( isDefined( level.zarena_boss ) || isDefined( level.zarena_arena_hud_owner ) )
		return;
	maps\mp\gametypes\_zarena_waves::set_dvar( "3448", 0 );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3449", 0 );
}

player_connect( p )
{
	if ( !isDefined( p ) )
		return;
	p.zarena_arena_hud_owner = undefined;
	p.zarena_arena_hud_percent = undefined;
	/* A live owner publishes the actual current percentage on its next tick. */
	if ( isDefined( level.zarena_arena_hud_owner ) &&
	     arena_owner_valid( level.zarena_arena_hud_owner ) )
		return;
	if ( isDefined( level.zarena_boss ) && arena_scope_valid( level.zarena_boss ) )
		return;
	p setClientDvar( "3448", "0" );
	p setClientDvar( "3449", "0" );
}

arena_frame_valid( frame )
{
	return isDefined( frame ) && isInt( frame ) && frame > 0 && frame <= 2;
}

arena_scope_valid( boss )
{
	return getDvar( "mapname" ) == "za_island" && getDvar( "g_gametype" ) == "zarena" &&
	       isDefined( boss ) && isAlive( boss ) && !level.gameEnded &&
	       isDefined( level.zarena_boss ) && level.zarena_boss == boss &&
	       isDefined( level.zarena_boss_alive ) && level.zarena_boss_alive &&
	       isDefined( level.zarena_boss_kind ) && level.zarena_boss_kind == "kraken" &&
	       isDefined( boss.zarena_boss_kind ) && boss.zarena_boss_kind == "kraken";
}

arena_owner_valid( owner )
{
	return isDefined( owner ) && isDefined( level.zarena_arena_hud_owner ) &&
	       level.zarena_arena_hud_owner == owner && arena_scope_valid( owner.boss );
}

arena_percent( boss )
{
	if ( !isDefined( boss ) || !isDefined( boss.health ) || !isInt( boss.health ) ||
	     !isDefined( boss.maxhealth ) || !isInt( boss.maxhealth ) || boss.maxhealth <= 0 )
		return undefined;
	return min( 100.0, max( 0.0, boss.health * 100.0 / boss.maxhealth ) );
}

arena_clear_health( owner )
{
	if ( !isDefined( owner ) || !isDefined( level.zarena_arena_hud_owner ) ||
	     level.zarena_arena_hud_owner != owner )
		return;
	players = getPlayers();
	if ( isDefined( players ) )
	{
		for ( i = 0; i < players.size; i++ )
		{
			p = players[ i ];
			if ( !isDefined( p ) )
				continue;
			/* Hide before zeroing fill. Do not reuse hunter cache fields. */
			p setClientDvar( "3448", "0" );
			p setClientDvar( "3449", "0" );
			p.zarena_arena_hud_owner = undefined;
			p.zarena_arena_hud_percent = undefined;
		}
	}
	level.zarena_arena_hud_owner = undefined;
}

arena_begin_health( boss, frame )
{
	if ( !arena_frame_valid( frame ) || !arena_scope_valid( boss ) )
		return undefined;
	/* A duplicate publisher must not replace a live publisher or its clock. */
	if ( isDefined( level.zarena_arena_hud_owner ) &&
	     level.zarena_arena_hud_owner.boss == boss )
		return undefined;
	arena_clear_health( level.zarena_arena_hud_owner );
	owner = spawnStruct();
	owner.boss = boss;
	owner.frame = frame;
	level.zarena_arena_hud_owner = owner;
	return owner;
}

arena_send_health( owner, percent )
{
	if ( !arena_owner_valid( owner ) || !arena_frame_valid( owner.frame ) ||
	     !isDefined( percent ) || ( !isInt( percent ) && !isFloat( percent ) ) ||
	     percent < 0 || percent > 100 || percent != percent )
		return false;
	players = getPlayers();
	if ( !isDefined( players ) )
		return true;
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		if ( !isDefined( p ) )
			continue;
		if ( !isDefined( p.zarena_arena_hud_owner ) || p.zarena_arena_hud_owner != owner ||
		     !isDefined( p.zarena_arena_hud_percent ) || p.zarena_arena_hud_percent != percent )
		{
			/* Fill first, then select/show the explicitly verified frame. */
			p setClientDvar( "3449", "" + percent );
			p setClientDvar( "3448", "" + owner.frame );
			p.zarena_arena_hud_owner = owner;
			p.zarena_arena_hud_percent = percent;
		}
	}
	return true;
}

publish_health( boss, frame )
{
	owner = arena_begin_health( boss, frame );
	if ( !isDefined( owner ) )
		return;
	while ( arena_owner_valid( owner ) )
	{
		percent = arena_percent( boss );
		if ( !isDefined( percent ) || !arena_send_health( owner, percent ) )
			break;
		wait 0.1;
	}
	arena_clear_health( owner );
}
