// Host layer for the TESTOL zarena gametypes entry points.
//
// The TESTOL package ships two configuration scripts it calls bare:
//
//   ol_island_waves.gsc   campaignwaves(17), validationroster(),
//                         beachwave(count, interval_seconds, health),
//                         beachspecial(wave, species)
//   ol_island_bosses.gsc  playbossidle(kind, anim)
//
// GSC resolves a bare call against the file's own functions and the engine
// builtins only -- never another script's globals. Those five are therefore
// NATIVE builtins (codol_script_host.c, registered in scr_vm_main.c), and
// they record the declared schedule in native statics. This module reads the
// schedule back through the codol_host_* accessors, so the package files are
// the single source of truth: replacing them retunes the server without
// touching this layer.
//
// zarena.lua (the package's third gametypes file) sets
// codol_friendly_fire_mode = 0; this engine has no Lua host and the same
// effect is already carried by the worker rules (friendly_fire=0).
// SPDX-License-Identifier: AGPL-3.0-or-later

heavy_bar_slots()
{
	return 8;
}

/* --------------------------------------------------------- host accessors */

/* Precache the authored boss idles. precachempanim is only legal before the
   first wait, so this runs from Callback_StartGameType and not from
   playbossidle itself. Both names are present in the island zone
   (zom_kaiju_idle, zom_wraith_sword_idle). */
precache()
{
	/* THE KRAKEN'S WHOLE CLIP SET, not just the idle.
	 *
	 * MEASURED 2026-11-24: on this map the animation resolver runs the NCS164
	 * path (za_island is in CODOL_ModelAnimationUsesNcs164's whitelist), and
	 * that path requires the name to be REGISTERED in the NCS18 bank by
	 * precacheMpAnim before scriptModelPlayAnim can resolve it. Only the idle
	 * was precached here, so the actor's intro, all four attacks and the outro
	 * would have been refused with "cannot play animation ... (mounted NCS18
	 * animation or unique NCS19 ATR membership is missing)".
	 *
	 * Every name below was verified to exist in animtrees/zombie_kaiju.atr
	 * (dumped from za_island.ff.zone) and to appear in NO other ATR of the
	 * zone, which is what the resolver's "exactly one tree carries it" test
	 * requires. */
	if ( codol_isModelMounted( "za_island_zombieboss_kaiju" ) )
	{
		precachempanim( "zom_kaiju_idle" );
		precachempanim( "zom_kaiju_intro" );
		precachempanim( "zom_kaiju_intro_loop" );
		precachempanim( "zom_kaiju_intro_p2" );
		precachempanim( "zom_kaiju_atk_swipe" );
		precachempanim( "zom_kaiju_atk_breath" );
		precachempanim( "zom_kaiju_atk_slam_start" );
		precachempanim( "zom_kaiju_atk_slam_hold_loop" );
		precachempanim( "zom_kaiju_atk_slam_mid" );
		precachempanim( "zom_kaiju_atk_slam_left" );
		precachempanim( "zom_kaiju_atk_slam_right" );
		precachempanim( "zom_kaiju_atk_slam_end" );
		precachempanim( "zom_kaiju_atk_rockthrow" );
		precachempanim( "zom_kaiju_outro" );
	}
	if ( codol_isModelMounted( "za_island_pirateboss" ) )
		precachempanim( "zom_wraith_sword_idle" );
	/* THE ARRIVAL BLUR. flashbang_mp is the shipped shellshock whose bloom
	   decays like the retail pod-arrival blur; shellshock() refuses a name
	   that was not precached, so it joins the init-time list. */
	precacheshellshock( "flashbang_mp" );
	/* THE BOSS MODELS. setModel raises "model %s not precached" once the
	   level is running, so the authored models join the precache list here --
	   precachemodel is only legal before the first wait, exactly like the
	   anim names above. */
	precachemodel( "tag_origin" );
	if ( codol_isModelMounted( "za_island_pirateboss" ) )
		precachemodel( "za_island_pirateboss" );
	if ( codol_isModelMounted( "za_island_zombieboss_kaiju" ) )
		precachemodel( "za_island_zombieboss_kaiju" );
	// The bar shaders are precached by _zarena_laststand::init before this call.
	level.zarena_heavy_hud = [];
	level thread hud_cleanup_on_end();
	/* THE HIT MARKER X, last on purpose. The client's own hit-feedback
	   material family lives in code_post_gfx: damage_feedback (the plain
	   white X) and kill_feedback (the red variant); the
	   generic "hitmarker" material rendered a dark backing square (user
	   report) and is not the MP crosshair X. If a name is missing from this
	   build's chain, the throw kills only this precache tail (everything
	   above already ran) and leaves level.zarena_hitmarker_ready unset, so
	   on_actor_hit stays a no-op instead of throwing once per bullet. */
	precacheshader( "damage_feedback" );
	precacheshader( "damage_feedback_headshot" );
	precacheshader( "kill_feedback" );
	precacheshader( "kill_feedback_headshot" );
	level.zarena_hitmarker_ready = true;
	codolprintln( "CoDOL zarena host: boss idle animations precached, hitmarker shaders ready" );
}

/* Load the package's schedule. The package ships its own
   gametypes/ol_island_waves.gsc holding configure() with campaignwaves /
   beachwave / beachspecial. That file is the single source of truth: this
   function just invokes it, and its bare calls land on the engine builtins
   that record the rows. */
load_package_config()
{
	maps\mp\gametypes\ol_island_waves::configure();
	codolprintln( "CoDOL zarena host: package schedule loaded (" + host_wave_count() + " waves)" );
}

host_wave_count()
{
	return codol_host_wave_total();
}

/* One schedule row as an array, from the package's beachwave() declarations
   (stored native-side). Undefined outside the declared range so
   _zarena_waves falls back to its built-in ladder. */
host_wave_row( wave )
{
	if ( wave < 1 || wave > codol_host_wave_total() )
		return undefined;

	row = [];
	row[ "count" ] = codol_host_wave_count( wave );
	row[ "interval" ] = codol_host_wave_interval( wave );
	row[ "health" ] = codol_host_wave_health( wave );
	return row;
}

/* The authored specials for one wave, in declaration order. */
host_wave_specials( wave )
{
	result = [];
	total = codol_host_special_count( wave );
	for ( i = 0; i < total; i++ )
		result[ result.size ] = codol_host_special_species( wave, i );
	return result;
}

/* ------------------------------------------------------- boss idle stage */

/* The island's own authored bosses, lifted verbatim from the
   zarena_addon_za_island.ff.zone entity block. The map places both as dormant
   actors this engine has no aitype for, so the presentation spawns script
   models at the authored origins instead:

     kraken  actor_zombie_kaiju_boss   model za_island_zombieboss_kaiju
             origin (-13592 -192 -60)  angles (0 0 0)   [offshore setpiece]
     pirate  actor_zombie_pirate_wraith model za_island_pirateboss
             origin (-7808 -3472 128)  angles (0 0 0)   [pirate ship area]

   The wave 17 kraken fight happens around the offshore one; the pirate stands
   by its ship for the beach campaign. */
boss_idle_spot( kind )
{
	spot = [];
	if ( kind == "kraken" )
	{
		spot[ "origin" ] = ( -13592, -192, -60 );
		spot[ "angles" ] = ( 0, 0, 0 );
		spot[ "model" ] = "za_island_zombieboss_kaiju";
	}
	else if ( kind == "pirate" )
	{
		spot[ "origin" ] = ( -7808, -3472, 128 );
		spot[ "angles" ] = ( 0, 0, 0 );
		spot[ "model" ] = "za_island_pirateboss";
	}
	return spot;
}

/* opening(): the package's gametypes/ol_island_bosses.gsc entry point, run
   once per match. Its playbossidle() calls are engine builtins that only
   RECORD the (kind, anim) pairs -- the presentation happens here: a script
   model is spawned at the authored spot, given the authored model, and plays
   the authored idle. Replacing the package file is enough to retune what
   plays; replacing this file changes how. */
opening_once()
{
	level endon( "zarena_end_game" );
	if ( isDefined( level.zarena_boss_idle_done ) && level.zarena_boss_idle_done )
		return;
	level.zarena_boss_idle_done = true;
	if ( getDvar( "mapname" ) != "za_island" )
		return;

	maps\mp\gametypes\ol_island_bosses::opening();

	/* THE BOSS PROPS, restored. The earlier teardown was a false positive: the
	   playanim warning printed the entity's model as '' / the wire model
	   because the native read the CS_MODELS slot number as an SL string
	   handle (fixed native-side); setModel itself had bound the authored
	   models correctly. The props render from the authored model set; the
	   idle animation plays when the animtree resolves and the prop simply
	   holds its bind pose when it does not. */
	level.zarena_boss_props = [];
	total = codol_host_bossidle_count();
	for ( i = 0; i < total; i++ )
	{
		kind = codol_host_bossidle_kind( i );
		idle_anim = codol_host_bossidle_anim( i );
		/* THE KRAKEN STAGE PROP IS OFF. MEASURED 2026-11-24: the mounted
		 * za_island_zombieboss_kaiju prop never resolves its idle clip
		 * ("cannot play animation 'zom_kaiju_idle' (mounted NCS18 animation or
		 * unique NCS19 ATR membership is missing)") and, being a second
		 * multi-megabyte actor model placed at the authored waterline, it was
		 * also the largest single thing this map put on screen for no gameplay
		 * reason -- the boss fight is not driven from here. The pirate prop is
		 * untouched: it resolves and is part of the beach presentation. */
		if ( kind == "kraken" )
		{
			codolprintln( "CoDOL zarena host: kraken stage prop skipped" );
			continue;
		}
		spot = boss_idle_spot( kind );
		if ( !isDefined( spot ) )
		{
			codolprintln( "CoDOL zarena host: no authored spot for boss " + kind + "; idle skipped" );
			continue;
		}

		prop = spawn( "script_model", spot[ "origin" ] );
		prop.angles = spot[ "angles" ];
		prop setModel( spot[ "model" ] );
		level.zarena_boss_props[ level.zarena_boss_props.size ] = prop;
		wait( 0.05 );
		prop scriptmodelplayanim( idle_anim );
		codolprintln( "CoDOL zarena host: boss idle " + kind + " model " + spot[ "model" ] + " anim " + idle_anim + " at " + spot[ "origin" ] );
	}
}

/* --------------------------------------------- attacker hit marker beat */

/* THE ATTACKER'S HIT MARKER X. The C1 client has no hit-marker channel for
   actors (client REA 2026-11-21), so the native pain/death hooks run this on
   the attacker with (victim, hitLoc, lethal). The behaviour is a verbatim
   port of the game's own maps/mp/gametypes/_damagefeedback.gsc - the MP hit
   feedback IS a server-side hud elem, so zarena draws exactly what MP draws:
   the persistent 24x48 element parked invisible at the crosshair
   (x/y=-12, alpha=0, archived), damage_feedback for a live hit,
   kill_feedback for a kill, colour never tinted (the kill art is already
   red), one second fade, and the kill art wins for its whole frame. Head
   hits swap in the canonical *_headshot art - the shipped materials bake the
   double X into the same 1:2 canvas (unpacked: damage_feedback_headshot is
   two white X, kill_feedback_headshot two red X), so the element only
   changes shader, exactly like MP's updateDamageFeedback headshot branches.
   The dispatcher sends hitLoc as the raw hitLocation_t enum (helmet=1,
   head=2, neck=3); neck is not a headshot, matching MP's isHeadShot. */
on_actor_hit( victim, hit_loc, lethal )
{
	self endon( "disconnect" );
	if ( !isDefined( level.zarena_hitmarker_ready ) || !level.zarena_hitmarker_ready )
		return;

	if ( !isDefined( self.zarena_hitmarker ) )
	{
		marker = newClientHudElem( self );
		marker.x = -12;
		marker.y = -12;
		marker.horzAlign = "center";
		marker.vertAlign = "middle";
		marker.alpha = 0;
		marker.archived = true;
		marker.foreground = true;
		marker.hidewheninmenu = true;
		marker setShader( "damage_feedback", 24, 48 );
		self.zarena_hitmarker = marker;
	}

	headshot = hit_loc == 1 || hit_loc == 2;
	/* The kill art wins for its whole frame: a killing bullet also runs the
	 * pain hook first, and the white art must not replace it. */
	if ( lethal )
	{
		if ( headshot )
		{
			self.zarena_hitmarker setShader( "kill_feedback_headshot", 24, 48 );
			self.zarena_hitmarker.color = ( 1, 1, 1 );
			self.zarena_hitmarker.alpha = 1;
			self.zarena_hitmarker fadeOverTime( 1 );
			self.zarena_hitmarker.alpha = 0;
			/* Sound last: an unknown alias aborts this thread, and everything
			 * above must already be done. Canonical headshot kills play
			 * mp_headshot instead of mp_hit_kill. */
			self playlocalsound( "mp_headshot" );
		}
		else
		{
			self.zarena_hitmarker setShader( "kill_feedback", 24, 48 );
			self.zarena_hitmarker.color = ( 1, 1, 1 );
			self.zarena_hitmarker.alpha = 1;
			self.zarena_hitmarker fadeOverTime( 1 );
			self.zarena_hitmarker.alpha = 0;
			self playlocalsound( "mp_hit_kill" );
		}
	}
	else if ( headshot )
	{
		self.zarena_hitmarker setShader( "damage_feedback_headshot", 24, 48 );
		self.zarena_hitmarker.color = ( 1, 1, 1 );
		self.zarena_hitmarker.alpha = 1;
		self.zarena_hitmarker fadeOverTime( 1 );
		self.zarena_hitmarker.alpha = 0;
		self playlocalsound( "MP_hit_alert" );
	}
	else
	{
		self.zarena_hitmarker setShader( "damage_feedback", 24, 48 );
		self.zarena_hitmarker.color = ( 1, 1, 1 );
		self.zarena_hitmarker.alpha = 1;
		self.zarena_hitmarker fadeOverTime( 1 );
		self.zarena_hitmarker.alpha = 0;
		self playlocalsound( "MP_hit_alert" );
	}
}

/* -------------------------------------- actor damage numbers / Heavy HUD */

// Four five-element popups per seat reserve 20 of the 31 current HUD slots.
on_actor_damage_committed( amount, point, headshot )
{
	if ( level.gameEnded || self.sessionstate != "playing" || amount <= 0 )
		return;
	if ( !isDefined( self.zarena_damage_hud ) )
		self init_damage_hud();
	state = self.zarena_damage_hud;
	slot = state.next;
	state.next = ( slot + 1 ) % state.popups.size;
	self thread show_damage_number( state.popups[ slot ], slot, amount, headshot );
}

init_damage_hud()
{
	state = spawnStruct();
	state.next = 0;
	state.popups = [];
	for ( slot = 0; slot < 4; slot++ )
	{
		popup = spawnStruct();
		popup.values = [];
		for ( layer = 0; layer < 5; layer++ )
		{
			h = newClientHudElem( self );
			world_hud_align( h );
			h.horzAlign = "center";
			h.vertAlign = "middle";
			h.archived = false;
			h.font = "objective";
			h.fontScale = 1.2;
			h.alpha = 0;
			h.color = ( 0.04, 0.025, 0.01 );
			h.sort = 11;
			popup.values[ layer ] = h;
		}
		popup.values[ 4 ].sort = 12;
		state.popups[ slot ] = popup;
	}
	self.zarena_damage_hud = state;
	self thread damage_hud_on_disconnect( state );
}

show_damage_number( popup, slot, amount, headshot )
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	event = "zarena_damage_number_" + slot;
	self notify( event );
	self endon( event );

	color = ( 1, 1, 1 );
	if ( headshot )
		color = ( 1, 0.5, 0.12 );
	popup.values[ 4 ].color = color;
	drift = randomFloatRange( -12, 12 );
	for ( layer = 0; layer < popup.values.size; layer++ )
	{
		h = popup.values[ layer ];
		x = -27 + slot * 18;
		y = -20 - ( slot % 2 ) * 8;
		if ( layer < 4 )
		{
			x += -0.35 + ( layer % 2 ) * 0.7;
			y += -0.35 + int( layer / 2 ) * 0.7;
		}
		h moveOverTime( 0.001 );
		h.x = x;
		h.y = y;
		h setValue( amount );
		h fadeOverTime( 0.001 );
		h.alpha = 1;
		h moveOverTime( 0.6 );
		h.x = x + drift;
		h.y = y - 42;
	}
	wait 0.3;
	for ( i = 0; i < popup.values.size; i++ )
	{
		h = popup.values[ i ];
		h fadeOverTime( 0.3 );
		h.alpha = 0;
	}
}

damage_hud_on_disconnect( state )
{
	level endon( "zarena_end_game" );
	self waittill( "disconnect" );
	destroy_damage_hud( state );
}

destroy_damage_hud( state )
{
	for ( i = 0; i < state.popups.size; i++ )
	{
		popup = state.popups[ i ];
		for ( j = 0; j < popup.values.size; j++ )
		{
			h = popup.values[ j ];
			if ( isDefined( h ) )
				h destroy();
		}
	}
}

/* WHY THE BAR HAS TWO PLACEMENT FORMS.
 *
 * Measured 2026-11-27 on one heavy, three elements in the same frame: a
 * MATERIAL element at a fixed screen position draws, while the same element
 * with setTargetEnt -- pointed at an actor, at a published script_model
 * anchor, at different heights -- draws nothing. A plain material element
 * cannot be world-anchored on this client.
 *
 * What CAN be world-anchored is the WAYPOINT type (setWaypoint + setTargetEnt),
 * which is the form the stock last-stand/revive icons use. That form has the
 * client project the entity every rendered frame, so it is the only way to
 * keep the bar welded to the head while the camera swings -- the server
 * samples at 20 Hz and any server-computed position lags a tick, which the
 * user saw as "丢帧跟随" and "晃动视角就不再头上". The same type also honours
 * the client's visibility test, so a heavy behind cover stops drawing.
 *
 * The server-projected form is kept behind zarena_heavy_bar_mode 1 because it
 * is the one proven to render; mode 0 (default) is the waypoint.
 *
 * HUD canvas is 640x480 in this build (the tinted fullscreen quad that
 * finally covered the screen used 1280x960 for the same canvas). */
HUD_CANVAS_W()
{
	return 640.0;
}

HUD_CANVAS_H()
{
	return 480.0;
}

/* The white frame and the red fill it holds. 68 is the unpacked width of the
 * shipped progress_bar_bg art; the fill keeps a 2-unit margin on each side so
 * a full bar never touches the frame's own border. */
HEAVY_BAR_OUTER()
{
	return 68;
}

HEAVY_BAR_INNER()
{
	return 64;
}

/* Each position write is a moveOverTime interpolation of this length.
 * It must equal the resample interval, not exceed it: moveOverTime stores the
 * element's CURRENT x/y as the "from" point, so a longer duration meant the
 * element was still mid-flight when the next write arrived, snapped back to
 * the old target and started again -- the "丢帧跟随" the user reported even
 * after interpolation was added. Matching 0.05 makes each leg finish exactly
 * as the next one starts, so the motion is continuous. */
HEAVY_BAR_GLIDE()
{
	return 0.05;
}

/* THE TWO WAYS THIS BAR CAN BE PLACED.
 *
 * 0 -- WAYPOINT. setWaypoint + setTargetEnt makes the CLIENT project the
 *    entity every rendered frame. MEASURED 2026-11-27: it draws NOTHING on
 *    this client ("血条没了"), so it is not the default.
 * 1 (default) -- SERVER PROJECTION. The server computes the screen position
 *    and moves a plain screen element. This is the form that renders.
 *
 * The waypoint form would have solved camera lag and occlusion for free, but
 * since it does not draw, both have to be handled here: the lift is scaled by
 * distance so the bar stays on the head at any range, and a bullet trace
 * hides it behind geometry. */
HEAVY_BAR_MODE()
{
	return getDvarInt( "zarena_heavy_bar_mode", 1 );
}

/* Feet to just above the head, in world units. j_head already sits at the
 * skull, so this is only a small clearance; the earlier 55/118 put the bar
 * most of a screen above him ("离的太远了"). */
HEAVY_BAR_LIFT()
{
	return getDvarFloat( "zarena_heavy_bar_lift", 8 );
}

HEAVY_BAR_FOVH()
{
	return getDvarFloat( "zarena_heavy_bar_fovh", 65 );
}

/* World units to canvas pixels at one unit of depth. */
heavy_bar_scale()
{
	return ( HUD_CANVAS_W() / 2 ) / tan( HEAVY_BAR_FOVH() / 2 );
}

/* Screen position of a world point for `player`, in HUD canvas units, with
 * x/y measured from the canvas centre. Returns a struct because GSC arrays
 * are passed by value -- writing into a caller's array would be lost.
 *
 * THE SCALE IS HALF-WIDTH OVER TAN(HALF-FOV), NOT HALF-HEIGHT OVER ANYTHING.
 * The first version used H*tan(h/2)*4/3 = 408, which is 19 % short of the true
 * 320/tan(32.5) = 502; every projection therefore landed closer to the screen
 * centre than the real head. tan() here takes degrees. */
heavy_bar_project( player, point )
{
	result = spawnStruct();
	result.visible = false;
	result.x = 0;
	result.y = 0;
	result.depth = 0;
	cam = player.origin + ( 0, 0, player getPlayerViewHeight() );
	angles = player getPlayerAngles();
	forward = anglestoforward( angles );
	delta = point - cam;
	depth = vectordot( delta, forward );
	result.depth = depth;
	if ( depth < 1 )
		return result;
	right = anglestoright( angles );
	up = anglestoup( angles );
	scale = heavy_bar_scale();
	result.x = vectordot( delta, right ) * scale / depth;
	/* Unary minus on a call is a parse error in this compiler. */
	result.y = 0 - vectordot( delta, up ) * scale / depth;
	result.visible = true;
	return result;
}

world_hud_align( h )
{
	h.horzAlign = "fullscreen";
	h.vertAlign = "fullscreen";
	h.alignX = "center";
	h.alignY = "middle";
	h.foreground = true;
	h.hidewheninmenu = true;
}

// A level-owned thread still cleans up if its actor is deleted or culled.
// Eight bars reserve 16 archival slots per client, plus the first heavy's
// two-element actor probe.
/* The bar used to require a j_head tag. The goliath bodies are their own rig:
 * codol_hasTag("j_head") answers false on them, so every 胖子 spawned without a
 * bar ("胖子血条我们也没有"). Anchor over the origin when no head tag resolves. */
heavy_bar_head_tag( actor )
{
	if ( actor codol_hasTag( "j_head" ) )
		return "j_head";
	if ( actor codol_hasTag( "tag_head" ) )
		return "tag_head";
	if ( actor codol_hasTag( "j_neck" ) )
		return "j_neck";
	return "";
}

heavy_bar_anchor_origin( actor, tag )
{
	if ( !isDefined( actor ) )
		return ( 0, 0, 0 );
	if ( tag != "" )
		return actor getTagOrigin( tag );
	return actor.origin + ( 0, 0, 110 );
}

track_heavy_health()
{
	if ( !isDefined( level.zarena_heavy_hud ) || level.gameEnded ||
	     isDefined( self.zarena_heavy_hud_tracked ) || !isDefined( self.origin ) )
		return;

	for ( slot = 0; slot < heavy_bar_slots(); slot++ )
	{
		if ( isDefined( level.zarena_heavy_hud[ slot ] ) )
			continue;
		self.zarena_heavy_hud_tracked = true;
		level thread update_heavy_health( self, slot );
		return;
	}
}

update_heavy_health( actor, slot )
{
	level endon( "zarena_end_game" );
	if ( !isDefined( actor ) )
	{
		level.zarena_heavy_hud[ slot ] = undefined;
		return;
	}
	bar = spawnStruct();
	level.zarena_heavy_hud[ slot ] = bar;
	bar.target = actor;
	bar.rows = [];
	/* THE SERVER-PROJECTED BAR, RESTORED. Every native route is now disproven:
	 * setTargetEnt draws nothing, waypoint draws nothing, ui_zhunt_zombie_hp
	 * drew nothing with an entity number or slot 1, and the numeric dvar sweep
	 * only lit other modes' widgets (the orange boss frame) while breaking the
	 * player's own laststand UI. What actually renders is a plain screen
	 * element the server positions by projecting the head point: lift 8 keeps
	 * it on the crown, the glide equals the 50 ms resample so it does not
	 * step, and a bullet trace hides it behind cover. */
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( !isDefined( player ) )
			continue;
		row = spawnStruct();
		row.player = player;
		row.shown = false;
		row.back = newClientHudElem( player );
		row.back.horzAlign = "center";
		row.back.vertAlign = "middle";
		row.back.alignX = "center";
		row.back.alignY = "middle";
		row.back.x = 0;
		row.back.y = 0;
		row.back.archived = true;
		row.back.foreground = true;
		row.back.hidewheninmenu = true;
		row.back.sort = 8;
		row.back.alpha = 0;
		row.back setShader( "progress_bar_bg", HEAVY_BAR_OUTER(), 8 );
		row.fill = newClientHudElem( player );
		row.fill.horzAlign = "center";
		row.fill.vertAlign = "middle";
		row.fill.alignX = "center";
		row.fill.alignY = "middle";
		row.fill.x = 0 - HEAVY_BAR_INNER() / 2;
		row.fill.y = 0;
		row.fill.archived = true;
		row.fill.foreground = true;
		row.fill.hidewheninmenu = true;
		row.fill.sort = 9;
		row.fill.alpha = 0;
		row.fill.color = ( 1, 0.15, 0.15 );
		row.fill setShader( "progress_bar_fill", HEAVY_BAR_INNER(), 4 );
		bar.rows[ bar.rows.size ] = row;
	}
	codolprintln( "CoDOL zarena heavy bar: slot " + slot + " projected rows " + bar.rows.size );

	last_width = 0;
	while ( isDefined( actor ) && isAlive( actor ) && actor.health > 0 && !level.gameEnded )
	{
		head = heavy_bar_anchor_origin( actor, heavy_bar_head_tag( actor ) ) + ( 0, 0, HEAVY_BAR_LIFT() );
		width = int( HEAVY_BAR_INNER() * actor.health / max( 1, actor.maxhealth ) + 0.5 );
		width = int( max( 1, min( HEAVY_BAR_INNER(), width ) ) );
		if ( width != last_width )
		{
			for ( i = 0; i < bar.rows.size; i++ )
				bar.rows[ i ].fill setShader( "progress_bar_fill", width, 4 );
			last_width = width;
		}
		for ( i = 0; i < bar.rows.size; i++ )
		{
			row = bar.rows[ i ];
			if ( !isDefined( row.player ) )
				continue;
			/* OCCLUSION at 10 Hz: these elements draw with no depth test, so
			 * a bullet trace from the eye to the head decides visibility. */
			if ( !isDefined( row.checked_at ) || getTime() - row.checked_at >= 100 )
			{
				row.checked_at = getTime();
				cam = row.player.origin + ( 0, 0, row.player getPlayerViewHeight() );
				row.blocked = !bulletTracePassed( cam, head, false, row.player );
			}
			p = heavy_bar_project( row.player, head );
			if ( ( isDefined( row.blocked ) && row.blocked ) || !p.visible ||
			     abs( p.x ) > HUD_CANVAS_W() / 2 || abs( p.y ) > HUD_CANVAS_H() / 2 )
			{
				if ( row.shown )
				{
					row.back.alpha = 0;
					row.fill.alpha = 0;
					row.shown = false;
				}
				continue;
			}
			row.back moveOverTime( HEAVY_BAR_GLIDE() );
			row.back.x = p.x;
			row.back.y = p.y;
			row.fill moveOverTime( HEAVY_BAR_GLIDE() );
			row.fill.x = p.x - HEAVY_BAR_INNER() / 2;
			row.fill.y = p.y;
			if ( !row.shown )
			{
				row.back.alpha = 0.75;
				row.fill.alpha = 1;
				row.shown = true;
			}
		}
		wait 0.05;
	}
	codolprintln( "CoDOL zarena heavy bar end: ent " + actor getEntityNumber() );
	destroy_heavy_health( slot );
	level.zarena_heavy_hud[ slot ] = undefined;
}

destroy_heavy_health( slot )
{
	bar = level.zarena_heavy_hud[ slot ];
	if ( !isDefined( bar ) )
		return;
	for ( i = 0; i < bar.rows.size; i++ )
	{
		row = bar.rows[ i ];
		if ( isDefined( row.back ) )
			row.back destroy();
		if ( isDefined( row.fill ) )
			row.fill destroy();
	}
	level.zarena_heavy_hud[ slot ] = undefined;
}

hud_cleanup_on_end()
{
	level waittill( "zarena_end_game" );
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( isDefined( player ) && isDefined( player.zarena_damage_hud ) )
		{
			destroy_damage_hud( player.zarena_damage_hud );
			player.zarena_damage_hud = undefined;
		}
	}
	for ( slot = 0; slot < heavy_bar_slots(); slot++ )
		destroy_heavy_health( slot );
}

/* --------------------------------------------- arrival third-person beat */

/* The beach_intro_camera transform comes from the island addon. Keep this
 * call synchronous with insertion so the logo never covers the linked shot. */
region_starts( region )
{
	// The coliseum has one arena with four authored player starts.
	if ( getDvar( "mapname" ) == "za_coliseum" )
		return maps\mp\gametypes\_zarena::coliseum_start_positions();
	// Allied starts from the island addon, grouped by area.
	points = [];
	if ( region == "jungle" )
	{
		points[ 0 ] = ( -6880, -176, 309.2 );
		points[ 1 ] = ( -6880, -96, 304 );
		points[ 2 ] = ( -6880, -16, 304 );
		points[ 3 ] = ( -6880, 64, 310 );
	}
	else if ( region == "cavern" )
	{
		points[ 0 ] = ( -4224, 344, 533.4 );
		points[ 1 ] = ( -4208, 456, 530.8 );
		points[ 2 ] = ( -4480, 376, 524 );
		points[ 3 ] = ( -4512, 536, 519.3 );
	}
	else if ( region == "fortress" )
	{
		points[ 0 ] = ( -2068.2, 323.8, 631.7 );
		points[ 1 ] = ( -2167.6, 200.4, 623.8 );
		points[ 2 ] = ( -2131.7, 288.3, 620 );
		points[ 3 ] = ( -1963.8, 252.2, 628 );
	}
	else
		points = maps\mp\gametypes\_zarena::get_pod_surface_positions();
	return points;
}

region_spawn_angles( region, index )
{
	if ( getDvar( "mapname" ) == "za_coliseum" )
	{
		angles = maps\mp\gametypes\_zarena::coliseum_start_angles();
		return angles[ index % angles.size ];
	}
	if ( region == "beach" || region == "final_beach" )
		return ( 0, 180, 0 );
	if ( region == "fortress" )
	{
		if ( index == 1 )
			return ( 0, 305, 0 );
		if ( index == 3 )
			return ( 0, 290, 0 );
		return ( 0, 295, 0 );
	}
	return ( 0, 0, 0 );
}

region_camera_transform( region )
{
	shot = [];
	if ( region == "jungle" )
	{
		shot[ "origin" ] = ( -5644, 644, 740 );
		shot[ "focus" ] = ( -6152, 8, 596 );
	}
	else if ( region == "cavern" )
	{
		shot[ "origin" ] = ( -4056, 292, 796 );
		shot[ "focus" ] = ( -3752, -200, 596 );
	}
	else if ( region == "fortress" )
	{
		shot[ "origin" ] = ( 716, 464, 996 );
		shot[ "focus" ] = ( -872, -832, 796 );
	}
	else
	{
		shot[ "origin" ] = ( -9224, -848, 512 );
		shot[ "focus" ] = ( -8705, -129.15, 135.5 );
	}
	return shot;
}

arrival_camera( player, focus, hold_seconds )
{
	player endon( "disconnect" );
	level endon( "zarena_end_game" );

	/* beach_intro_camera is a script_struct in the island addon, not an
	 * entity that getEntArray can find. Use its authored transform on this map. */
	if ( getDvar( "mapname" ) == "za_island" )
	{
		start = ( -9224, -848, 512 );
		/* Keep the authored vantage but frame the row of pod exits below it. */
		camera_angles = vectorToAngles( focus - start );
	}
	else
	{
		back = anglesToForward( player.angles );
		start = player.origin - ( back[ 0 ] * 640, back[ 1 ] * 640, 0 );
		start = ( start[ 0 ], start[ 1 ], player.origin[ 2 ] + 380 );
		camera_angles = player.angles;
	}

	plans = [];
	plans[ 0 ] = player;
	camera_hold( plans, start, camera_angles, hold_seconds, true );
}

// A tagged model produces a networked carrier, even for a geometry-free shot.
camera_hold( players, origin, angles, seconds, island_title, region_splash )
{
	camera = spawn( "script_model", origin );
	if ( !isDefined( camera ) )
		return;
	camera setModel( "tag_origin" );
	camera.angles = angles;
	wait 0.05;
	for ( i = 0; i < players.size; i++ )
	{
		if ( isDefined( players[ i ] ) && isAlive( players[ i ] ) )
		{
			players[ i ] cameralinkto( camera, "tag_origin" );
			if ( isDefined( island_title ) && island_title )
				maps\mp\gametypes\_zarena_present::start_island_title( players[ i ] );
		}
	}
	codolprintln( "CoDOL zarena host: tagged camera " + camera getEntityNumber() + " origin=" + camera.origin + " angles=" + camera.angles );
	if ( isDefined( region_splash ) && region_splash > 0 )
	{
		pending = [];
		for ( i = 0; i < players.size; i++ )
			pending[ i ] = true;
		deadline = getTime() + 1000;
		for ( ;; )
		{
			waiting = false;
			for ( i = 0; i < players.size; i++ )
			{
				player = players[ i ];
				if ( !pending[ i ] || !isDefined( player ) || !isAlive( player ) )
					continue;
				if ( !player codol_zarenaSplashReceived( region_splash ) )
				{
					waiting = true;
					continue;
				}
				pending[ i ] = false;
				maps\mp\gametypes\_zarena_present::start_region_splash( player );
			}
			if ( !waiting || getTime() >= deadline )
				break;
			wait 0.05;
		}
		if ( waiting )
			codolprintln( "CoDOL zarena present: regional splash snapshot timeout " + region_splash );
	}
	wait( seconds );
	for ( i = 0; i < players.size; i++ )
	{
		if ( isDefined( players[ i ] ) )
		{
			if ( isDefined( island_title ) && island_title )
				maps\mp\gametypes\_zarena_present::end_island_title( players[ i ] );
			if ( isDefined( region_splash ) && region_splash > 0 )
				maps\mp\gametypes\_zarena_present::end_region_splash( players[ i ] );
			players[ i ] cameraunlink();
		}
	}
	camera delete();
}
