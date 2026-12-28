// Clean-room multiplayer HUD helper module (font pulse & screen fade).
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	precacheShader( "progress_bar_bg" );
	precacheShader( "progress_bar_fg" );
	precacheShader( "progress_bar_fill" );
	precacheShader( "score_bar_bg" );

	level.uiParent = spawnStruct();
	level.uiParent.horzAlign = "left";
	level.uiParent.vertAlign = "top";
	level.uiParent.alignX = "left";
	level.uiParent.alignY = "top";
	level.uiParent.x = 0;
	level.uiParent.y = 0;
	level.uiParent.width = 0;
	level.uiParent.height = 0;
	level.uiParent.children = [];

	level.fontHeight = 12;

	level.hud[ "allies" ] = spawnStruct();
	level.hud[ "axis" ] = spawnStruct();

	level.primaryProgressBarY = -61;
	level.primaryProgressBarX = 0;
	level.primaryProgressBarHeight = 9;
	level.primaryProgressBarWidth = 120;
	level.primaryProgressBarTextY = -75;
	level.primaryProgressBarTextX = 0;
	level.primaryProgressBarFontSize = 1.4;

	if ( level.splitscreen )
	{
		level.primaryProgressBarX = 20;
		level.primaryProgressBarTextX = 20;
		level.primaryProgressBarY = 15;
		level.primaryProgressBarTextY = 0;
		level.primaryProgressBarHeight = 2;
	}

	level.secondaryProgressBarY = -85;
	level.secondaryProgressBarX = 0;
	level.secondaryProgressBarHeight = 9;
	level.secondaryProgressBarWidth = 120;
	level.secondaryProgressBarTextY = -100;
	level.secondaryProgressBarTextX = 0;
	level.secondaryProgressBarFontSize = 1.4;

	level.teamProgressBarY = 32;
	level.teamProgressBarHeight = 14;
	level.teamProgressBarWidth = 192;
	level.teamProgressBarTextY = 8;
	level.teamProgressBarFontSize = 1.65;

	level.lowerTextFontSize = 2;
	level.lowerTextYAlign = "CENTER";
	level.lowerTextY = 70;
	if ( level.splitscreen )
	{
		level.lowerTextFontSize = 1.4;
		level.lowerTextY = 40;
	}
}

fontPulseInit( maxFontScale )
{
	self.baseFontScale = self.fontScale;
	if ( isDefined( maxFontScale ) )
		self.maxFontScale = min( maxFontScale, 6.3 );
	else
		self.maxFontScale = min( self.fontScale * 2, 6.3 );

	self.inFrames = 2;
	self.outFrames = 4;
}

fontPulse( player )
{
	self notify( "fontPulse" );
	self endon( "fontPulse" );
	self endon( "death" );

	player endon( "disconnect" );
	player endon( "joined_team" );
	player endon( "joined_spectators" );
	if ( player == level )
		level endon( "match_start_timer_beginning" );

	self changeFontScaleOverTime( self.inFrames * 0.05 );
	self.fontScale = self.maxFontScale;
	wait( self.inFrames * 0.05 );

	self changeFontScaleOverTime( self.outFrames * 0.05 );
	self.fontScale = self.baseFontScale;
}

fadeToBlackForXSec( startwait, blackscreenwait, fadeintime, fadeouttime )
{
	self endon( "disconnect" );
	wait( startwait );

	if ( !isDefined( self.blackscreen ) )
		self.blackscreen = newClientHudElem( self );

	self.blackscreen.x = 0;
	self.blackscreen.y = 0;
	self.blackscreen.horzAlign = "fullscreen";
	self.blackscreen.vertAlign = "fullscreen";
	self.blackscreen.foreground = false;
	self.blackscreen.hidewhendead = false;
	self.blackscreen.hidewheninmenu = true;
	self.blackscreen.sort = 50;
	self.blackscreen setShader( "black", 640, 480 );
	self.blackscreen.alpha = 0;

	if ( fadeintime > 0 )
		self.blackscreen fadeOverTime( fadeintime );
	self.blackscreen.alpha = 1;
	wait( fadeintime );

	if ( !isDefined( self.blackscreen ) )
		return;

	wait( blackscreenwait );
	if ( !isDefined( self.blackscreen ) )
		return;

	if ( fadeouttime > 0 )
		self.blackscreen fadeOverTime( fadeouttime );
	self.blackscreen.alpha = 0;
	wait( fadeouttime );

	if ( isDefined( self.blackscreen ) )
	{
		self.blackscreen destroy();
		self.blackscreen = undefined;
	}
}

fadeToBlack( fadeintime )
{
	self endon( "disconnect" );

	if ( !isDefined( self.blackscreen ) )
		self.blackscreen = newClientHudElem( self );

	self.blackscreen.x = 0;
	self.blackscreen.y = 0;
	self.blackscreen.horzAlign = "fullscreen";
	self.blackscreen.vertAlign = "fullscreen";
	self.blackscreen.foreground = false;
	self.blackscreen.hidewhendead = false;
	self.blackscreen.hidewheninmenu = true;
	self.blackscreen.sort = 50;
	self.blackscreen setShader( "black", 640, 480 );
	self.blackscreen.alpha = 0;

	if ( fadeintime > 0 )
		self.blackscreen fadeOverTime( fadeintime );
	self.blackscreen.alpha = 1;
}
