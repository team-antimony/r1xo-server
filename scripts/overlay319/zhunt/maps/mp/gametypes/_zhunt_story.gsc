// SPDX-License-Identifier: AGPL-3.0-or-later
// Chapter scripts enqueue original row IDs; this service serializes dialogue
// for every listener using the original alias length and the row pause.
init()
{
	level.zhunt_dialogue = [];
	level.zhunt_dialogue_seen = [];
	level thread worker();
}

bindRecorders()
{
	triggers = getEntArray( "trigger_use_touch", "classname" );
	if ( !isDefined( triggers ) )
		return;
	foreach ( trigger in triggers )
	{
		if ( !isDefined( trigger.script_noteworthy ) || trigger.script_noteworthy != "vo_player" ||
			!isDefined( trigger.targetname ) || !soundExists( trigger.targetname ) )
			continue;
		trigger setCursorHint( "HINT_NOICON" );
		trigger setHintString( &"MP_PLAY_TAPE_VO" );
		trigger thread listenAtRecorder( trigger.targetname );
	}
}

listenAtRecorder( alias )
{
	self endon( "death" );
	level endon( "game_ended" );
	level endon( "zhunt_travel" );
	msec = int( tableLookup( "sound/soundlength.csv", 0, alias, 1 ) );
	if ( msec <= 0 ) msec = 2000;
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) || !isPlayer( player ) || player.sessionstate != "playing" || !isAlive( player ) )
			continue;
		if ( isDefined( player.zhunt_recorder_until ) && player.zhunt_recorder_until > getTime() )
			continue;
		player.zhunt_recorder_until = getTime() + msec;
		player playLocalSound( alias );
	}
}

queue( rows )
{
	sequence = strTok( rows, "|" );
	// The VM enumerates array keys in reverse insertion order with foreach.
	for ( i = 0; i < sequence.size; i++ )
	{
		row = sequence[i];
		if ( isDefined( level.zhunt_dialogue_seen[row] ) )
			continue;
		level.zhunt_dialogue_seen[row] = true;
		level.zhunt_dialogue[level.zhunt_dialogue.size] = row;
	}
}

// A chapter checkpoint can retire unheard chatter. The currently playing
// line keeps its full duration. Defined rows stay deduplicated after a skip.
discardPending( rows )
{
	foreach ( row in strTok( rows, "|" ) )
		if ( isDefined( level.zhunt_dialogue_seen[row] ) )
			level.zhunt_dialogue_seen[row] = false;
}

worker()
{
	level endon( "game_ended" );
	level endon( "zhunt_travel" );
	index = 0;
	while ( !level.gameEnded && !level.zhunt_travelling )
	{
		if ( index >= level.zhunt_dialogue.size )
		{
			wait( 0.1 );
			continue;
		}
		row = level.zhunt_dialogue[index];
		index++;
		if ( !level.zhunt_dialogue_seen[row] ) continue;
		level notify( "zhunt_dialogue_started_" + row );
		playLine( row );
		level notify( "zhunt_dialogue_finished_" + row );
		wait( float( tableLookup( level.zhunt_story_table, 0, row, 3 ) ) );
	}
}

playLine( row )
{
	alias = tableLookup( level.zhunt_story_table, 0, row, 2 );
	if ( alias == "" || !soundExists( alias ) )
	{
		codolPrintLn( "CoDOL zhunt: dialogue alias unavailable: " + alias );
		return;
	}
	msec = int( tableLookup( "sound/soundlength.csv", 0, alias, 1 ) );
	if ( msec <= 0 ) msec = 2000; // Same fallback as native playSound completion.
	foreach ( player in level.players )
	{
		player maps\mp\gametypes\_zhunt_hud::setSpeaker( int( row ), true );
		player playLocalSound( alias );
	}
	wait( msec / 1000.0 );
	foreach ( player in level.players )
		player maps\mp\gametypes\_zhunt_hud::setSpeaker( 0, false );
}
