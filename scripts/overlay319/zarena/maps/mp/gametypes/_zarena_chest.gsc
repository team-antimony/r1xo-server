precache()
{
	precacheMpAnim( "za_island_treasure_chest_open" );
	level.zarena_chest_fx = loadFX( "zombie/island/fx_zi_treasure_chest" );
}

watch_use()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	/* One watcher per key: +actionslot 5 spends the gold key, +activate (E) the
	 * silver one. Both land in try_open(kind); the once-per-wave guard there
	 * keeps a second press from double-opening. +frag would also throw a frag
	 * grenade, which is why the silver key is on the use key. */
	self thread watch_key( "+actionslot 5", "zarena_gold_chest_pressed", 0 );
	self thread watch_key( "+activate", "zarena_silver_chest_pressed", 1 );
}

watch_key( command, notification, kind )
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	self notifyOnPlayerCommand( notification, command );
	for ( ;; )
	{
		self waittill( notification );
		self try_open( kind );
	}
}

try_open( kind )
{
	// Both key kinds use the same durable inventory authority.
	if ( codol_zarenaGoldChestStatus( 0, 0, kind ) != 1 )
		return;
	if ( level.gameEnded ||
	     level.zarena_region != "cavern" || level.zarena_wave_active ||
	     !isDefined( level.zarena_chest_ready_until ) || getTime() + 3000 >= level.zarena_chest_ready_until ||
	     isDefined( level.zarena_chest_pending ) || !isAlive( self ) || self.laststand )
		return;
	// The ready phase belongs to the upcoming wave, including wave 9 just
	// after the cave transfer and wave 12 before the fortress transfer.
	wave = level.zarena_current_wave + 1;
	if ( wave < 9 || wave > 12 || ( isDefined( level.zarena_chest_last_wave ) && level.zarena_chest_last_wave == wave ) )
		return;
	c = closest_chest( self.origin );
	if ( c < 1 )
		return;
	chest_model = getEnt( "za_island_cavern_chest_" + c, "targetname" );
	ready_until = level.zarena_chest_ready_until;
	level.zarena_chest_pending = true;
	result = self codol_zarenaGoldChest( wave, c, true, kind );
	level thread finish_open( self, chest_model, wave, c, ready_until, kind, result );
}

// No wait in payout: the accepted outcome and reward share one VM turn.
payout( player, chest_model, wave, chest )
{
	boss = undefined;
	if ( randomInt( 100 ) >= 80 )
		boss = maps\mp\animscripts\zarena_wraith::stage( 20 * maps\mp\gametypes\_zarena_pve::health_for_wave( wave ) );
	if ( !isDefined( boss ) || !maps\mp\animscripts\zarena_wraith::reveal( boss ) )
	{
		clear_staged_boss( boss );
		player.score = player.score + 8000;
	}
	level.zarena_chest_last_wave = wave;
	if ( !isDefined( level.zarena_opened_chests ) )
		level.zarena_opened_chests = [];
	level.zarena_opened_chests[ chest ] = true;
	chest_model scriptModelPlayAnim( "za_island_treasure_chest_open" );
	if ( level.zarena_chest_fx > 0 )
		playFX( level.zarena_chest_fx, chest_model.origin );
}

closest_chest( origin )
{
	points = [];
	points[ 1 ] = ( -3356, -416, 520 );
	points[ 2 ] = ( -3680, 520, 504 );
	points[ 3 ] = ( -4296, 8, 536 );
	best = 0;
	best_dist = 96 * 96;
	for ( i = 1; i <= 3; i++ )
	{
		if ( isDefined( level.zarena_opened_chests ) && isDefined( level.zarena_opened_chests[ i ] ) )
			continue;
		model = getEnt( "za_island_cavern_chest_" + i, "targetname" );
		if ( !isDefined( model ) || !bulletTracePassed( origin + ( 0, 0, 40 ), points[ i ], false, model ) )
			continue;
		d = distanceSquared( origin, points[ i ] );
		if ( d <= best_dist )
		{
			best = i;
			best_dist = d;
		}
	}
	return best;
}

can_reveal( player, chest_model, wave, ready_until )
{
	return !level.gameEnded && level.zarena_region == "cavern" && !level.zarena_wave_active &&
	       level.zarena_current_wave + 1 == wave && isDefined( level.zarena_chest_ready_until ) &&
	       level.zarena_chest_ready_until == ready_until && getTime() < ready_until &&
	       isDefined( chest_model ) && isDefined( player ) && isAlive( player ) && !player.laststand;
}

clear_staged_boss( boss )
{
	if ( isDefined( boss ) && isAlive( boss ) && isDefined( boss.zarena_wraith_staged ) && boss.zarena_wraith_staged )
	{
		boss setCanDamage( true );
		boss doDamage( boss.health + 100, boss.origin );
	}
}

finish_open( player, chest_model, wave, chest, ready_until, kind, result )
{
	// Level-owned: disconnect/end/region change must still latch a no-reveal
	// outcome. Unknown replies poll the same operation, never debit again.
	while ( result == 0 || result == -3 )
	{
		if ( !can_reveal( player, chest_model, wave, ready_until ) )
			break;
		wait 0.1;
		result = codol_zarenaGoldChestStatus( wave, chest, kind );
	}
	if ( result == 1 && can_reveal( player, chest_model, wave, ready_until ) &&
	     codol_zarenaGoldChestOutcome( wave, chest, 1 ) )
		payout( player, chest_model, wave, chest );
	else if ( result == 1 || result == 0 || result == -3 )
		codol_zarenaGoldChestOutcome( wave, chest, 2 );
	level.zarena_chest_pending = undefined;
}
