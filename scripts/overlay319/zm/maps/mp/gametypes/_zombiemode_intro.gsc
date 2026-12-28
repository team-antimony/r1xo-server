// Encoding: GBK (required for Build 1649370 client HUD wire strings).
// Original Build164 assets; presentation reconstructed from BV1P64y1X7mr
// P1 24.25-44.75s. Timings/layout are video estimates, not recovered script.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	map = getDvar( "mapname" );
	level.zm_intro_lines = story_lines( map );
	if ( level.zm_intro_lines.size == 0 )
		return;
	precacheShader( "black" );
	level.zm_intro_travel_fx = loadFx( "maps/zombie/fx_zombie_spatial_switching" );
	level.zm_intro_flash_fx = loadFx( "maps/zombie/fx_zombie_spatial_switching_flash" );
	if ( map != "zm_theater_sh" )
		for ( i = 0; i < level.zm_intro_lines.size; i++ )
			precacheString( level.zm_intro_lines[ i ] );
	level thread cleanup_on_end();
}

story_lines( mapname )
{
	lines = [];
	switch ( mapname )
	{
	case "zm_prototype_sh":
		lines[ 0 ] = &"ZOMBIE_STORY_INTRO_PROTO1";
		lines[ 1 ] = &"ZOMBIE_STORY_INTRO_PROTO2";
		lines[ 2 ] = &"ZOMBIE_STORY_INTRO_PROTO3";
		lines[ 3 ] = &"ZOMBIE_STORY_INTRO_PROTO4";
		break;
	case "zm_asylum_sh":
		lines[ 0 ] = &"ZOMBIE_STORY_INTRO_ASYLUM1";
		lines[ 1 ] = &"ZOMBIE_STORY_INTRO_ASYLUM2";
		lines[ 2 ] = &"ZOMBIE_STORY_INTRO_ASYLUM3";
		lines[ 3 ] = &"ZOMBIE_STORY_INTRO_ASYLUM4";
		break;
	case "zm_sumpf_sh":
		lines[ 0 ] = &"ZOMBIE_STORY_INTRO_SWAMP1";
		lines[ 1 ] = &"ZOMBIE_STORY_INTRO_SWAMP2";
		lines[ 2 ] = &"ZOMBIE_STORY_INTRO_SWAMP3";
		lines[ 3 ] = &"ZOMBIE_STORY_INTRO_SWAMP4";
		break;
	case "zm_factory_sh":
		lines[ 0 ] = &"ZOMBIE_STORY_INTRO_FACTORY1";
		lines[ 1 ] = &"ZOMBIE_STORY_INTRO_FACTORY2";
		lines[ 2 ] = &"ZOMBIE_STORY_INTRO_FACTORY3";
		lines[ 3 ] = &"ZOMBIE_STORY_INTRO_FACTORY4";
		break;
	case "zm_theater_sh":
		lines[ 0 ] = "加里克剧院";
		lines[ 1 ] = "剧院里的灯已经熄灭。";
		lines[ 2 ] = "到后台恢复供电，打开舞台通道。";
		lines[ 3 ] = "守住入口，别让尸群冲散小队。";
		break;
	}
	return lines;
}

on_spawn()
{
	if ( isDefined( self.zm_intro_started ) || level.gameEnded ||
		level.zm_intro_lines.size == 0 )
		return;
	// Persist across deaths and respawns, just like the Cortex intro voice.
	self.zm_intro_started = true;
	self.zm_intro_hud = [];
	self.zm_intro_blocking = true;
	self.freeze_intro_controls = true;
	self freezeControls( true );

	black = newClientHudElem( self );
	black.x = 0;
	black.y = 0;
	black.horzAlign = "fullscreen";
	black.vertAlign = "fullscreen";
	black.foreground = true;
	black.hidewheninmenu = true;
	black.sort = 100;
	black setShader( "black", 640, 480 );
	black.color = ( 0, 0, 0 );
	black.alpha = 1;
	self.zm_intro_black = black;
	self.zm_intro_view = spawnStruct();
	self.zm_intro_stage = "blackout";
	self thread cleanup_on_disconnect( self.zm_intro_view );
	self thread cancel_on_event( "death" );
	self thread cancel_on_event( "player_downed" );
	// Native disconnect destroys client HUD elements before releasing the
	// entity. A resumed cleanup thread would write fields on a removed self.
	self thread cancel_on_event( "zm_intro_respawn" );
	self thread present();
	codolPrintLn( "CoDOL zm intro: begin " + getDvar( "mapname" ) );
}

present()
{
	self endon( "disconnect" );
	self endon( "zm_intro_cancel" );
	level endon( "end_game" );

	// The reference writes the story ON black before revealing the tunnel.
	self thread release_view();
	wait 0.4;
	self story();
}

release_view()
{
	self endon( "disconnect" );
	self endon( "zm_intro_cancel" );
	level endon( "end_game" );

	wait 3.0;
	view = self.zm_intro_view;
	look = self getPlayerAngles();
	forward = anglesToForward( look );
	up = anglesToUp( look );
	origin = self getEye() + forward * 48;
	// Keep the first-person weapon and the authored spawn. Only this player
	// sees the tunnel; its original graph must face back toward the eye.
	view.travel = spawnFx( level.zm_intro_travel_fx, origin, forward * -1, up );
	view.travel hide();
	view.travel showToPlayer( self );
	triggerFx( view.travel );
	self.zm_intro_vision = true;
	self visionSetNakedForPlayer( "zm_begin", 0 );
	self.zm_intro_sound = true;
	self playLocalSound( "zmb_gersh_teleporter_go_2d" );
	self.zm_intro_stage = "travel";
	self.zm_intro_black fadeOverTime( 0.25 );
	self.zm_intro_black.alpha = 0;
	codolPrintLn( "CoDOL zm intro: private blue tunnel after black story" );
	wait 0.25;
	self.zm_intro_black destroy();
	self.zm_intro_black = undefined;
	wait 0.75;
	view.travel delete();
	view.travel = undefined;
	view.flash = spawnFx( level.zm_intro_flash_fx, origin, forward * -1, up );
	view.flash hide();
	view.flash showToPlayer( self );
	triggerFx( view.flash );
	self.zm_intro_stage = "arrival";
	self restore_vision( 1.5 );
	codolPrintLn( "CoDOL zm intro: arrival flash and map vision recovery" );
	wait 0.5;
	self release_controls();
	self.zm_intro_blocking = false;
	self.zm_intro_stage = "ready";
	codolPrintLn( "CoDOL zm intro: view released" );
	wait 1.0;
	delete_view_entities( view );
	self.zm_intro_vision = false;
	self clear_arrival_sound();
}

story()
{
	for ( i = 0; i < level.zm_intro_lines.size; i++ )
	{
		// Draw each line once: offset copies duplicate the client's glyph outlines.
		line = newClientHudElem( self );
		line.x = 8;
		// User feedback: keep the first line fixed, give smaller text more air.
		line.y = 284 + i * 26;
		line.alignX = "left";
		line.alignY = "bottom";
		// The story is inset from the physical screen edge, not its HUD safe area.
		line.horzAlign = "fullscreen";
		line.vertAlign = "fullscreen";
		// Original numeric family4 selects the embedded Chinese ZongYi face.
		line.font = "big";
		line.fontScale = 1.8;
		line.color = ( 0.2, 0.65, 1 );
		line.glowColor = ( 0, 0, 0 );
		line.glowAlpha = 0;
		line.foreground = true;
		line.hidewheninmenu = true;
		// Damage feedback reserves the current HUD bank.
		line.archived = true;
		// Story remains readable during both the blackout and the white flash.
		line.sort = 110;
		line setText( level.zm_intro_lines[ i ] );
		line.alpha = 0;
		line fadeOverTime( 0.2 );
		line.alpha = 1;
		// Plain text avoids the client's white pulse/typewriter halo.
		self.zm_intro_hud[ i ] = line;
		codolPrintLn( "CoDOL zm intro: story line " + i );
		wait 0.8;
	}
	// Preserve the shared 19.9s fade start and 20.4s cleanup time.
	wait 16.3;
	for ( i = 0; i < self.zm_intro_hud.size; i++ )
	{
		line = self.zm_intro_hud[ i ];
		line fadeOverTime( 0.5 );
		line.alpha = 0;
	}
	wait 0.5;
	codolPrintLn( "CoDOL zm intro: complete" );
	self thread cleanup();
}

delete_view_entities( view )
{
	if ( isDefined( view.travel ) )
		view.travel delete();
	view.travel = undefined;
	if ( isDefined( view.flash ) )
		view.flash delete();
	view.flash = undefined;
}

cleanup_on_disconnect( view )
{
	self endon( "zm_intro_cancel" );
	self waittill( "disconnect" );
	// Native disconnect already owns client HUD destruction. Retain only the
	// independent FX references; never read/write self after its removal.
	delete_view_entities( view );
}

restore_vision( duration )
{
	if ( isDefined( self.zm_intro_vision ) && self.zm_intro_vision )
	{
		self visionSetNakedForPlayer( "", duration );
		// Retain ownership during the blend so an interruption can snap back
		// to the map instead of leaving the arrival treatment fading on death.
		if ( duration == 0 )
			self.zm_intro_vision = false;
	}
}

clear_arrival_sound()
{
	if ( isDefined( self.zm_intro_sound ) && self.zm_intro_sound )
	{
		self.zm_intro_sound = false;
		self stopLocalSound( "zmb_gersh_teleporter_go_2d" );
	}
}

release_controls()
{
	if ( isDefined( self.freeze_intro_controls ) && self.freeze_intro_controls )
	{
		self.freeze_intro_controls = false;
		// Endgame owns the intermission freeze once it publishes gameEnded.
		if ( !level.gameEnded )
			self freezeControls( false );
	}
}

cleanup()
{
	self notify( "zm_intro_cancel" );
	if ( isDefined( self.zm_intro_black ) )
		self.zm_intro_black destroy();
	self.zm_intro_black = undefined;
	if ( isDefined( self.zm_intro_hud ) )
	{
		for ( i = 0; i < self.zm_intro_hud.size; i++ )
		{
			if ( isDefined( self.zm_intro_hud[ i ] ) )
				self.zm_intro_hud[ i ] destroy();
		}
	}
	self.zm_intro_hud = [];
	if ( isDefined( self.zm_intro_view ) )
		delete_view_entities( self.zm_intro_view );
	self.zm_intro_view = undefined;
	self restore_vision( 0 );
	self clear_arrival_sound();
	self release_controls();
	self.zm_intro_blocking = false;
	self.zm_intro_stage = "complete";
}

cancel_on_event( event )
{
	self endon( "disconnect" );
	self endon( "zm_intro_cancel" );
	level endon( "end_game" );
	self waittill( event );
	self thread cleanup();
}

cleanup_on_end()
{
	level waittill( "end_game" );
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
		players[ i ] cleanup();
}
