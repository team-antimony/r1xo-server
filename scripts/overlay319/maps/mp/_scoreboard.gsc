// Clean-room end-of-match lobby scoreboard summary.
// SPDX-License-Identifier: AGPL-3.0-or-later

processLobbyScoreboards()
{
	if ( !isDefined( level.players ) )
		return;

	foreach ( player in level.players )
	{
		if ( !isDefined( player ) || !isDefined( player.pers ) )
			continue;

		player.pers[ "summary" ] = [];
		player.pers[ "summary" ][ "score" ] = player.score;
		player.pers[ "summary" ][ "kills" ] = player.kills;
		player.pers[ "summary" ][ "deaths" ] = player.deaths;
		player.pers[ "summary" ][ "assists" ] = player.assists;
	}
}
