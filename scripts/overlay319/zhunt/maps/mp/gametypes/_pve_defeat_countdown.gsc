// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	precacheString( &"MPUI_GAME_OVER_IN" );
}

start()
{
	clock = spawnStruct();
	clock.deadline = getTime() + 30000;
	clock.lastSecond = 0;
	clock.label = hudElem( -80, "hudbig", 1 );
	clock.label setText( &"MPUI_GAME_OVER_IN" );
	clock.timer = hudElem( -60, "1", 1.2 );
	clock.timer setTimer( 30 );
	return clock;
}

expired( clock )
{
	return isDefined( clock ) && getTime() >= clock.deadline;
}

tick( clock, players )
{
	second = int( ( clock.deadline - getTime() + 999 ) / 1000 );
	if ( second <= 0 || second == clock.lastSecond )
		return;

	clock.lastSecond = second;
	foreach ( player in players )
		player playLocalSound( "ui_mp_timer_countdown" );
}

clear( clock )
{
	if ( !isDefined( clock ) )
		return;
	clock.label destroy();
	clock.timer destroy();
}

hudElem( y, font, scale )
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
	elem.hidewheninmenu = false;
	elem.hidewhendead = false;
	elem.archived = false;
	return elem;
}
