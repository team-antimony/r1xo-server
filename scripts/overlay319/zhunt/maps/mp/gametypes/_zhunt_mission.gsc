// SPDX-License-Identifier: AGPL-3.0-or-later
// Shared chapter task state. Map scripts own route entities and completion
// conditions; this module owns the single authoritative progress/completion.

init()
{
	level.zhunt_tasks = [];
	level.zhunt_task = undefined;
	level.zhunt_task_serial = 0;
}

add( id, kind, text, origin, icon )
{
	if ( isDefined( level.zhunt_tasks[id] ) )
	{
		codolPrintLn( "CoDOL zhunt: duplicate task " + id );
		return undefined;
	}
	task = spawnStruct();
	task.id = id;
	task.kind = kind;
	task.text = text;
	task.origin = origin;
	task.icon = icon;
	task.state = "pending";
	task.percent = 0;
	task.elapsed_ms = 0;
	task.duration_ms = 0;
	task.running = false;
	level.zhunt_tasks[id] = task;
	return task;
}

begin( id )
{
	if ( level.gameEnded || !isDefined( level.zhunt_tasks[id] ) )
		return false;
	task = level.zhunt_tasks[id];
	if ( task.state != "pending" )
		return false;
	if ( isDefined( level.zhunt_task ) && level.zhunt_task.state == "active" )
		return false;
	level.zhunt_task_serial++;
	task.serial = level.zhunt_task_serial;
	task.state = "active";
	task.started_at = getTime();
	task.updated_at = task.started_at;
	level.zhunt_task = task;
	maps\mp\gametypes\_zhunt_hud::setProgress( task.kind, 0, false );
	maps\mp\gametypes\_zhunt_hud::setObjective( task.text, task.icon, task.origin );
	level notify( "zhunt_task_started", task.id );
	return true;
}

// A defence starts only after its map-specific interaction succeeds. Time is
// accumulated while running, allowing the original node's pause rule to be
// applied without restarting the entire task or rewarding it a second time.
startProgress( durationSeconds )
{
	if ( !isDefined( level.zhunt_task ) || level.zhunt_task.state != "active" || durationSeconds <= 0 )
		return false;
	task = level.zhunt_task;
	if ( task.duration_ms > 0 )
		return false;
	task.duration_ms = int( durationSeconds * 1000 );
	task.updated_at = getTime();
	task.running = true;
	maps\mp\gametypes\_zhunt_hud::setProgress( task.kind, 0, true );
	return true;
}

setRunning( running )
{
	if ( !isDefined( level.zhunt_task ) || level.zhunt_task.state != "active" )
		return;
	tick();
	level.zhunt_task.running = running;
	level.zhunt_task.updated_at = getTime();
	maps\mp\gametypes\_zhunt_hud::setProgress( level.zhunt_task.kind, level.zhunt_task.percent, true );
	if ( level.zhunt_task.kind == "domination" )
		maps\mp\gametypes\_zhunt_hud::setProgressState( running );
}

tick()
{
	if ( level.gameEnded || !isDefined( level.zhunt_task ) || level.zhunt_task.state != "active" )
		return false;
	task = level.zhunt_task;
	now = getTime();
	if ( task.running && task.duration_ms > 0 )
		task.elapsed_ms = min( task.duration_ms, task.elapsed_ms + max( 0, now - task.updated_at ) );
	task.updated_at = now;
	if ( task.duration_ms <= 0 )
		return false;
	percent = int( task.elapsed_ms * 100 / task.duration_ms );
	if ( percent != task.percent )
	{
		if ( isDefined( level.zhunt_progressDialogue ) )
			[[level.zhunt_progressDialogue]]( task, task.percent, percent );
		task.percent = percent;
		maps\mp\gametypes\_zhunt_hud::setProgress( task.kind, percent, true );
	}
	return task.elapsed_ms >= task.duration_ms;
}

complete( id )
{
	if ( level.gameEnded || !isDefined( level.zhunt_task ) )
		return false;
	task = level.zhunt_task;
	if ( task.id != id || task.state != "active" )
		return false;
	task.state = "complete";
	task.running = false;
	task.completed_at = getTime();
	maps\mp\gametypes\_zhunt_hud::setProgress( task.kind, task.percent, false );
	// Reward and route handlers receive this only on the first completion.
	level notify( "zhunt_task_completed", task.id );
	return true;
}

cancel()
{
	if ( !isDefined( level.zhunt_task ) || level.zhunt_task.state != "active" )
		return;
	task = level.zhunt_task;
	task.state = "cancelled";
	task.running = false;
	maps\mp\gametypes\_zhunt_hud::setProgress( task.kind, task.percent, false );
	level notify( "zhunt_task_cancelled", task.id );
}
