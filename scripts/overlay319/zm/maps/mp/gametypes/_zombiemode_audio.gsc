// Build1649370 Cortex aliases from localized_common_gametype_zm.
// Original subtitle/variant selection stays with the client's sound system.
// SPDX-License-Identifier: AGPL-3.0-or-later

intro_aliases( mapname )
{
	aliases = [];
	if ( mapname != "zm_asylum_sh" && mapname != "zm_factory_sh" &&
		mapname != "zm_prototype_sh" && mapname != "zm_sumpf_sh" )
		return aliases;
	for ( i = 1; i <= 3; i++ )
		aliases[ aliases.size ] = "crtx_" + mapname + "_intro_0" + i;
	return aliases;
}

// Called at spawn readiness, after the initial loadout has been selected.
// Keep the session across death/revive/respawn so the introduction plays once.
on_spawn()
{
	if ( isDefined( self.zm_audio_started ) || level.gameEnded )
		return;
	mapname = getDvar( "mapname" );
	aliases = intro_aliases( mapname );
	if ( aliases.size == 0 && mapname != "zm_theater_sh" )
		return;
	self.zm_audio_started = true;
	self.zm_audio_intro_done = false;
	self.zm_voice_until = 0;
	self.zm_voice_count = 0;
	self thread stop_on_end();
	self thread session( aliases );
}

session( aliases )
{
	self endon( "disconnect" );
	level endon( "end_game" );
	wait 1;
	if ( aliases.size > 0 )
		self play_line( aliases[ randomInt( aliases.size ) ] );
	self.zm_audio_intro_done = true;

	// Keep background lines occasional while giving the shared channel time
	// to finish a higher-priority announcement.
	theater = getDvar( "mapname" ) == "zm_theater_sh";
	for ( ;; )
	{
		if ( theater )
			wait( 24 + randomInt( 13 ) );
		else
			wait( 45 + randomInt( 31 ) );
		self thread background();
	}
}

can_react()
{
	return isDefined( self.zm_audio_intro_done ) && self.zm_audio_intro_done &&
		!level.gameEnded && isAlive( self ) &&
		( !isDefined( self.laststand ) || !self.laststand );
}

background()
{
	self endon( "disconnect" );
	level endon( "end_game" );
	if ( !self can_react() ||
		( level.zm_state != "round_active" && level.zm_state != "round_break" ) )
		return;
	alias = "crtx_backstory";
	if ( randomInt( 2 ) )
		alias = "crtx_taunt";
	deadline = getTime() + 5000;
	while ( getTime() < deadline &&
		( isDefined( self.zm_voice_alias ) || getTime() < self.zm_voice_until ) )
	{
		if ( !self can_react() ||
			( level.zm_state != "round_active" && level.zm_state != "round_break" ) )
			return;
		wait 0.1;
	}
	if ( self can_react() && !isDefined( self.zm_voice_alias ) &&
		getTime() >= self.zm_voice_until &&
		( level.zm_state == "round_active" || level.zm_state == "round_break" ) )
		self play_line( alias );
}

// Called only after the real wave budget has drained, not on the shared
// end_of_round notify (also used by abort, EMP and match cleanup).
round_complete()
{
	// The last ordinary wave enters the final round in this same frame.
	if ( level.zm_final_configured && level.zm_rounds_completed >= level.zm_round_limit )
		return;
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
		players[ i ] thread round_reaction();
}

round_reaction()
{
	self endon( "disconnect" );
	level endon( "end_game" );
	if ( self can_react() )
		self play_line( "crtx_reaction_round_end" );
}

power_switched_on()
{
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
		players[ i ] thread power_reaction();
}

power_reaction()
{
	self endon( "disconnect" );
	level endon( "end_game" );
	if ( !isDefined( self.zm_audio_started ) )
		return;

	alias = "crtx_reaction_power_on";
	// Let the current Cortex line finish so the switch cue is not lost.
	while ( !self.zm_audio_intro_done || isDefined( self.zm_voice_alias ) || getTime() < self.zm_voice_until )
	{
		if ( cortex_blocked( alias ) )
			return;
		wait 0.05;
	}
	self play_line( alias );
}

// Foxtrot's shipped aliases each contain three client-selected variants.
// Only successful actor creation in an ordinary wave announces its family.
// Extraction has its own portal signal line and one-time arrival warnings.
special_spawned( kind )
{
	if ( level.gameEnded || level.zm_state != "round_active" )
		return;
	if ( kind == "dog" )
	{
		// All three shipped hound variants share one cue per numbered round.
		// Reserve it when queued so later spawns cannot add another worker.
		if ( isDefined( level.zm_dog_voice_round ) && level.zm_dog_voice_round == level.round_number )
			return;
		level.zm_dog_voice_round = level.round_number;
		alias = "fx_zm_gen_dog_spawn";
	}
	else if ( kind == "heavy" )
	{
		// Both heavy templates and all three variants share one round cue.
		if ( isDefined( level.zm_heavy_voice_round ) && level.zm_heavy_voice_round == level.round_number )
			return;
		level.zm_heavy_voice_round = level.round_number;
		alias = "fx_zm_gen_jugg_spawn";
	}
	else
		return;
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
		players[ i ] thread special_reaction( alias );
}

special_reaction( alias )
{
	self endon( "disconnect" );
	level endon( "end_game" );
	level endon( "end_of_round" );
	level endon( "zm_phase_changed" );
	// Keep at most one pending cue per family per round. Wait for
	// the intro/Cortex/portal line, but never announce a stale previous phase.
	deadline = getTime() + 10000;
	while ( getTime() < deadline )
	{
		if ( isDefined( self.zm_escaped ) && self.zm_escaped )
			return;
		if ( self can_react() && !isDefined( self.zm_voice_alias ) &&
			getTime() >= self.zm_voice_until )
		{
			// The playback worker owns its full lifetime. Phase cancellation
			// applies only while queued, so it cannot strand a busy alias.
			self thread play_line( alias );
			return;
		}
		wait 0.05;
	}
}

// Final-round entry silences Cortex immediately, including an active line.
// The latch lasts for this map; later EMP/portal phases cannot restart him.
final_round_started()
{
	level.zm_cortex_silent = true;
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( !isDefined( player.zm_voice_alias ) || getSubStr( player.zm_voice_alias, 0, 5 ) != "crtx_" )
			continue;
		player notify( "zm_voice_interrupted" );
		player stopLocalSound( player.zm_voice_alias );
		player.zm_voice_alias = undefined;
		player.zm_voice_until = 0;
	}
}

cortex_blocked( alias )
{
	return isDefined( level.zm_cortex_silent ) && level.zm_cortex_silent &&
		getSubStr( alias, 0, 5 ) == "crtx_";
}

// Each traveler hears the shipped Foxtrot win variants during portal travel.
// Replace stale portal/enemy chatter without touching teammates' channels.
extraction_complete()
{
	self priority_line( "fx_zm_gen_win" );
}

// Phase cues replace ordinary chatter instead of disappearing on a busy channel.
priority_line( alias )
{
	if ( cortex_blocked( alias ) )
		return false;
	self notify( "zm_voice_interrupted" );
	if ( isDefined( self.zm_voice_alias ) )
		self stopLocalSound( self.zm_voice_alias );
	self.zm_voice_alias = undefined;
	self.zm_voice_until = 0;
	self play_line( alias );
}

play_line( alias )
{
	// Portal broadcasts call this worker directly, outside the intro session.
	self endon( "disconnect" );
	self endon( "zm_voice_interrupted" );
	level endon( "end_game" );
	if ( level.gameEnded || cortex_blocked( alias ) ||
		isDefined( self.zm_voice_alias ) || getTime() < self.zm_voice_until )
		return false;
	msec = int( tableLookup( "sound/soundlength.csv", 0, alias, 1 ) );
	if ( msec <= 0 )
	{
		codolPrintLn( "CoDOL zm audio: missing sound length for " + alias );
		return false;
	}
	self.zm_voice_alias = alias;
	self.zm_voice_until = getTime() + msec + 100;
	self.zm_voice_count++;
	self playLocalSound( alias );
	codolPrintLn( "CoDOL zm audio: " + alias + " length " + msec + " at " + getTime() );
	wait( msec / 1000.0 + 0.1 );
	// VM waits round to server frames and can wake before this millisecond
	// deadline (e.g. Sumpf's 4519 ms intro). Keep the channel busy until then.
	while ( getTime() < self.zm_voice_until )
		wait 0.05;
	self.zm_voice_alias = undefined;
	return true;
}

stop_on_end()
{
	self endon( "disconnect" );
	level waittill( "end_game" );
	if ( isDefined( self.zm_voice_alias ) )
		self stopLocalSound( self.zm_voice_alias );
	self.zm_voice_alias = undefined;
	self.zm_voice_until = 0;
}
