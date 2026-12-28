// SPDX-License-Identifier: AGPL-3.0-or-later
// Shared chapter entry. Chapter scripts supply only their localized lines.
init()
{
	precacheString( &"MP_MATCH_STARTING_IN" );
	precacheString( &"ZARENA_WAITING_FOR_PLAYER" );
	if ( isDefined( level.zhunt_entry_lines ) )
		foreach ( text in level.zhunt_entry_lines ) precacheString( text );
}

readyPlayers()
{
	ready = 0;
	foreach ( player in level.players )
		if ( isDefined( player.zhunt ) && isDefined( player.zhunt.spawned ) && player.zhunt.spawned && player.sessionstate == "playing" )
			ready++;
	return ready;
}

waitForParty( expected )
{
	// Start with an admitted player, never while the world is prewarmed.
	while ( level.players.size == 0 && !level.gameEnded ) wait( 0.05 );
	if ( level.gameEnded ) return;
	// The video shows 13..1 after selecting the backpack. Twenty seconds
	// from admission includes that selection; absent party members get 60s.
	level.zhunt_entry_deadline = getTime() + 20000;
	limit = getTime() + 60000;
	title = centerText( -40, "objective", 1.5 );
	title setText( &"MP_MATCH_STARTING_IN" );
	status = centerText( -16, "objective", 1.5 );
	status setText( &"ZARENA_WAITING_FOR_PLAYER" );
	number = centerText( 8, "hudbig", 1.4 );
	number.color = ( 0.15, 0.65, 1 );
	number maps\mp\gametypes\_hud::fontPulseInit( 2.8 );
	shown = -1;
	codolPrintLn( "CoDOL zhunt entry: waiting expected=" + expected + " deadline=" + level.zhunt_entry_deadline );
	while ( !level.gameEnded )
	{
		ready = readyPlayers();
		remaining = int( ceil( ( level.zhunt_entry_deadline - getTime() ) / 1000.0 ) );
		if ( remaining <= 0 && ready > 0 && ( ready >= expected || getTime() >= limit ) ) break;
		number.alpha = remaining > 0;
		if ( remaining > 0 && remaining != shown )
		{
			number setValue( remaining );
			number thread maps\mp\gametypes\_hud::fontPulse( level );
			shown = remaining;
		}
		wait( 0.05 );
	}
	number notify( "death" );
	number destroy();
	status destroy();
	title destroy();
	level.zhunt_entry_deadline = undefined;
	level notify( "zhunt_entry_finished" );
	codolPrintLn( "CoDOL zhunt entry: ready=" + readyPlayers() + " at=" + getTime() );
}

centerText( y, font, scale )
{
	elem = newHudElem();
	elem.horzAlign = "center";
	elem.vertAlign = "middle";
	elem.alignX = "center";
	elem.alignY = "middle";
	elem.y = y;
	elem.font = font;
	elem.fontScale = scale;
	elem.color = ( 1, 1, 1 );
	elem.foreground = true;
	elem.hidewheninmenu = true;
	elem.archived = true;
	elem.sort = 100;
	return elem;
}

showChapter()
{
	self endon( "disconnect" );
	if ( isDefined( self.zhunt_entry_shown ) || !isDefined( level.zhunt_entry_lines ) || level.zhunt_started ) return;
	self.zhunt_entry_shown = true;
	self.zhunt_entry_hud = [];
	for ( i = 0; i < level.zhunt_entry_lines.size; i++ )
	{
		line = newClientHudElem( self );
		line.x = 10;
		line.y = 304 + i * 17;
		line.horzAlign = "fullscreen";
		line.vertAlign = "fullscreen";
		line.alignX = "left";
		line.alignY = "bottom";
		line.font = "big";
		line.fontScale = 1.5;
		line.color = ( 0.8, 0.9, 0.75 );
		line.foreground = true;
		line.hidewheninmenu = true;
		line.archived = true;
		line.sort = 110;
		line setText( level.zhunt_entry_lines[i] );
		line.alpha = 0;
		line fadeOverTime( 0.2 );
		line.alpha = 1;
		self.zhunt_entry_hud[i] = line;
		wait( 0.6 );
	}
	while ( !level.zhunt_started && !level.gameEnded ) wait( 0.05 );
	foreach ( line in self.zhunt_entry_hud )
	{
		line fadeOverTime( 0.5 );
		line.alpha = 0;
	}
	wait( 0.5 );
	self clearChapter();
}

clearChapter()
{
	if ( !isDefined( self.zhunt_entry_hud ) ) return;
	foreach ( line in self.zhunt_entry_hud ) if ( isDefined( line ) ) line destroy();
	self.zhunt_entry_hud = undefined;
}
