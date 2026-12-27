// SPDX-License-Identifier: AGPL-3.0-or-later
// Tells each player's HUD the score limit, so the score bar fills up to it.

init()
{
	if ( isDefined( level.scoreBarStarted ) )
		return;
	level.scoreBarStarted = true;
	level thread sendLimits();
}

sendLimits()
{
	for ( ;; )
	{
		wait 1;
		if ( !isDefined( level.players ) )
			continue;

		limit = getDvarInt( "ui_scorelimit" );
		if ( limit < 1 )
			limit = 1;		// no limit set: the game then scales the bar to the leading team
		killScore = getDvarInt( "ui_DMKillScore" );
		if ( killScore < 1 )
			killScore = 1;

		players = level.players;
		for ( i = 0; i < players.size; i++ )
		{
			player = players[i];
			if ( !isDefined( player ) || player isBot() )
				continue;

			// when it changes, and again every 10 seconds in case the HUD was reset
			if ( isDefined( player.scoreBarLimit ) && player.scoreBarLimit == limit && getTime() < player.scoreBarNext )
				continue;
			player.scoreBarLimit = limit;
			player.scoreBarNext = getTime() + 10000;
			player setClientDvar( "ui_scorelimit", limit );
			player setClientDvar( "ui_DMKillScore", killScore );
		}
	}
}
