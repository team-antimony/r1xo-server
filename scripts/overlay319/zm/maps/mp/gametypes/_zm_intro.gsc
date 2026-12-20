// Clean-room ZM blackout intro, waiting label, story lines, and join portal.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.zm_intro_lines = intro_story_lines( getDvar( "mapname" ) );
	precacheShader( "black" );
	precacheString( &"ZOMBIE_WAITING_FOR_PLAYERS" );
	level.zm_intro_travel_fx = loadFx( "maps/zombie/fx_zombie_spatial_switching" );
	level.zm_intro_flash_fx = loadFx( "maps/zombie/fx_zombie_spatial_switching_flash" );
	for ( i = 0; i < level.zm_intro_lines.size; i++ )
	{
		precacheString( level.zm_intro_lines[ i ] );
	}
}

intro_story_lines( mapname )
{
	lines = [];
	if ( mapname == "zm_prototype_sh" )
	{
		lines[ 0 ] = &"ZOMBIE_STORY_INTRO_PROTO1";
		lines[ 1 ] = &"ZOMBIE_STORY_INTRO_PROTO2";
		lines[ 2 ] = &"ZOMBIE_STORY_INTRO_PROTO3";
		lines[ 3 ] = &"ZOMBIE_STORY_INTRO_PROTO4";
	}
	else if ( mapname == "zm_asylum_sh" )
	{
		lines[ 0 ] = &"ZOMBIE_STORY_INTRO_ASYLUM1";
		lines[ 1 ] = &"ZOMBIE_STORY_INTRO_ASYLUM2";
		lines[ 2 ] = &"ZOMBIE_STORY_INTRO_ASYLUM3";
		lines[ 3 ] = &"ZOMBIE_STORY_INTRO_ASYLUM4";
	}
	else if ( mapname == "zm_sumpf_sh" )
	{
		lines[ 0 ] = &"ZOMBIE_STORY_INTRO_SWAMP1";
		lines[ 1 ] = &"ZOMBIE_STORY_INTRO_SWAMP2";
		lines[ 2 ] = &"ZOMBIE_STORY_INTRO_SWAMP3";
		lines[ 3 ] = &"ZOMBIE_STORY_INTRO_SWAMP4";
	}
	else if ( mapname == "zm_factory_sh" )
	{
		lines[ 0 ] = &"ZOMBIE_STORY_INTRO_FACTORY1";
		lines[ 1 ] = &"ZOMBIE_STORY_INTRO_FACTORY2";
		lines[ 2 ] = &"ZOMBIE_STORY_INTRO_FACTORY3";
		lines[ 3 ] = &"ZOMBIE_STORY_INTRO_FACTORY4";
	}
	return lines;
}

on_spawn()
{
	if ( isDefined( self.zm_intro_started ) || level.game_ended || level.zm_intro_lines.size == 0 )
	{
		return;
	}
	self.zm_intro_started = true;
	self.zm_intro_hud = [];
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

	waiting = newClientHudElem( self );
	waiting.x = 0;
	waiting.y = 0;
	waiting.alignX = "center";
	waiting.alignY = "middle";
	waiting.horzAlign = "center";
	waiting.vertAlign = "middle";
	waiting.font = "big";
	waiting.fontScale = 1.6;
	waiting.color = ( 1, 1, 1 );
	waiting.alpha = 1;
	waiting.foreground = true;
	waiting.hidewheninmenu = true;
	waiting.sort = 110;
	waiting setText( &"ZOMBIE_WAITING_FOR_PLAYERS" );
	self.zm_intro_waiting = waiting;

	self thread run_intro_story();
	self thread run_intro_reveal();
}

run_intro_story()
{
	self endon( "disconnect" );
	level endon( "end_game" );
	wait( 0.4 );
	for ( i = 0; i < level.zm_intro_lines.size; i++ )
	{
		line = newClientHudElem( self );
		line.x = 12;
		line.y = -110 + i * 18;
		line.alignX = "left";
		line.alignY = "bottom";
		line.horzAlign = "left";
		line.vertAlign = "bottom";
		line.font = "big";
		line.fontScale = 1.25;
		line.color = ( 0.2, 0.65, 1.0 );
		line.glowColor = ( 0, 0, 0 );
		line.glowAlpha = 0;
		line.foreground = true;
		line.hidewheninmenu = true;
		line.sort = 110;
		line setText( level.zm_intro_lines[ i ] );
		line.alpha = 0;
		line fadeOverTime( 0.2 );
		line.alpha = 1;
		self.zm_intro_hud[ i ] = line;
		wait( 0.6 );
	}
	wait( 8.0 );
	for ( i = 0; i < self.zm_intro_hud.size; i++ )
	{
		if ( isDefined( self.zm_intro_hud[ i ] ) )
		{
			self.zm_intro_hud[ i ] fadeOverTime( 0.5 );
			self.zm_intro_hud[ i ].alpha = 0;
		}
	}
	wait( 0.5 );
	for ( i = 0; i < self.zm_intro_hud.size; i++ )
	{
		if ( isDefined( self.zm_intro_hud[ i ] ) )
		{
			self.zm_intro_hud[ i ] destroy();
		}
	}
	self.zm_intro_hud = undefined;
}

run_intro_reveal()
{
	self endon( "disconnect" );
	level endon( "end_game" );
	wait( 3.0 );
	if ( isDefined( self.zm_intro_black ) )
	{
		self.zm_intro_black fadeOverTime( 0.25 );
		self.zm_intro_black.alpha = 0;
	}
	if ( isDefined( self.zm_intro_waiting ) )
	{
		self.zm_intro_waiting fadeOverTime( 0.25 );
		self.zm_intro_waiting.alpha = 0;
	}
	self thread play_join_portal();
	wait( 0.25 );
	if ( isDefined( self.zm_intro_black ) )
	{
		self.zm_intro_black destroy();
		self.zm_intro_black = undefined;
	}
	if ( isDefined( self.zm_intro_waiting ) )
	{
		self.zm_intro_waiting destroy();
		self.zm_intro_waiting = undefined;
	}
	wait( 1.0 );
	self freezeControls( false );
}

cleanup_fx_on_disconnect( view )
{
	self endon( "zm_portal_done" );
	self waittill( "disconnect" );
	if ( isDefined( view.travel ) )
	{
		view.travel delete();
	}
	if ( isDefined( view.flash ) )
	{
		view.flash delete();
	}
}

play_join_portal()
{
	self endon( "disconnect" );
	level endon( "end_game" );
	if ( !isDefined( level.zm_intro_travel_fx ) || !isDefined( level.zm_intro_flash_fx ) )
	{
		return;
	}
	view = spawnStruct();
	self thread cleanup_fx_on_disconnect( view );
	look = self getPlayerAngles();
	forward = anglesToForward( look );
	up = anglesToUp( look );
	origin = self getEye() + forward * 48;
	view.travel = spawnFx( level.zm_intro_travel_fx, origin, forward * -1, up );
	view.travel hide();
	view.travel showToPlayer( self );
	triggerFx( view.travel );
	self visionSetNakedForPlayer( "zm_begin", 0 );
	self playLocalSound( "zmb_gersh_teleporter_go_2d" );
	wait( 0.75 );
	if ( isDefined( view.travel ) )
	{
		view.travel delete();
		view.travel = undefined;
	}
	view.flash = spawnFx( level.zm_intro_flash_fx, origin, forward * -1, up );
	view.flash hide();
	view.flash showToPlayer( self );
	triggerFx( view.flash );
	self visionSetNakedForPlayer( "", 1.5 );
	wait( 1.0 );
	if ( isDefined( view.flash ) )
	{
		view.flash delete();
		view.flash = undefined;
	}
	self notify( "zm_portal_done" );
}
