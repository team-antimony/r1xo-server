// SPDX-License-Identifier: AGPL-3.0-or-later
// Retail native overhead hit bars (entityState+0xa4 -> client 0x52bb60) and
// Chapter One kill counter. The upper boss panel owns boss health and parts.

showKillCount()
{
	if ( level.gameEnded || level.zhunt_travelling || level.zhunt_stage_finished )
		return;

	now = getTime();
	if ( isDefined( self.zhunt_kill_counter ) && !isDefined( self.zhunt_kill_counter.hud ) )
		self.zhunt_kill_counter = undefined;
	if ( !isDefined( self.zhunt_kill_counter ) )
	{
		counter = spawnStruct();
		counter.count = 0;
		counter.last_kill = now;
		counter.hud = newClientHudElem( self );
		counter.hud.horzAlign = "center";
		counter.hud.vertAlign = "middle";
		counter.hud.alignX = "center";
		counter.hud.alignY = "middle";
		counter.hud.x = -44;
		counter.hud.y = -57;
		counter.hud.font = "big";
		counter.hud.fontScale = 1;
		counter.hud.foreground = true;
		counter.hud.hidewheninmenu = true;
		counter.hud.archived = false;
		// Use a single precached label + numeric value instead of setText(loc, count).
		// Parameterized setText registers a permanent CS_LOCALIZED_STRINGS entry for
		// every distinct count value ("ZHUNT_KILL_COUNTER?955") and crashes the
		// worker with Invalid CoDOL asset configstring 327 in long high-kill matches.
		counter.hud.label = &"ZHUNT_KILL_COUNTER";
		self.zhunt_kill_counter = counter;
	}
	counter = self.zhunt_kill_counter;
	if ( !isDefined( counter.hud ) )
		return;
	if ( now - counter.last_kill >= 2000 )
		counter.count = 0;
	counter.count++;
	counter.last_kill = now;
	counter.hud setValue( counter.count );
	counter.hud fadeOverTime( 0.05 );
	counter.hud.alpha = 1;
	self notify( "zhunt_kill_counter" );
	self thread fadeKillCount( counter.hud );
}

fadeKillCount( hud )
{
	self endon( "disconnect" );
	self endon( "zhunt_kill_counter" );
	wait( 1.75 );
	if ( !isDefined( hud ) )
	{
		self clearKillCount();
		return;
	}
	hud fadeOverTime( 0.25 );
	hud.alpha = 0;
	wait( 0.25 );
	self clearKillCount();
}

clearKillCount()
{
	if ( !isDefined( self.zhunt_kill_counter ) )
		return;
	if ( isDefined( self.zhunt_kill_counter.hud ) )
		self.zhunt_kill_counter.hud destroy();
	self.zhunt_kill_counter = undefined;
	self notify( "zhunt_kill_counter" );
}

showHit( target )
{
	if ( level.gameEnded || level.zhunt_travelling || level.zhunt_stage_finished )
		return;
	if ( !isDefined( target ) || target.health <= 0 || !isDefined( target.zhunt_maxhp ) || target.zhunt_maxhp <= 0 )
		return;

	slot = self getEntityNumber();
	if ( slot < 0 )
		return;

	now = getTime();
	if ( !isDefined( target.zhunt_hp_expires ) )
		target.zhunt_hp_expires = [];
	target.zhunt_hp_expires[slot] = now + 1100;

	if ( !isDefined( level.zhunt_hp_targets ) )
		level.zhunt_hp_targets = [];
	if ( !isDefined( target.zhunt_hp_tracked ) )
	{
		target.zhunt_hp_tracked = true;
		level.zhunt_hp_targets[level.zhunt_hp_targets.size] = target;
	}

	syncTargetBar( target, now );
	startWatchBars();
}

startWatchBars()
{
	if ( isDefined( level.zhunt_hp_watching ) && level.zhunt_hp_watching )
		return;
	level.zhunt_hp_watching = true;
	level thread watchBars();
}

watchBars()
{
	while ( !level.gameEnded && !level.zhunt_travelling && !level.zhunt_stage_finished &&
	        isDefined( level.zhunt_hp_targets ) && level.zhunt_hp_targets.size > 0 )
	{
		wait( 0.05 );
		now = getTime();
		retained = [];
		foreach ( target in level.zhunt_hp_targets )
		{
			if ( syncTargetBar( target, now ) )
				retained[retained.size] = target;
		}
		level.zhunt_hp_targets = retained;
	}
	clearAllBars();
	level.zhunt_hp_watching = false;
}

syncTargetBar( target, now )
{
	if ( !isDefined( target ) || target.health <= 0 || !isDefined( target.zhunt_maxhp ) || target.zhunt_maxhp <= 0 )
	{
		clearDeadTarget( target );
		return false;
	}
	mask = 0;
	allViewers = false;
	active = [];
	if ( isDefined( target.zhunt_hp_expires ) )
	{
		foreach ( player in level.players )
		{
			slot = player getEntityNumber();
			if ( isDefined( target.zhunt_hp_expires[slot] ) && now < target.zhunt_hp_expires[slot] )
			{
				active[slot] = target.zhunt_hp_expires[slot];
				if ( slot >= 0 && slot < 7 )
					mask = mask | ( 1 << slot );
				else
					allViewers = true;
			}
		}
	}
	target.zhunt_hp_expires = active;
	if ( !allViewers && mask == 0 )
	{
		clearDeadTarget( target );
		return false;
	}
	if ( allViewers )
		target codol_setZhuntHealthBar( target.health, target.zhunt_maxhp, -1 );
	else
		target codol_setZhuntHealthBar( target.health, target.zhunt_maxhp, mask );
	return true;
}

clearDeadTarget( target )
{
	if ( !isDefined( target ) )
		return;
	target codol_setZhuntHealthBar( 0, 0, 0 );
	target.zhunt_hp_tracked = undefined;
	target.zhunt_hp_expires = undefined;
}

clearAllBars()
{
	if ( !isDefined( level.zhunt_hp_targets ) )
		return;
	foreach ( target in level.zhunt_hp_targets )
		clearDeadTarget( target );
	level.zhunt_hp_targets = [];
}
