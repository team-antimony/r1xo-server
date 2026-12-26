// Zombie Arena announcer: the shared ZA_M1_ voice bank.
//
// The map ships a complete announcer voice set -- 91 aliases prefixed ZA_M1_ /
// ZA_m1_ -- in localized_code_post_gfx_mp.ff.zone. That zone is in the STARTUP
// mount group (CODOL_LoadStartupArchives), so it is resident for every asset
// category including zarena; no map-specific mount is needed.
//
// The set, by the event it belongs to:
//
//   OPENING
//     ZA_M1_welcome_coliseum        Coliseum greeting
//     ZA_M1_match_start1/2/4        the match call ("战士们，欢迎来到惊魂丧尸岛")
//     ZA_m1_the_island2/3           the island itself
//     ZA_M1_prepare_players_recruit1/2   per-difficulty prepare lines
//     ZA_M1_prepare_players_veteran1/3
//     ZA_M1_prepare_players_hero2
//
//   WAVE FLOW
//     ZA_M1_countdown1/3/5          wave countdown
//     ZA_M1_lanes_open1/3/5         a spawn lane opening
//     ZA_M1_open_everything         all lanes
//     ZA_M1_turn_heat_up_01         escalation
//     ZA_M1_downtime_filler2/4/6/7/9   between-wave filler
//     ZA_M1_skill_upgrade1/5/6      skill tier reached
//     ZA_m1_ultimate_recharge_1     ultimate recharging
//     ZA_m1_ultimate_tank / _support
//
// ZA_M1_keep_gun_fed, infinite_ammo and rocketmans_not_good belong to
// Coliseum restock, pickup and EXO events.
//
//   TEAM STATE
//     ZA_M1_team_downed2/4          a teammate went down
//     ZA_M1_team_dead1/3            the team is dead
//     ZA_M1_gladiator_down          the player is down
//
//   REGIONS
//     ZA_m1_area_transition_cavern
//     ZA_m1_area_transition_fort
//     ZA_m1_fort_capture / _fort_siege
//
//   BOSSES
//     ZA_m1_kraken_intro2/3, _breath1, _cannons, _rocks1/2, _swipe
//     ZA_m1_pirate_intro2, _chest, _powers_1
//     ZA_M1_boss_intro2/3, ZA_M1_boss_special_attack1
//     ZA_m1_boss_firewave2
//     ZA_m1_hammer_twins, ZA_m1_blunderbuss_punch_1, ZA_m1_nightmare_bug_1
//     ZA_M1_transform_flier
//
//   RANDOM EVENTS (ZA_m1_re_*)
//     cavein1, crawlers, eclipse2, elecriver2, fog2, lava2, monkey2,
//     quicksand, rain2, teleporting1, tunnels1
//     plus the ZA_M1_re_* variants: darkness, lava1, panels2, smoke2, weapons2
//
//   FLAVOUR
//     ZA_m1_zombie_artillery_1, ZA_m1_zombie_sunscreen_1, ZA_m1_socked_long_1,
//     ZA_m1_good_pistols_1, ZA_m1_get_loud_1, ZA_m1_gambler_lucky
//
//   OUTCOME
//     ZA_m1_victory_recruit2 / _veteran2 / _hero2
//     ZA_m1_defeat2/3, ZA_m1_defeat_this_round
//
// Every name below is verified present in that zone. The module never invents
// a name: safe_line() checks soundExists() first, so a missing alias logs and
// is skipped instead of ending the calling thread.
// SPDX-License-Identifier: AGPL-3.0-or-later

/* One announcer line to one player. */
announce( player, alias )
{
	if ( !isDefined( player ) || !isDefined( alias ) || alias == "" )
		return false;
	if ( !soundExists( alias ) )
	{
		codolprintln( "CoDOL zarena announcer: missing alias " + alias );
		return false;
	}
	player playLocalSound( alias );
	// Event lines yield to an announcement that is already playing.
	length = codol_soundlength( alias );
	if ( !isDefined( length ) || length <= 0 )
		length = 2000;
	level.zarena_voice_until = getTime() + length + 400;
	return true;
}

voice_busy()
{
	return isDefined( level.zarena_voice_until ) && getTime() < level.zarena_voice_until;
}

/* One line to every live player. Announcer calls are match-wide, not per seat,
 * so this is the form every event below uses. */
announce_all( alias )
{
	players = getPlayers();
	if ( !isDefined( players ) )
		return;
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( isDefined( player ) && isAlive( player ) )
			announce( player, alias );
	}
}

/* One line to one player, then WAIT OUT ITS REAL LENGTH. The engine's own
 * soundlength.csv table (read by the codol_soundlength builtin, the same
 * lookup C1's 0x73d250 makes) says how long the alias plays; the fixed gaps
 * this module used before cut the island reading mid-sentence. The 0.4 s
 * margin clears the clip's decaying tail before the next line starts. */
announce_wait( player, alias )
{
	announce_wait_min( player, alias, 3000 );
}

/* announce_wait with an explicit floor: aliases the soundlength table does
   not list answer the engine's 2000 ms default, which would cut a long
   reading; min_ms is the spoken content's own lower bound. */
announce_wait_min( player, alias, min_ms )
{
	announce( player, alias );
	length = codol_soundlength( alias );
	if ( !isDefined( length ) || length < min_ms )
		length = min_ms;
	wait( length / 1000.0 + 0.4 );
}

/* One line to every live player, then wait out its real length. The event cues
 * below are multi-line sequences; without the wait each new playLocalSound
 * replaces the line still playing and the host audibly skips half of it. */
announce_all_wait( alias )
{
	announce_all( alias );
	length = codol_soundlength( alias );
	if ( !isDefined( length ) || length <= 0 )
		length = 3000;
	wait( length / 1000.0 + 0.4 );
}

/* The crowd reaction. crowd_cheer is the shipped arena crowd alias
 * (soundlength 4318 ms); retail answers the hype lines with it. */
cheer()
{
	players = getPlayers();
	if ( !isDefined( players ) )
		return false;
	if ( !soundExists( "crowd_cheer" ) )
	{
		codolprintln( "CoDOL zarena announcer: missing alias crowd_cheer" );
		return false;
	}
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( isDefined( player ) && isAlive( player ) )
			player playLocalSound( "crowd_cheer" );
	}
	return true;
}

/* ------------------------------------------------------------- opening */

coliseum_lane_line()
{
	// The recordings give the number of routes. The HUD identifies the doors.
	return "ZA_M1_lanes_open" + level.zarena_coliseum_open_lanes.size;
}

coliseum_lanes()
{
	announce_all( coliseum_lane_line() );
}

// Leave room for both lines before the next alarm. In short intermissions
// only the voice starts earlier. Both menus still open at five seconds.
coliseum_skill_lanes( wave, ready )
{
	level endon( "zarena_end_game" );
	upgrade = "ZA_M1_skill_upgrade5";
	upgrade_ms = coliseum_clip_ms( upgrade );
	duration = upgrade_ms + coliseum_clip_ms( coliseum_lane_line() );
	delay = min( 5000, 5000 + ready * 1000 - duration );
	if ( delay > 0 )
		wait( delay / 1000.0 );
	if ( level.gameEnded || level.zarena_coliseum_pending_wave != wave || level.zarena_wave_active )
		return;
	announce_all( upgrade );
	wait( upgrade_ms / 1000.0 );
	if ( !level.gameEnded && level.zarena_coliseum_pending_wave == wave && !level.zarena_wave_active )
		coliseum_lanes();
}

// A short-lived reaction may wait for the speaker, but cannot escape its wave.
coliseum_offer( alias, wave, delay, patience )
{
	level endon( "zarena_end_game" );
	level endon( "za_pickups_stop" );
	if ( delay > 0 )
		wait( delay );
	deadline = getTime() + patience * 1000;
	while ( voice_busy() && getTime() < deadline )
		wait 0.05;
	if ( level.gameEnded || !level.zarena_wave_active || level.zarena_current_wave != wave || voice_busy() )
		return;
	if ( alias == "ZA_m1_powerup_start4" && !isDefined( level.za_pickups[ 0 ] ) )
		return;
	announce_all( alias );
}

coliseum_ultimate( id )
{
	if ( !level.zarena_wave_active )
		return;
	lines = [];
	lines[ 7 ] = "ZA_m1_ultimate_sniper";
	lines[ 107 ] = "ZA_m1_ultimate_support";
	lines[ 207 ] = "ZA_m1_ultimate_tank";
	lines[ 307 ] = "ZA_m1_ultimate_rampager";
	if ( isDefined( lines[ id ] ) )
		level thread coliseum_offer( lines[ id ], level.zarena_current_wave, 0.35, 3 );
}

// A player may sign during the welcome or the gate preview. Let the
// scheduled calls finish before confirming their choice privately.
coliseum_pact()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	level endon( "za_pickups_stop" );
	while ( !isDefined( level.zarena_wave_active ) || !level.zarena_wave_active || voice_busy() )
		wait 0.1;
	if ( isAlive( self ) && !level.gameEnded )
		announce( self, "ZA_m1_gambler_chosen" );
}

// Only the longer hero intermission has room for the full commentary set.
coliseum_break( wave )
{
	level endon( "zarena_end_game" );
	if ( level.zarena_round_table != "hero" )
	{
		wait 0.25;
		if ( !level.gameEnded && level.zarena_current_wave == wave && !voice_busy() )
		{
			if ( wave % 2 == 0 )
				announce_all( "ZA_M1_downtime_filler2" );
			else
				announce_all( "ZA_M1_downtime_filler7" );
		}
		return;
	}
	wait 3;
	if ( level.gameEnded || level.zarena_current_wave != wave || voice_busy() )
		return;
	if ( wave == 1 )
		announce_all( "ZA_M1_downtime_filler9" );
	else
		downtime( wave );
}

// Reserve the clip and its 400 ms tail, rounded up to one 20 Hz tick.
coliseum_clip_ms( alias )
{
	length = codol_soundlength( alias );
	if ( !isDefined( length ) || length <= 0 )
		length = 2000;
	return int( ( length + 400 + 49 ) / 50 ) * 50;
}

coliseum_ready( ready )
{
	duration = coliseum_clip_ms( "ZA_M1_welcome_coliseum" ) + coliseum_clip_ms( coliseum_lane_line() );
	return int( max( ready, int( ( duration + 999 ) / 1000 ) ) );
}

coliseum_opening( deadline )
{
	level endon( "zarena_end_game" );
	if ( !isDefined( level.za_welcomed ) )
	{
		// A spawn without the lift still needs the welcome.
		welcome = "ZA_M1_welcome_coliseum";
		announce_all( welcome );
		wait( coliseum_clip_ms( welcome ) / 1000.0 );
	}
	else
	{
		// Leave the end of the gate call clear of the five spoken numbers
		// and, on Hero, the earlier panel lift. Reserve 100 ms of tail.
		gate_at = deadline - 5000 - coliseum_clip_ms( coliseum_lane_line() ) + 300;
		if ( level.zarena_round_table == "hero" )
			gate_at -= 2000;
		// The fireworks start immediately on return to first person.
		wait 0.6;
		if ( level.gameEnded || level.zarena_coliseum_pending_wave != 1 )
			return;
		prepare = prepare_line();
		if ( level.zarena_difficulty == 0 )
			prepare = "ZA_M1_prepare_players_recruit2";
		if ( getTime() + coliseum_clip_ms( prepare ) - 300 <= gate_at )
			announce_all( prepare );
		if ( getTime() < gate_at )
			wait( ( gate_at - getTime() ) / 1000.0 );
	}
	if ( level.gameEnded || level.zarena_coliseum_pending_wave != 1 )
		return;
	coliseum_lanes();
	// The digit recordings include long tails. Trigger on the absolute HUD
	// ticks so a late wake cannot shift the remaining numbers or wave start.
	first_tick = deadline - 5000;
	if ( getTime() + coliseum_clip_ms( coliseum_lane_line() ) - 300 <= first_tick )
	{
		for ( digit = 5; digit > 0; digit-- )
		{
			tick = deadline - digit * 1000;
			if ( getTime() < tick )
				wait( ( tick - getTime() ) / 1000.0 );
			if ( level.gameEnded || level.zarena_coliseum_pending_wave != 1 )
				return;
			announce_all( "ZA_M1_countdown" + digit );
		}
	}

	// Keep the channel clear for the wave warning and the panel sound.
	// Hero raises the panels before the countdown, other tiers at zero.
	warning = max( coliseum_clip_ms( "alarm_01" ), coliseum_clip_ms( "zm_swarm_start" ) );
	start = deadline + max( warning, coliseum_clip_ms( "zmb_panel_up" ) );
	level.zarena_voice_until = start + 50;
	delay = start - getTime();
	if ( delay > 0 )
		wait( delay / 1000.0 );
	if ( !level.gameEnded && level.zarena_current_wave == 1 && level.zarena_wave_active )
		wave_start( 1 );
}

/* The match opening. `ZA_M1_match_start1` is the call the user identified
 * ("战士们，欢迎来到惊魂丧尸岛"); `ZA_m1_the_island2` names the island after it.
 * The difficulty tier picks the prepare line, which is the shipped split. */
opening( player )
{
	announce( player, "ZA_M1_match_start1" );
	wait( 1.2 );
	announce( player, "ZA_m1_the_island2" );
	wait( 1.0 );
	announce( player, prepare_line() );
}

prepare_line()
{
	if ( level.zarena_difficulty == 2 )
		return "ZA_M1_prepare_players_hero2";
	if ( level.zarena_difficulty == 1 )
		return "ZA_M1_prepare_players_veteran1";
	return "ZA_M1_prepare_players_recruit1";
}

/* ------------------------------------------------------------- wave flow */

/* The countdown before a wave goes live. The shipped set has all five
 * readings (ZA_M1_countdown1..5, verified in localized_code_post_gfx_mp) and
 * zarena_ready_announcer reads them one per second in step with the HUD's
 * ticking deadline -- the retail host counts the full five. */
countdown_5() { return announce_all( "ZA_M1_countdown5" ); }
countdown_4() { return announce_all( "ZA_M1_countdown4" ); }
countdown_3() { return announce_all( "ZA_M1_countdown3" ); }
countdown_2() { return announce_all( "ZA_M1_countdown2" ); }
countdown_1() { return announce_all( "ZA_M1_countdown1" ); }

countdown( wave )
{
	if ( wave % 3 == 0 )
		return countdown_5();
	if ( wave % 3 == 2 )
		return countdown_3();
	return countdown_1();
}

/* The wave-start call. The retail host reads "let battle begin" the moment the
 * warning sting ends (the user: "波次开始会说战斗开始"). ZA_M1_match_start4 is
 * that reading: soundlength.csv gives 3108 ms and the shipped file
 * (za_m1_let_battle_begin_01.mp3) matches to the millisecond.
 *
 * The crowd answers the call, on its own thread so the wave loop keeps its
 * 3 s spawn delay.
 *
 * The island has no arena lane gates; do not announce arena-only gate
 * openings here. */
wave_start( wave )
{
	announce_all( "ZA_M1_match_start4" );
	level thread wave_start_cheer();
}

wave_start_cheer()
{
	level endon( "zarena_end_game" );
	length = codol_soundlength( "ZA_M1_match_start4" );
	if ( !isDefined( length ) || length <= 0 )
		length = 3108;
	wait( length / 1000.0 + 0.4 );
	cheer();
}

/* Between-wave filler. Five shipped readings, cycled by wave so the downtime
 * does not repeat the same line.
 *
 * THE DARK JUNGLE HAS ITS OWN TWO-BEAT REACTION (the user): "刚才那局真是太
 * 刺激了" then "下一局会怎么样呢，真让人期待" over the crowd. The bank carries
 * both -- downtime_filler3 = exciting_round (7392 ms) and downtime_filler5 =
 * things_interesting (4153 ms) -- and retail reads them as a pair after every
 * jungle clear. */
downtime( wave )
{
	/* Wave 5's window follows the jungle transfer itself, where the escalation
	 * call already played; the two-beat reaction belongs to the clears inside
	 * the jungle (waves 6-8). */
	if ( level.zarena_region == "jungle" && wave >= 6 )
	{
		announce_all_wait( "ZA_M1_downtime_filler3" );
		announce_all_wait( "ZA_M1_downtime_filler5" );
		cheer();
		return;
	}
	/* THE AMMO FILLER IS NOT IN THE ROTATION. ZA_M1_downtime_filler9 is
	 * need_ammo_01 ("回场地中央拿点子弹"), the coliseum arena's ammo reminder --
	 * the same arena-only line the user rejected for the first-kill beat. It
	 * landed on the wave-3 clear, so it is dropped here too. */
	lines = [];
	lines[ 0 ] = "ZA_M1_downtime_filler2";
	lines[ 1 ] = "ZA_M1_downtime_filler4";
	lines[ 2 ] = "ZA_M1_downtime_filler6";
	lines[ 3 ] = "ZA_M1_downtime_filler7";
	announce_all( lines[ wave % lines.size ] );
}

/* The skill window. The bank ships three readings for it, and retail picks one
 * per window at random (the user identified all three by ear):
 *
 *   ZA_M1_skill_upgrade6 = more_mayhem            (6896 ms)
 *   ZA_M1_skill_upgrade1 = give_upgrade           (7444 ms)
 *   ZA_M1_skill_upgrade5 = time_for_skill_upgrade (3683 ms)
 *
 * The crowd answers the chosen line. The call site is synchronous, so the
 * crowd is armed on its own thread instead of stalling the wave loop. */
skill_upgrade( tier )
{
	lines = [];
	lines[ 0 ] = "ZA_M1_skill_upgrade6";
	lines[ 1 ] = "ZA_M1_skill_upgrade1";
	lines[ 2 ] = "ZA_M1_skill_upgrade5";
	line = lines[ randomInt( lines.size ) ];
	announce_all( line );
	level thread skill_window_cheer( line );
}

skill_window_cheer( line )
{
	level endon( "zarena_end_game" );
	length = codol_soundlength( line );
	if ( !isDefined( length ) || length <= 0 )
		length = 6000;
	wait( length / 1000.0 + 0.4 );
	cheer();
}

/* The ultimate is recharging, and the two role-specific ultimate calls. */
ultimate_recharge()
{
	announce_all( "ZA_m1_ultimate_recharge_1" );
}

ultimate_ready( ladder )
{
	if ( ladder == "tank" )
		announce_all( "ZA_m1_ultimate_tank" );
	else if ( ladder == "support" )
		announce_all( "ZA_m1_ultimate_support" );
}

/* ------------------------------------------------------------ team state */

/* A teammate went down. Two shipped readings. */
team_downed( index )
{
	if ( index % 2 == 0 )
		announce_all( "ZA_M1_team_downed2" );
	else
		announce_all( "ZA_M1_team_downed4" );
}

/* The whole team is dead. */
team_dead()
{
	announce_all( "ZA_M1_team_dead1" );
	wait( 1.5 );
	announce_all( "ZA_M1_team_dead3" );
}

/* The local player is down. */
gladiator_down( player )
{
	announce( player, "ZA_M1_gladiator_down" );
}

/* --------------------------------------------------------------- regions */

region_line( region )
{
	if ( region == "cavern" )
		return "ZA_m1_area_transition_cavern";
	if ( region == "fortress" || region == "final_beach" )
		return "ZA_m1_area_transition_fort";
	return "ZA_m1_the_island3";
}

/* The transfer reading itself. Only two area_transition aliases ship, and they
 * are the two regions the user named:
 *
 *   cavern   "传说中恐怖海盗王博斯特就是死在这个山洞里"
 *            (area_transition_cavern = pirate_foster_end_1, 5929 ms)
 *   fortress "我们给大家准备了一场恶战，看你们能不能守住碉堡" + crowd
 *            (area_transition_fort = defend_this_fort_1, 6243 ms)
 *
 * The dark jungle has no transition alias, so the host's escalation call opens
 * it (turn_heat_up_01 = "更强大的力量", 7053 ms). The final beach reuses the
 * "上一局真是惊心动魄，下一局赶快开始吧" reading (downtime_filler6 =
 * thrilling_round, 8385 ms), which retail plays before the last wave. */
region_announce( region )
{
	level endon( "zarena_end_game" );
	if ( region == "cavern" )
	{
		announce_all_wait( "ZA_m1_area_transition_cavern" );
		return;
	}
	if ( region == "fortress" )
	{
		announce_all_wait( "ZA_m1_area_transition_fort" );
		cheer();
		return;
	}
	if ( region == "jungle" )
	{
		announce_all_wait( "ZA_M1_turn_heat_up_01" );
		return;
	}
	if ( region == "final_beach" )
		announce_all_wait( "ZA_M1_downtime_filler6" );
}

/* ---------------------------------------------------------------- bosses */

boss_line( kind )
{
	/* The kraken entrance is the user's "大家抓紧扶好，可尼肯海怪登场": that is
	 * kraken_intro3 (kraken_rises_1, 7575 ms), not the longer intro2. */
	if ( kind == "kraken" )
		return "ZA_m1_kraken_intro3";
	if ( kind == "pirate" )
		return "ZA_m1_pirate_intro2";
	return "ZA_M1_boss_intro2";
}

// The EXO can reach a health gate while the previous line is playing.
// Queue only within this cast and cancel both lines with its owner.
coliseum_stage( kind )
{
	self endon( "death" );
	self endon( "za_exo_stage_done" );
	level endon( "zarena_end_game" );
	wave = level.zarena_current_wave;
	line = "ZA_M1_boss_special_attack1";
	if ( kind == "firewave" )
		line = "ZA_m1_boss_firewave1";
	else if ( kind == "firebomb" )
		line = "ZA_M1_turn_heat_up_01";
	else if ( kind == "firetwins" )
		line = "ZA_M1_boss_special_attack2";

	while ( voice_busy() && level.zarena_wave_active && level.zarena_current_wave == wave )
		wait 0.05;
	if ( !level.zarena_wave_active || level.zarena_current_wave != wave || !self.za_exo_locked )
		return;
	announce_all( line );
	if ( kind == "firetwins" )
		coliseum_offer( "ZA_m1_hammer_twins", wave, 4.8, 3 );
}

/* Boss attack callouts, keyed by what the boss is doing. */
boss_attack_line( kind, phase )
{
	if ( kind == "kraken" )
	{
		if ( phase == 0 )
			return "ZA_m1_kraken_breath1";
		if ( phase == 1 )
			return "ZA_m1_kraken_cannons";
		if ( phase == 2 )
			return "ZA_m1_kraken_swipe";
		return "ZA_m1_kraken_rocks1";
	}
	if ( kind == "pirate" )
	{
		if ( phase == 0 )
			return "ZA_m1_pirate_powers_1";
		return "ZA_m1_pirate_chest";
	}
	if ( phase == 0 )
		return "ZA_M1_boss_special_attack1";
	return "ZA_m1_boss_firewave2";
}

/* --------------------------------------------------------- random events */

/* The shipped random-event callouts. `event` is the event name the PvE module
 * uses; the two banks spell some of them differently (ZA_m1_re_* and
 * ZA_M1_re_*), and both spellings are covered. */
random_event_line( event )
{
	if ( event == "cavein" )
		return "ZA_m1_re_cavein1";
	if ( event == "crawlers" )
		return "ZA_m1_re_crawlers";
	if ( event == "eclipse" )
		return "ZA_m1_re_eclipse2";
	if ( event == "elecriver" )
		return "ZA_m1_re_elecriver2";
	if ( event == "fog" )
		return "ZA_m1_re_fog2";
	if ( event == "lava" )
	{
		if ( isDefined( level.zarena_coliseum ) )
			return "ZA_M1_re_lava1";
		return "ZA_m1_re_lava2";
	}
	if ( event == "monkey" )
		return "ZA_m1_re_monkey2";
	if ( event == "quicksand" )
		return "ZA_m1_re_quicksand";
	if ( event == "rain" )
		return "ZA_m1_re_rain2";
	if ( event == "teleporting" )
		return "ZA_m1_re_teleporting1";
	if ( event == "tunnels" )
		return "ZA_m1_re_tunnels1";
	if ( event == "darkness" )
		return "ZA_M1_re_darkness";
	if ( event == "panels" )
		return "ZA_M1_re_panels2";
	if ( event == "smoke" )
		return "ZA_M1_re_smoke2";
	if ( event == "ice" )
		return "ZA_m1_re_freezer";
	if ( event == "weapons" )
		return "ZA_M1_re_weapons2";
	return "";
}

random_event( event )
{
	line = random_event_line( event );
	if ( line != "" )
		announce_all( line );
}

/* --------------------------------------------------------------- outcome */

/* Match won. The shipped set splits by difficulty. */
victory()
{
	if ( level.zarena_difficulty == 2 )
		announce_all( "ZA_m1_victory_hero2" );
	else if ( level.zarena_difficulty == 1 )
		announce_all( "ZA_m1_victory_veteran2" );
	else
		announce_all( "ZA_m1_victory_recruit2" );
}

/* Match lost. */
defeat()
{
	announce_all( "ZA_m1_defeat2" );
	wait( 1.5 );
	announce_all( "ZA_m1_defeat3" );
}

/* A round was lost but the match continues. */
defeat_round()
{
	announce_all( "ZA_m1_defeat_this_round" );
}

/* --------------------------------------------------------------- flavour */

/* Ambient flavour lines. Each is a real shipped alias, and the caller picks one
 * by context. THE AMMO LINE IS NOT HERE: ZA_M1_keep_gun_fed belongs to the
 * coliseum arena, not this island (the user: "加子弹的播报不是丧尸岛的是竞技场
 * 的 不引用"), so no code path may announce it. */
flavour( kind )
{
	if ( kind == "escalate" )
		return announce_all( "ZA_M1_turn_heat_up_01" );
	if ( kind == "big_guns" )
		return announce_all( "ZA_m1_consider_big_guns" );
	if ( kind == "pistols" )
		return announce_all( "ZA_m1_good_pistols_1" );
	if ( kind == "loud" )
		return announce_all( "ZA_m1_get_loud_1" );
	if ( kind == "artillery" )
		return announce_all( "ZA_m1_zombie_artillery_1" );
	if ( kind == "sunscreen" )
		return announce_all( "ZA_m1_zombie_sunscreen_1" );
	if ( kind == "socked" )
		return announce_all( "ZA_m1_socked_long_1" );
	if ( kind == "gambler" )
		return announce_all( "ZA_m1_gambler_lucky" );
	if ( kind == "hammer" )
		return announce_all( "ZA_m1_hammer_twins" );
	if ( kind == "blunderbuss" )
		return announce_all( "ZA_m1_blunderbuss_punch_1" );
	if ( kind == "bug" )
		return announce_all( "ZA_m1_nightmare_bug_1" );
	if ( kind == "flier" )
		return announce_all( "ZA_M1_transform_flier" );
	return false;
}

/* ------------------------------------------------------- spawn callouts
 *
 * Special-enemy callouts. Each alias below was tied to its shipped voice file
 * through the zone's own soundalias table (localized_common_mp.ff.zone), so the
 * content is the line the user heard:
 *
 *   crab        ZA_m1_pincers_zombie_1  (pincers_zombie_1, 4205 ms)
 *               "小心这家伙的螃蟹钳子"
 *   dog         ZA_M1_transform_dog     (puppy_breathes_fire, 7418 ms)
 *               "好可爱的小狗狗，看来他在海里呆的时间太长了"
 *   suicide     ZA_m1_zombie_blow_1     (zombie_blow_1, 4101 ms)
 *               "那边的丧尸看着就要爆炸了"
 *   bugger      ZA_M1_transform_flier   (not_normal, 4754 ms)
 *
 * THE HEAVY HAS NO LINE. ZA_M1_rocketmans_not_good reads "找掩体，这个丧尸有
 * 重武器", but it is the ARENA's rocket-man call, not this island's line for the
 * sign/cannon 胖子, so the user asked for it to be dropped rather than reused.
 */
spawn_callout( species )
{
	level endon( "zarena_end_game" );
	// The two summoned champions share the EXO's timed twins line.
	if ( species == "heavy" && isDefined( level.zarena_boss ) && isDefined( level.zarena_boss.za_exo_twins ) )
		return;
	/* The wave-start line owns the first seconds of a wave, so the callout
	 * waits its turn instead of cutting it. It gives up after twelve seconds:
	 * a callout that arrives that late is stale. */
	line = species_callout_line( species );
	if ( line == "" )
		return;
	deadline = getTime() + 12000;
	while ( voice_busy() && getTime() < deadline && !level.gameEnded )
		wait( 0.2 );
	if ( isDefined( level.zarena_coliseum ) && ( voice_busy() || !level.zarena_wave_active ) )
		return;
	announce_all( line );
}

species_callout_line( species )
{
	if ( species == "heavy" && isDefined( level.zarena_coliseum ) )
		return "ZA_M1_transform_heavy";
	if ( species == "crab" )
		return "ZA_m1_pincers_zombie_1";
	if ( species == "dog" )
		return "ZA_M1_transform_dog";
	if ( species == "suicide" )
		return "ZA_m1_zombie_blow_1";
	if ( species == "bugger" )
		return "ZA_M1_transform_flier";
	return "";
}

/* ------------------------------------------------------------- gift monkey
 *
 * The balloon monkey. Retail opens with the monkey chatter (re_monkey1 =
 * monkey_chatter_1, 6948 ms), then one of two drop lines at random, then the
 * crowd (the user):
 *
 *   powerup_start4  fans_sent_1      "看来你的粉丝给你发送了一些好东西"
 *   powerup_start3  monkey_has_1     "那只猴子有你们想要的东西"
 */
monkey_event()
{
	level endon( "zarena_end_game" );
	announce_all_wait( "ZA_m1_re_monkey1" );
	if ( randomInt( 2 ) == 0 )
		announce_all_wait( "ZA_m1_powerup_start4" );
	else
		announce_all_wait( "ZA_m1_powerup_start3" );
	cheer();
}

/* --------------------------------------------------------------- fortress
 *
 * The three fortress objectives (waves 13-15), each with the reading the user
 * named:
 *
 *   fort_capture  capture_cannons_1   "占领那边的炮台，你们肯定会用得上"
 *   fort_siege    out_four_blood_1    "丧尸来要你们小命啊，小心靠近"
 *   fort_defend   survive_this_glad_1 "坚持过这一段，我们接下来有更大的惊喜"
 *
 * They land a few seconds into the wave so they do not cut the wave-start
 * line; the call sites start them on their own thread.
 */
fort_capture()
{
	wait( 4.0 );
	announce_all( "ZA_m1_fort_capture" );
}

/* The site is captured: a short confirming call. The bank carries no dedicated
 * "cannon online" line, so the shipped fort_capture read is reused (it names
 * the cannons), and the meter itself is the confirmation on screen. */
cannon_claimed()
{
	announce_all( "ZA_m1_fort_capture" );
}

fort_siege()
{
	wait( 4.0 );
	announce_all( "ZA_m1_fort_siege" );
}

fort_defend()
{
	wait( 4.0 );
	announce_all( "ZA_m1_fort_defend" );
}

/* ------------------------------------------------------------ monkey drops
 *
 * The host names the pickup. Alias-to-content ties (the zone's soundalias
 * table):
 *   ultimate  ZA_m1_ultimate_recharge_1  "主动技能恢复"
 *   fire      ZA_m1_rain_fiiiiire       "燃烧瓶"
 *   cutlass   ZA_m1_ax_messy_1          "海盗刀"
 *
 * An "ammo" kind is deliberately absent: the only ammo reading the bank carries
 * (infinite_ammo / keep_gun_fed) is the coliseum arena's, and the user asked for
 * it not to be used here.
 */
pickup_line( kind )
{
	if ( kind == "ultimate" )
		announce_all( "ZA_m1_ultimate_recharge_1" );
	else if ( kind == "fire" )
		announce_all( "ZA_m1_rain_fiiiiire" );
	else if ( kind == "cutlass" )
		announce_all( "ZA_m1_ax_messy_1" );
	else if ( kind == "score" )
		announce_all( "ZA_m1_more_points_1" );
}
