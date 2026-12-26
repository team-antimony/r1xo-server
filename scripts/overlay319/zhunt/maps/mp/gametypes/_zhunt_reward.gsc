// SPDX-License-Identifier: AGPL-3.0-or-later
// Crate identity follows original actor/event tables. Only a committed lobby
// receipt supplies the random content; disconnect/map travel cannot reroll it.
init()
{
	if ( level.zhunt_stage == 0 || !isDefined( game["zhunt_rewards"] ) )
		game["zhunt_rewards"] = [];
	level.zhunt_reward_serial = 0;
	level thread poll();
}

actorKilled( actor )
{
	if ( isDefined( actor.zhunt_reward_killed ) ) return;
	actor.zhunt_reward_killed = true;
	emit( actor, 0 );
}

partBroken( actor, part )
{
	if ( !isDefined( actor.zhunt_reward_parts ) ) actor.zhunt_reward_parts = [];
	if ( isDefined( actor.zhunt_reward_parts[part] ) ) return;
	actor.zhunt_reward_parts[part] = true;
	emit( actor, part );
}

emit( actor, part )
{
	if ( !isDefined( actor.zhunt_id ) ) return;
	id = int( actor.zhunt_id );
	found = false;
	for ( row = 0; row < 128; row++ )
	{
		chapter = tableLookupByRow( "mp/zhunt_zombie_item_reward.csv", row, 0 );
		if ( chapter == "" ) break;
		if ( int( chapter ) == level.zhunt_chapter &&
			int( tableLookupByRow( "mp/zhunt_zombie_item_reward.csv", row, 1 ) ) == id &&
			int( tableLookupByRow( "mp/zhunt_zombie_item_reward.csv", row, 3 ) ) == part )
			found = true;
	}
	if ( !found ) return;
	level.zhunt_reward_serial++;
	foreach ( player in level.players )
	{
		if ( !isDefined( player.zhunt ) ) continue;
		// Unbound native test bots have no account entitlement and must not
		// hold a human party in an ACK wait that can never be fulfilled.
		key = player codol_zhuntRewardOwner();
		if ( key == "" ) continue;
		if ( !isDefined( game["zhunt_rewards"][key] ) ) game["zhunt_rewards"][key] = [];
		r = spawnStruct();
		r.stage = level.zhunt_stage;
		r.event = level.zhunt_reward_serial;
		r.actor = id;
		r.part = part;
		r.acknowledged = false;
		r.drop = false;
		r.notified = false;
		r.token = player codol_zhuntRewardRequest( r.stage, r.event, id, part );
		r.retryAt = getTime() + 5000;
		list = game["zhunt_rewards"][key];
		list[list.size] = r;
		game["zhunt_rewards"][key] = list;
	}
}

poll()
{
	level endon( "zhunt_travel" );
	for ( ;; )
	{
		refresh();
		wait( 0.1 );
	}
}

refresh()
{
	foreach ( key in getArrayKeys( game["zhunt_rewards"] ) )
	{
		owner = undefined;
		foreach ( player in level.players )
			if ( player codol_zhuntRewardOwner() == key ) owner = player;
		foreach ( r in game["zhunt_rewards"][key] )
		{
			if ( r.stage != level.zhunt_stage || r.acknowledged ) continue;
			// The original owner key is sufficient to read an existing receipt
			// even after a disconnect. Only its owner can issue the same request.
			values = codol_zhuntRewardStatus( key, r.stage, r.event );
			if ( values.size != 13 )
			{
				if ( isDefined( owner ) && ( !isDefined( r.retryAt ) || getTime() >= r.retryAt ) )
				{
					r.retryAt = getTime() + 5000;
					r.token = owner codol_zhuntRewardRequest( r.stage, r.event, r.actor, r.part );
				}
				continue;
			}
			if ( values[0] != r.actor || values[1] != r.part ) continue;
			r.acknowledged = true;
			r.pool = values[2];
			r.entry = values[3];
			r.drop = r.entry != 0;
			r.kind = values[4];
			r.sku = values[5];
			r.product = values[6];
			r.item = values[7];
			r.days = values[8];
			r.quantity = values[9];
			r.conversion = values[10];
			r.stackable = values[11];
			r.convertedGP = values[12];
			if ( r.drop && isDefined( owner ) ) owner notify( "zhunt_reward_committed", r );
		}
	}
}

settleStage()
{
	// Lethal damage may issue killed before the last partBroken in the same
	// frame. Let that callback finish before sealing the stage's pending set.
	wait( 0.05 );
	refresh();
	return awaitAck( 0 );
}

awaitAck( timeout )
{
	deadline = getTime() + int( timeout * 1000 );
	for ( ;; )
	{
		refresh();
		pending = false;
		foreach ( key in getArrayKeys( game["zhunt_rewards"] ) )
			foreach ( r in game["zhunt_rewards"][key] )
				if ( r.stage == level.zhunt_stage && !r.acknowledged ) pending = true;
		if ( !pending ) return true;
		if ( getTime() >= deadline ) return false;
		wait( 0.1 );
	}
}

records()
{
	result = [];
	key = self codol_zhuntRewardOwner();
	if ( !isDefined( game["zhunt_rewards"][key] ) ) return result;
	foreach ( r in game["zhunt_rewards"][key] )
		if ( r.stage == level.zhunt_stage ) result[result.size] = r;
	return result;
}

stageEligible()
{
	foreach ( r in self records() )
		if ( r.acknowledged && r.drop && r.part == 0 && ( r.actor == 5001 || r.actor == 5002 ) ) return true;
	return false;
}

// The original lobby opens at most ten cards, and consumes the DDL list once.
// Account entitlements remain complete even when more than ten rare drops were
// earned. Keep the seven chapter Boss/part cards ahead of incidental drops.
publishAAR( finalAttempt )
{
	if ( isDefined( self.zhunt_reward_aar_published ) ) return true;
	key = self codol_zhuntRewardOwner();
	index = 0;
	if ( isDefined( game["zhunt_rewards"][key] ) )
	{
		for ( bossPass = 1; bossPass >= 0; bossPass-- )
			foreach ( r in game["zhunt_rewards"][key] )
			{
				boss = r.actor == 5001 || r.actor == 5002;
				if ( !r.acknowledged || !r.drop || boss != bossPass || index >= 10 ) continue;
				if ( !self codol_zhuntRewardAAR( index, r.stage, r.event ) )
				{
					if ( !isDefined( finalAttempt ) || !finalAttempt ) return false;
					// Only a display card is missing. Its grant was already committed.
					codolPrintLn( "CoDOL zhunt: committed card unavailable stage=" + r.stage + " event=" + r.event );
					continue;
				}
				index++;
			}
	}
	self.zhunt_reward_aar_published = true;
	return true;
}
