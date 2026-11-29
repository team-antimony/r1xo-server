// Build1649370 round-start sound and rescue countdown.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	precacheString( &"ZOMBIE_ROUNDS_REMAINING" );
	level thread cleanup_on_end();
}

round_started()
{
	if ( level.gameEnded || level.zm_round_limit < level.round_number )
		return;
	if ( isDefined( level.zm_round_notice_number ) && level.zm_round_notice_number == level.round_number )
		return;
	level.zm_round_notice_number = level.round_number;
	level notify( "zm_round_notice_replaced" );
	clear_notice();

	remaining = level.zm_round_limit - level.round_number + 1;
	hud = newHudElem();
	hud.alignX = "center";
	hud.alignY = "middle";
	hud.horzAlign = "center";
	hud.vertAlign = "top";
	hud.x = 0;
	hud.y = 128;
	hud.fontScale = 1.8;
	hud.color = ( 0.2, 0.65, 1 );
	hud.alpha = 1;
	hud.foreground = true;
	hud.hidewheninmenu = true;
	hud setText( &"ZOMBIE_ROUNDS_REMAINING", remaining );
	level.zm_round_notice = hud;

	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
		players[ i ] playLocalSound( "mus_zombie_round_start" );
	codolPrintLn( "CoDOL zm round notice: round " + level.round_number + " remaining " + remaining );
	level thread expire_notice();
}

expire_notice()
{
	level endon( "end_game" );
	level endon( "zm_round_notice_replaced" );
	wait 4;
	level.zm_round_notice fadeOverTime( 1 );
	level.zm_round_notice.alpha = 0;
	wait 1;
	clear_notice();
}

clear_notice()
{
	if ( isDefined( level.zm_round_notice ) )
		level.zm_round_notice destroy();
	level.zm_round_notice = undefined;
}

cleanup_on_end()
{
	level waittill( "end_game" );
	clear_notice();
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
		players[ i ] stopLocalSound( "mus_zombie_round_start" );
}
