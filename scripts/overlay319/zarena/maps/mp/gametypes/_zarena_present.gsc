// zarena stage presentation: logo splash, host voiceover, region transitions.
//
// All of this is client-native art. The server only decides *when* it plays and
// *which* authored asset is used; it never draws the logo itself.
//
// Evidence for each hook (zone asset lists, not guesses):
//   common_gametype_zombie_arena.ff.zone menufile block:
//       ui_mp/scriptmenus/boss_splash.menu
//       ui_mp/scriptmenus/intro_splash.menu
//       ui_mp/scriptmenus/zombiearena_levelup.menu
//       ui_mp/scriptmenus/zombiearena_gamblerroll.menu
//   common_gametype_zombie_arena sound aliases (ncs_snd_...):
//       ambient_zmb_arena_intro        one-shot arena intro bed
//   common_gametype_zombie_arena loop aliases (ncs_snl_...):
//       ambient_zmb_arena_intro        the arena intro bed (loop bank)
//       zmb_boss_lp                    looping boss bed
//       zmb_round_lp                   looping between-round bed
//   za_island.ff.zone sound aliases:
//       zaisland_splash_screen         the island title sting
//       zmb_intro_tube_crowd           crowd bed inside the insertion tube
//       zmb_intro_tube_top_open        trapdoor opening
//       zmb_boss_kaiju_intro           kaiju boss intro
//       zmb_boss_kaiju_intro_roar
//   zarena_addon_za_island.ff.zone authored entities:
//       script_struct beach_intro_camera / jungle_intro_camera /
//       cavern_intro_camera / fortress_intro_camera / wraith_intro_camera
//       plus their *_focus targets.
//
// Why not showHudSplash: that builtin resolves its argument against
// mp/splashTable.csv (codol_script_hud_notifications.c:337) and the arena
// menus are not rows in that table. The arena splash menus are separate
// menufile assets, so they are opened as script menus instead.
//
// Why openMenuNoMouse: C1's 'q' handler sets KEYCATCH_UI, which makes
// UI_Refresh draw the mouse cursor over the game. The trailing 1 in
// "q <slot> 1" suppresses it (see codol_script_menu.c:59 and the
// _playerlogic::pulseScriptMenu commentary on the same flag).

/* Every splash this module can raise. Precaching them at level start keeps the
   first open from racing the client's menu load. boss_splash is deliberately
   absent: its menu covers the whole screen with the mode logo. */
splash_menus()
{
	menus = [];
	menus[ 0 ] = "intro_splash";
	return menus;
}

/* The insertion/ride sound set, taken from the island's own ncs_snd_level
 * bank (za_island.ff.zone). These are the authored tube-ride aliases:
 *
 *   zmb_tube_raise_st        the pod starting to rise
 *   zmb_tube_raise_end       the pod reaching the top
 *   zmb_intro_tube_crowd     crowd bed heard through the tube
 *   zmb_intro_tube_top_open  the trapdoor opening
 *
 * The earlier build played only the crowd bed and the trapdoor, and only
 * AFTER the ride, so the ride itself was silent -- reported as
 * "出生阶段没有任何声音".
 *
 * Defined after the safe_* helpers below because GSC resolves function names
 * in one pass over the file. */

init()
{
	level.zarena_present_ready = false;
	level.zarena_intro_shown = false;
	level.zarena_region_shown = "beach";

	menus = splash_menus();
	for ( i = 0; i < menus.size; i++ )
		precacheMenu( menus[ i ] );

	precacheString( &"ZARENA_WAVE_START" );

	/* THE RETAIL WAVE EMBLEMS. The shipped mp/splashtable.csv rows za_wave_start
	 * / za_wave_end carry materials zombie_swarm / zombie_swarm_done, both in
	 * the mounted arena zone's material table. If a name is missing from this
	 * build the throw kills only this precache tail and leaves
	 * zarena_present_ready unset, so the banners fall back to text-only
	 * instead of throwing once per wave. */
	precacheshader( "zombie_swarm" );
	precacheshader( "zombie_swarm_done" );
	precacheshader( "splash_zarena_monkey" );
	/* The crab tip card (mp_splashtable row za_crab_hint): emblem plus its two
	 * localized lines. Same tail: a missing name costs only the emblem, the
	 * banner still prints the text. */
	precacheshader( "splash_crab_hint" );
	precacheString( &"ZARENA_CRAB_HINT" );
	precacheString( &"ZARENA_CRAB_HINT_DESC" );

	/* ALIAS REGISTRY PROBE. The retail round horns ship as loaded sounds
	 * (zmbarena/zmb_alarm_round_{start,end}_01) with no script alias -- but
	 * the engine may register them under name variants. One map load logs
	 * every candidate so the playable form, if any, is on the record. */
	probe_aliases();


	level.zarena_present_ready = true;
	codolprintln( "CoDOL zarena present: splash menus precached" );
	thread spawn_island_cannons();
}

probe_aliases()
{
	candidates = [];
	candidates[ candidates.size ] = "zmbarena/zmb_alarm_round_start_01.wav";
	candidates[ candidates.size ] = "zmbarena/zmb_alarm_round_start_01";
	candidates[ candidates.size ] = "zmb_alarm_round_start_01.wav";
	candidates[ candidates.size ] = "zmbarena/zmb_alarm_round_end_01.wav";
	candidates[ candidates.size ] = "zmbarena/zmb_alarm_round_end_01";
	candidates[ candidates.size ] = "zmb_alarm_round_end_01.wav";
	candidates[ candidates.size ] = "zmbarena/zaisland_splash_screen_01.wav";
	candidates[ candidates.size ] = "zaisland_splash_screen_01";
	candidates[ candidates.size ] = "zaisland_splash_screen";
	candidates[ candidates.size ] = "zmbarena/zmb_ui_menu_move_01.wav";
	candidates[ candidates.size ] = "zmbarena/zmb_ui_menu_move_01";
	for ( i = 0; i < candidates.size; i++ )
		codolprintln( "CoDOL zarena present: alias probe [" + candidates[ i ] + "] exists=" + soundExists( candidates[ i ] ) );
}

/* ------------------------------------------------------------ primitives */

/* One-shot aliases live in the zone's ncs_snd bank and loops in ncs_snl; a
   loop alias handed to playLocalSound has no wire index and raises. Guard on
   the engine alias table first so a zone that ships only one bank degrades to
   a log line instead of killing the presentation thread. */
safe_local_sound( player, alias )
{
	if ( !isDefined( player ) || !soundExists( alias ) )
	{
		codolprintln( "CoDOL zarena present: missing one-shot alias " + alias );
		return false;
	}
	player playLocalSound( alias );
	return true;
}

safe_loop_sound( player, alias )
{
	if ( !isDefined( player ) || !soundExists( alias ) )
	{
		codolprintln( "CoDOL zarena present: missing loop alias " + alias );
		return false;
	}
	player playLoopSound( alias );
	return true;
}

/* Ride sound. Defined here, after the helpers it calls, because GSC resolves
 * function names in one pass over the file.
 *
 * The aliases are the island's own authored tube-ride set from its
 * ncs_snd_level bank (za_island.ff.zone):
 *
 *   zmb_tube_raise_st        the pod starting to rise
 *   zmb_tube_raise_end       the pod reaching the top
 *   zmb_intro_tube_crowd     crowd bed heard through the tube
 *   zmb_intro_tube_top_open  the trapdoor opening
 *
 * The earlier build played only the crowd bed and the trapdoor, and only
 * AFTER the ride, so the ride itself was silent -- reported as
 * "出生阶段没有任何声音". */
ride_sound_start( player )
{
	safe_local_sound( player, "zmb_tube_raise_st" );
	safe_loop_sound( player, "zmb_intro_tube_crowd" );
}

ride_sound_end( player )
{
	safe_local_sound( player, "zmb_tube_raise_end" );
	safe_local_sound( player, "zmb_intro_tube_top_open" );
}

/* The island title card that lands as the elevator reaches the surface. This is
   the "惊魂丧尸岛" splash the retail flow shows over the beach, and it carries
   its own sting plus the announcer's opening line.
 *
 * THE ANNOUNCER IS ZA_M1_*. The island ships its own complete announcer voice
 * bank, 91 aliases prefixed ZA_M1_ / ZA_m1_, in
 * localized_code_post_gfx_mp.ff.zone -- which is in the STARTUP mount group,
 * so it is resident for every asset category including zarena. The set is the
 * map's own commentary:
 *
 *   ZA_M1_match_start1/2/4        match opening
 *   ZA_m1_the_island2/3           the island itself
 *   ZA_M1_prepare_players_*       per-difficulty "prepare" line
 *   ZA_M1_countdown1/3/5          wave countdown
 *   ZA_m1_area_transition_*       region change
 *   ZA_m1_kraken_intro2/3         kraken boss
 *   ZA_m1_pirate_intro2           pirate boss
 *   ZA_m1_re_*                    random events
 *   ZA_m1_victory_* / defeat*     match outcome
 *
 * The user's report names the first line: "战士们 欢迎来到惊魂丧尸岛". That is
 * the match-start line, so ZA_M1_match_start1 is the opening voice, with
 * ZA_m1_the_island2 following it.
 *
 * Earlier attempts used zmb_start / zmb_round_begin_sting (music stings, not a
 * voice) and the ZMB_bmbr/dfndr/mrks/swrd role sets (the champion-mode
 * announcer, a different mode). Both were wrong for this map.
 *
 * `zaisland_splash_screen` is NOT used: it is the per-round wave-countdown
 * sting, not the title card. */
start_island_title( player )
{
	if ( !isDefined( player ) || player openMenuNoMouse( "intro_splash" ) != 1 )
		return;
	player.zarena_title_open = true;
	player stopLoopSound();
	safe_local_sound( player, "zaisland_splash_screen" );
	codolprintln( "CoDOL zarena: island title opened with arrival camera at " + getTime() );
}

end_island_title( player )
{
	if ( !isDefined( player.zarena_title_open ) || !player.zarena_title_open )
		return;
	player.zarena_title_open = false;
	player closeMenu( "intro_splash" );
}

match_intro( player )
{
	if ( !isDefined( player ) || level.zarena_intro_shown )
		return;
	level.zarena_intro_shown = true;

	player endon( "disconnect" );

	/* The title and sting have already played over the arrival camera.
	 * Keep the announcer's opening address in the original order. */
	wait( 1.0 );
	player notify( "zarena_intro_movable" );

	/* Each line waits out its real length (the engine soundlength table,
	 * floored by the spoken content's own length so an unlisted alias can
	 * never be cut mid-sentence). */
	maps\mp\gametypes\_zarena_announcer::announce_wait_min( player, "ZA_M1_match_start1", 2500 );
	if ( !isAlive( player ) )
	{
		player notify( "zarena_intro_done" );
		return;
	}
	maps\mp\gametypes\_zarena_announcer::announce_wait_min( player, "ZA_m1_the_island1", 8000 );
	if ( !isAlive( player ) )
	{
		player notify( "zarena_intro_done" );
		return;
	}
	maps\mp\gametypes\_zarena_announcer::announce_wait_min( player, prepare_line(), 9000 );
	if ( !isAlive( player ) )
	{
		player notify( "zarena_intro_done" );
		return;
	}
	maps\mp\gametypes\_zarena_announcer::announce_wait_min( player, "ZA_M1_prepare_the_horde", 3000 );
	wait( 1.0 );

	if ( isDefined( player ) )
	{
		player stopLoopSound();
		/* The single completion notify: the wave loop's gate. It fires only
		   after the whole address, never mid-way. */
		player notify( "zarena_intro_done" );
	}

	codolprintln( "CoDOL zarena present: island title card played with ZA_M1 announcer" );
}

/* The difficulty's prepare line, resolved against the live difficulty. */
prepare_line()
{
	if ( level.zarena_difficulty == 2 )
		return "ZA_M1_prepare_players_hero2";
	if ( level.zarena_difficulty == 1 )
		return "ZA_M1_prepare_players_veteran1";
	return "ZA_M1_prepare_players_recruit1";
}

/* THE WAVE-START BANNER. The retail flow plays the round warning sting, then
   the localized ZARENA_WAVE_START banner the moment the countdown reaches
   zero and the wave goes live. The wave-start SOUND stays the user-verified
   original pair (see the comment at the call site); only the EMBLEM comes
   from the shipped splashtable (zombie_swarm, arena zone). The banner pairs
   the skull emblem with the localized text at the retail scale (the 1.8
   fontScale read as "字体太大"). The sting leads the voice: the banner waits
   it out before run_wave's host line follows. */
wave_start_banner()
{
	if ( !level.zarena_present_ready )
		return;

	players = getPlayers();
	if ( !isDefined( players ) )
		return;

	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( !isDefined( player ) )
			continue;
		/* THE WARNING. alarm_01 + zm_swarm_start is the wave-start pair the
		 * user identified ("波次开始应该是两个音效 alarm_01 + zm_swarm_start").
		 * Both are registered aliases: soundlength.csv lists alarm_01 (2252 ms)
		 * and zm_swarm_start (3366 ms). This replaces the earlier
		 * zmb_round_begin_sting stand-in, which was a round sting rather than
		 * the swarm-start hit the island plays. */
		safe_local_sound( player, "alarm_01" );
		safe_local_sound( player, "zm_swarm_start" );
		player thread wave_banner_elem( &"ZARENA_WAVE_START", ( 1, 0.6, 0.1 ), "zombie_swarm", undefined );
	}

	wait( 2.5 );
}

/* THE WAVE-END BANNER. The retail flow answers a cleared wave with the cyan
   ZARENA_WAVE_END banner over the zombie_swarm_done emblem and the shipped
   za_wave_end splash sound zm_swarm_end, led by the same alarm_01 the wave
   start uses (the user: "波次结束也有这个 alarm_01"), with the earlier generic
   round-end set (alarm_05 + sting + cheer) as the fallback. NON-BLOCKING on
   purpose: the next wave's countdown dvar must go out the same frame, or the
   "第X波到达时间" banner lags ~5 s behind the clear ("每回合结束之后不会立马
   显示下一波次倒计时"). */
wave_clear_intro()
{
	if ( !level.zarena_present_ready )
		return;

	players = getPlayers();
	if ( !isDefined( players ) )
		return;

	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( !isDefined( player ) )
			continue;
		safe_local_sound( player, "alarm_01" );
		if ( soundExists( "zm_swarm_end" ) )
			safe_local_sound( player, "zm_swarm_end" );
		else
		{
			/* THE STANDING SUBSTITUTE. The retail round-end horn
			 * (zmbarena/zmb_alarm_round_end_01.wav) has no script alias -- the
			 * 072814-run probe rejected all naming forms, and alarm_01..04 were
			 * the wrong pitch. alarm_05 is the user-approved STAND-IN until the
			 * horn becomes playable (client HUD trigger, or NCS decode + a
			 * runtime alias pointing at the existing loaded sound). */
			safe_local_sound( player, "alarm_05" );
			safe_local_sound( player, "zmb_round_end_sting" );
			safe_local_sound( player, "crowd_cheer" );
		}
		player thread wave_banner_elem( &"ZARENA_WAVE_END", ( 0.3, 0.8, 1 ), "zombie_swarm_done", undefined );
	}
}

/* One banner element: the localized wave text at the retail scale, held and
   faded, with the retail splash emblem above it (the zombie_swarm family
   ships as 128x128). setText is what renders a localized reference;
   assigning .label alone draws nothing. */
event_banner( title, description, material )
{
	if ( !level.zarena_present_ready )
		return;

	drawn = 0;
	foreach ( player in getPlayers() )
	{
		if ( isDefined( player ) && isAlive( player ) )
		{
			player thread wave_banner_elem( title, ( 0.3, 0.8, 1 ), material, description );
			drawn++;
		}
	}
	/* wave_clear_intro passes undefined for the emblem-less banner; concatenating
	 * undefined raised "unmatching types 'string' and 'undefined'" and killed
	 * this thread on every wave clear. */
	label = "none";
	if ( isDefined( material ) )
		label = material;
	codolprintln( "CoDOL zarena present: banner drawn for " + drawn + " player(s), material " + label );
}

wave_banner_elem( text, color, material, description )
{
	self endon( "disconnect" );

	if ( isDefined( material ) )
	{
		icon = newClientHudElem( self );
		icon.alignX = "center";
		icon.alignY = "middle";
		icon.horzAlign = "center_adjustable";
		icon.vertAlign = "middle";
		icon.x = 0;
		icon.y = -150;
		icon.sort = 89;
		icon.color = ( 1, 1, 1 );
		icon.alpha = 1;
		icon.foreground = true;
		icon.hidewheninmenu = true;
		/* 64 in the 640-wide HUD space -- the shipped 128 filled a third of
		 * the screen and buried the text ("横幅图标太大了"). */
		icon setShader( material, 64, 64 );
		self thread wave_banner_fade( icon );
	}

	elem = newClientHudElem( self );
	elem.alignX = "center";
	elem.alignY = "middle";
	elem.horzAlign = "center_adjustable";
	elem.vertAlign = "middle";
	elem.x = 0;
	elem.y = -100;
	elem.sort = 90;
	elem.font = "hudbig";
	elem.fontScale = 1.0;
	elem.color = color;
	elem.alpha = 1;
	elem.foreground = true;
	elem.hidewheninmenu = true;
	elem setText( text );

	if ( isDefined( description ) )
	{
		body = newClientHudElem( self );
		body.alignX = "center";
		body.alignY = "middle";
		body.horzAlign = "center_adjustable";
		body.vertAlign = "middle";
		body.x = 0;
		body.y = -75;
		body.sort = 90;
		body.font = "hudbig";
		body.fontScale = 0.7;
		body.color = color;
		body.alpha = 1;
		body.foreground = true;
		body.hidewheninmenu = true;
		body setText( description );
		self thread wave_banner_fade( body );
	}
	self wave_banner_fade( elem );
}

/* Shared 3.0 s hold-and-fade so the emblem and the text clear together. */
wave_banner_fade( elem )
{
	self endon( "disconnect" );

	wait( 2.5 );
	elem fadeOverTime( 0.5 );
	elem.alpha = 0;
	wait( 0.5 );
	elem destroy();
}

/* THE BACKPACK TIP. Between waves the retail HUD shows, for a few seconds,
   TWO lines directly under the next-wave countdown banner: the blue
   "提示：" header (ZARENA_HINT) over the body "在波数之间按B键可以更换背
   包" (ZARENA_LOADOUT_CHANGE) -- the only window where the backpack menu
   opens. The appearance carries its own UI sound (zmb_ui_menu_up). Shown a
   few seconds into the ready phase, gone before the countdown reads. */
backpack_tip()
{
	if ( !level.zarena_present_ready )
		return;

	players = getPlayers();
	if ( !isDefined( players ) )
		return;

	wait( 3.0 );

	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( isDefined( player ) )
		{
			/* THE STANDING SUBSTITUTE. The retail tip sound was not heard --
			 * the zmb_ui_* names are asset paths, not aliases (the
			 * 072814-run probe rejected them), and mp_bonus_start is the
			 * user-approved stand-in pending the client HUD trigger path. */
			safe_local_sound( player, "mp_bonus_start" );
			player thread tip_elem( &"ZARENA_HINT", &"ZARENA_LOADOUT_CHANGE" );
		}
	}

	wait( 6.0 );
}

tip_elem( header, body )
{
	self endon( "disconnect" );

	head = newClientHudElem( self );
	head.alignX = "center";
	head.alignY = "middle";
	head.horzAlign = "center_adjustable";
	head.vertAlign = "middle";
	head.x = 0;
	head.y = -180;
	head.sort = 80;
	head.font = "hudbig";
	head.fontScale = 0.8;
	head.color = ( 0.35, 0.8, 1 );
	head.alpha = 1;
	head.foreground = true;
	head.hidewheninmenu = true;
	head setText( header );

	bodyelem = newClientHudElem( self );
	bodyelem.alignX = "center";
	bodyelem.alignY = "middle";
	bodyelem.horzAlign = "center_adjustable";
	bodyelem.vertAlign = "middle";
	bodyelem.x = 0;
	bodyelem.y = -148;
	bodyelem.sort = 80;
	bodyelem.font = "hudbig";
	bodyelem.fontScale = 0.7;
	bodyelem.color = ( 1, 1, 1 );
	bodyelem.alpha = 1;
	bodyelem.foreground = true;
	bodyelem.hidewheninmenu = true;
	bodyelem setText( body );

	wait( 6.0 );
	head fadeOverTime( 0.5 );
	head.alpha = 0;
	bodyelem fadeOverTime( 0.5 );
	bodyelem.alpha = 0;
	wait( 0.5 );
	head destroy();
	bodyelem destroy();
}

/* THE OBJECTIVE LINE. The fortress waves print their goal along the bottom of
 * the screen (the user: "屏幕下方有字：占领炮台，用大炮来对付丧尸进攻" and the two
 * follow-ups). Same HUD space as the backpack tip, but bottom-aligned and
 * longer-lived so it stays readable while the fight starts. */
objective_line( text, seconds )
{
	players = getPlayers();
	if ( !isDefined( players ) )
		return;
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( isDefined( player ) )
			player thread objective_elem( text, seconds );
	}
}

objective_elem( text, seconds )
{
	self endon( "disconnect" );

	elem = newClientHudElem( self );
	elem.alignX = "center";
	elem.alignY = "bottom";
	elem.horzAlign = "center";
	elem.vertAlign = "bottom";
	elem.x = 0;
	elem.y = -96;
	elem.sort = 40;
	elem.font = "hudbig";
	elem.fontScale = 0.85;
	elem.color = ( 1, 0.85, 0.35 );
	elem.alpha = 1;
	elem.foreground = true;
	elem.hidewheninmenu = true;
	elem setText( text );

	wait( seconds );
	elem fadeOverTime( 0.5 );
	elem.alpha = 0;
	wait( 0.5 );
	elem destroy();
}

/* Visual fallback for the script_model rows in zarena_addon_za_island.ff.zone.
 * Copy the two transforms per cannon, not the use triggers or collision. */
spawn_island_cannons()
{
	if ( getDvar( "mapname" ) != "za_island" )
		return;

	stand = "pirateship_cannon_iw6_02";
	barrel = "pirateship_cannon_barrel_iw6_02";
	if ( !codol_isModelMounted( stand ) || !codol_isModelMounted( barrel ) )
	{
		codolprintln( "CoDOL zarena present: stock cannon models not mounted" );
		return;
	}
	precacheModel( stand );
	precacheModel( barrel );

	spawn_cannon_piece( "cannons_left", stand, ( -730.3, -35.6, 648 ), ( 0, 89.9999, 0 ) );
	spawn_cannon_piece( "cannons_left", barrel, ( -729.8, -36.1, 684 ), ( 0, 90, -12 ) );
	spawn_cannon_piece( "cannons_right", stand, ( -708.5, -1572.5, 648 ), ( 0, 89.9997, 0 ) );
	spawn_cannon_piece( "cannons_right", barrel, ( -708, -1573, 684 ), ( 0, 90, -12 ) );
	spawn_cannon_piece( "cannons_center_1", stand, ( -343.3, -591.9, 688 ), ( 0, 147.999, 0 ) );
	spawn_cannon_piece( "cannons_center_1", barrel, ( -342.7, -591.7, 724 ), ( 0, 148, -12 ) );
	spawn_cannon_piece( "cannons_center_2", stand, ( -104, -846.6, 688 ), ( 0, 90, 0 ) );
	spawn_cannon_piece( "cannons_center_2", barrel, ( -103.4, -847.1, 724 ), ( 0, 90, -12 ) );
	spawn_cannon_piece( "cannons_center_3", stand, ( -335.8, -1082.7, 688 ), ( 0, 23.9989, 0 ) );
	spawn_cannon_piece( "cannons_center_3", barrel, ( -336, -1083.4, 724 ), ( 0, 23.9999, -12 ) );
}

spawn_cannon_piece( name, model, origin, angles )
{
	/* The two pieces share a targetname. Only skip the piece already present. */
	pieces = getEntArray( name, "targetname" );
	for ( i = 0; i < pieces.size; i++ )
	{
		piece = pieces[ i ];
		if ( piece.classname == "script_model" && isDefined( piece.model ) && piece.model == model )
			return;
	}

	piece = spawn( "script_model", origin );
	piece.targetname = name;
	piece.angles = angles;
	piece setModel( model );
	piece notSolid();
}

/* Region presentation follows the caller's authored camera shot. */
announcer_region_line( region )
{
	return maps\mp\gametypes\_zarena_announcer::region_line( region );
}

region_splash_selector( region )
{
	if ( region == "beach" || region == "final_beach" )
		return 1;
	if ( region == "jungle" )
		return 2;
	if ( region == "cavern" )
		return 3;
	if ( region == "fortress" )
		return 4;
	return 0;
}

start_region_splash( player )
{
	if ( player openMenuNoMouse( "intro_splash" ) != 1 )
		return;
	player.zarena_region_splash_open = true;
	safe_local_sound( player, "zaisland_splash_screen" );
}

end_region_splash( player )
{
	if ( !isDefined( player.zarena_region_splash_open ) || !player.zarena_region_splash_open )
		return;
	player.zarena_region_splash_open = false;
	player closeMenu( "intro_splash" );
}

region_camera( region )
{
	name = "";
	if ( region == "beach" || region == "final_beach" )
		name = "beach_intro_camera";
	else if ( region == "jungle" )
		name = "jungle_intro_camera";
	else if ( region == "cavern" )
		name = "cavern_intro_camera";
	else if ( region == "fortress" )
		name = "fortress_intro_camera";

	if ( name == "" )
		return undefined;

	ents = getEntArray( name, "targetname" );
	if ( !isDefined( ents ) || ents.size < 1 )
		return undefined;
	return ents[ 0 ];
}

/* Boss card. The retail flow shows a dedicated boss splash with the boss roar
 * and the announcer calling the boss by name; the line comes from
 * _zarena_announcer's ZA_M1_ bank. */
announcer_boss_line( kind )
{
	return maps\mp\gametypes\_zarena_announcer::boss_line( kind );
}

boss_intro( kind )
{
	if ( !level.zarena_present_ready )
		return;

	players = getPlayers();
	if ( !isDefined( players ) )
		return;

	/* The island ships a kaiju intro set and a wraith set; the last wave is
	   the kraken/kaiju fight, earlier region bosses use the generic bed. */
	sound = "ambient_zmb_arena_intro";
	if ( kind == "kraken" )
		sound = "zmb_boss_kaiju_intro";

	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( !isDefined( player ) )
			continue;
		safe_local_sound( player, sound );
		maps\mp\gametypes\_zarena_announcer::announce( player, announcer_boss_line( kind ) );
		safe_loop_sound( player, "zmb_boss_lp" );
		/* THE BOSS SPLASH MENU IS OFF. boss_splash renders the mode logo across
		 * the whole screen ("丧尸" filling the view at wave 17) and buried the
		 * fight; the user asked for it removed. The roar, the announcer line and
		 * the looping boss bed above stay. */
	}

	wait( 4.0 );
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( isDefined( player ) )
			player stopLoopSound();
	}

	codolprintln( "CoDOL zarena present: boss card " + kind );
}

/* Wave-clear card. The arena ships a level-up menu for the between-wave beat;
   it is the same authored asset the retail HUD raises on a clear. The wave
   end banner itself lives at wave_clear_intro near wave_start_banner. */
/* ===================================================== ultimate button ====
 *
 * THE SHIPPED ULTIMATE CARDS. mp/splashtable.csv carries one row per ladder
 * ultimate and one for the shared cooldown pickup:
 *
 *   za_ult_tank    ZARENA_ULT_TANK    material za_tank_absorb   sound zmb_ui_tank_tank
 *   za_ult_support ZARENA_ULT_SUPPORT material za_support_superheal / zmb_ui_tank_support
 *   za_ult_sniper  ZARENA_ULT_SNIPER  material za_sniper_quad   / zmb_ui_damage_sniper
 *   za_ult_ramp    ZARENA_ULT_RAMP    material za_rampage_nuke  / zmb_ui_damage_rampager
 *   za_pwup_ult    ZARENA_PWUP_ULT    material scaleform_ash/miscicons/zm_pwr_cooldown
 *
 * The ready flash is therefore the shipped splash (its own material and voice),
 * raised the moment a ladder's cooldown turns over. While cooling, a small
 * countdown prints at the right edge where the client's own button sits.
 * There is no server-side channel for the client button's grey/fill state:
 * the icon art in the skill table is .iwi, and ui_zarena_skill_list_1..4 are
 * per-SEAT skill-stream dvars, not ladder art.
 *
 * Controls: zarena_ult_hud (default 1), zarena_ult_flash (default 1).
 */
ultimate_ready_row( id )
{
	if ( id == 107 )
		return "za_ult_support";
	if ( id == 207 )
		return "za_ult_sniper";
	if ( id == 307 )
		return "za_ult_ramp";
	return "za_ult_tank";
}

ultimate_hud()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	if ( getDvarInt( "zarena_ult_hud", 1 ) != 1 )
		return;

	label = newClientHudElem( self );
	label.horzAlign = "right";
	label.vertAlign = "middle";
	label.alignX = "right";
	label.alignY = "middle";
	label.x = -26;
	label.y = 96;
	label.sort = 42;
	label.font = "hudsmall";
	label.fontScale = 1.2;
	label.color = ( 1, 1, 1 );
	label.alpha = 0;
	label.foreground = true;
	label.hidewheninmenu = true;

	announced = [];

	/* THE COOLDOWN BAR. The client's own button art is .iwi (not a material), so
	 * the grey hex cannot be repainted from script. This is the closest honest
	 * stand-in: a slim vertical meter at the same right-edge spot, dim while
	 * cooling with a red column climbing from the bottom, hidden when ready. */
	bar_bg = newClientHudElem( self );
	bar_bg.horzAlign = "right";
	bar_bg.vertAlign = "middle";
	bar_bg.alignX = "right";
	bar_bg.alignY = "middle";
	bar_bg.x = -6;
	bar_bg.y = 86;
	bar_bg.sort = 41;
	bar_bg.foreground = true;
	bar_bg.hidewheninmenu = true;
	bar_bg.color = ( 0.25, 0.25, 0.25 );
	bar_bg.alpha = 0;
	bar_bg setShader( "progress_bar_bg", 8, 64 );

	bar_fill = newClientHudElem( self );
	bar_fill.horzAlign = "right";
	bar_fill.vertAlign = "middle";
	bar_fill.alignX = "right";
	bar_fill.alignY = "bottom";
	bar_fill.x = -6;
	bar_fill.y = 118;
	bar_fill.sort = 42;
	bar_fill.foreground = true;
	bar_fill.hidewheninmenu = true;
	bar_fill.color = ( 0.85, 0.1, 0.1 );
	bar_fill.alpha = 0;
	bar_fill setShader( "progress_bar_fill", 6, 60 );

	last_height = -1;
	for ( ;; )
	{
		now = getTime();
		cooling = "";
		longest = 0;
		for ( i = 0; i < 4; i++ )
		{
			id = i * 100 + 7;
			if ( !self maps\mp\gametypes\_zarena_skills::has( id ) )
				continue;
			ready_at = 0;
			if ( isDefined( self.zarena_ultimate_ready_at ) &&
			     isDefined( self.zarena_ultimate_ready_at[ id ] ) )
				ready_at = self.zarena_ultimate_ready_at[ id ];
			remaining = ready_at - now;
			if ( remaining > 0 )
			{
				announced[ id ] = false;
				if ( remaining > longest )
				{
					longest = remaining;
					cooling = "" + int( remaining / 1000.0 + 0.999 );
				}
			}
			else if ( !isDefined( announced[ id ] ) || !announced[ id ] )
			{
				/* The cooldown just turned over: raise the shipped card. */
				announced[ id ] = true;
				self showHudSplash( ultimate_ready_row( id ), 0 );
			}
		}
		if ( cooling == "" )
		{
			label.alpha = 0;
			bar_bg.alpha = 0;
			bar_fill.alpha = 0;
			last_height = -1;
		}
		else
		{
			label.alpha = 1;
			label setText( cooling );
			bar_bg.alpha = 0.55;
			pct = 1.0 - longest / 60000.0;
			if ( pct < 0 )
				pct = 0;
			if ( pct > 1 )
				pct = 1;
			height = int( 60.0 * pct + 0.5 );
			if ( height < 1 )
				height = 1;
			if ( height != last_height )
			{
				bar_fill setShader( "progress_bar_fill", 6, height );
				last_height = height;
			}
			bar_fill.alpha = 0.85;
		}
		wait 0.25;
	}
}

/* The use flash: the shipped cooldown pickup card plus a ladder-coloured screen
 * tint, per client only. */
ultimate_use_fx( id )
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	if ( getDvarInt( "zarena_ult_hud", 1 ) != 1 )
		return;
	self showHudSplash( "za_pwup_ult", 0 );
	if ( getDvarInt( "zarena_ult_flash", 1 ) != 1 )
		return;
	tint = newClientHudElem( self );
	tint.horzAlign = "fullscreen";
	tint.vertAlign = "fullscreen";
	tint.alignX = "left";
	tint.alignY = "top";
	tint.x = 0;
	tint.y = 0;
	tint.sort = 3;
	tint.foreground = false;
	tint.hidewheninmenu = true;
	/* 640x480 only filled a quarter of the screen; 1280x960 is this build's HUD
	 * canvas. Anything bigger is pure overdraw (a 4096x3072 blended quad reads
	 * as a freeze). */
	tint setShader( "white", 1280, 960 );
	if ( id == 7 )
		tint.color = ( 0.2, 0.75, 1.0 );
	else if ( id == 107 )
		tint.color = ( 0.45, 1.0, 0.45 );
	else if ( id == 207 )
		tint.color = ( 1.0, 0.85, 0.2 );
	else
		tint.color = ( 1.0, 0.25, 0.25 );
	tint.alpha = 0.26;
	wait 0.15;
	for ( i = 1; i <= 8; i++ )
	{
		tint.alpha = 0.26 - 0.03 * i;
		wait 0.1;
	}
	tint destroy();
}
