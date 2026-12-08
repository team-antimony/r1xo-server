// Clean-room multiplayer server settings watcher.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.hostname = getDvar( "sv_hostname" );
	if ( level.hostname == "" )
		level.hostname = "CoDHost";
	setDvar( "sv_hostname", level.hostname );

	level.allowvote = getDvar( "g_allowvote" );
	if ( level.allowvote == "" )
		level.allowvote = "1";
	setDvar( "g_allowvote", level.allowvote );

	level.friendlyfire = maps\mp\gametypes\_tweakables::getTweakableValue( "team", "fftype" );
	setDvar( "ui_friendlyfire", level.friendlyfire );

	if ( getDvar( "scr_mapsize" ) == "" )
		setDvar( "scr_mapsize", "64" );

	level thread updateServerSettings();
}

updateServerSettings()
{
	for ( ;; )
	{
		wait( 5 );

		ff = maps\mp\gametypes\_tweakables::getTweakableValue( "team", "fftype" );
		if ( ff != level.friendlyfire )
		{
			level.friendlyfire = ff;
			setDvar( "ui_friendlyfire", level.friendlyfire );
		}
	}
}
