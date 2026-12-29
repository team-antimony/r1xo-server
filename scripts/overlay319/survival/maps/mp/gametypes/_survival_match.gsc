// Clean-room Survival Match Summary, Challenge Counter, and Defeat/Victory Flow.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.survival_match_challenges = [];
}

recordChallengeProgress( challengeName, delta )
{
	if ( !isDefined( challengeName ) || challengeName == "" )
		return;
	if ( !isDefined( delta ) )
		delta = 1;
	if ( !isDefined( self.survival_challenges ) )
		self.survival_challenges = [];
	if ( !isDefined( self.survival_challenges[ challengeName ] ) )
		self.survival_challenges[ challengeName ] = 0;
	self.survival_challenges[ challengeName ] += delta;
}

createBanner( text, y, scale, color )
{
	elem = newHudElem();
	elem.horzAlign = "center";
	elem.vertAlign = "middle";
	elem.alignX = "center";
	elem.alignY = "middle";
	elem.x = 0;
	elem.y = y;
	elem.font = "objective";
	elem.fontScale = scale;
	elem.color = color;
	elem.archived = false;
	elem.foreground = true;
	elem.sort = 20;
	elem setText( text );
	return elem;
}

endMatch( victory )
{
	if ( isDefined( level.gameEnded ) && level.gameEnded )
		return;
	level.gameEnded = true;
	setDvar( "scr_gameended", 1 );
	level notify( "survival_over" );
	level notify( "game_ended" );

	title = "SURVIVAL DEFEAT";
	color = ( 0.95, 0.25, 0.2 );
	if ( isDefined( victory ) && victory )
	{
		title = "SURVIVAL VICTORY";
		color = ( 0.25, 0.95, 0.45 );
	}
	waveReached = 1;
	if ( isDefined( level.survival_wave ) && level.survival_wave > 0 )
		waveReached = level.survival_wave;

	banner = createBanner( title, -36, 2.4, color );
	sub = createBanner( "Wave Reached: " + waveReached, -4, 1.5, ( 1, 1, 1 ) );

	if ( isDefined( level.players ) )
	{
		for ( i = 0; i < level.players.size; i++ )
		{
			p = level.players[ i ];
			if ( !isDefined( p ) )
				continue;
			p maps\mp\gametypes\_survival_laststand::clearDownedHud();
			p maps\mp\gametypes\_survival_laststand::clearDownedVfx();
			p laststandrevive();
			p.sessionstate = "intermission";
			p freezeControls( true );
		}
	}

	codolprintln( "CoDOL survival: match ended (victory=" + ( isDefined( victory ) && victory ) + " wave=" + waveReached + ")" );
	wait( 8.0 );

	if ( isDefined( banner ) )
		banner destroy();
	if ( isDefined( sub ) )
		sub destroy();
	exitLevel( false );
}
