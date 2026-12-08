// Clean-room multiplayer map callout area tracker.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.areas = [];
	triggers = getEntArray( "trigger_multiple", "classname" );
	for ( i = 0; i < triggers.size; i++ )
	{
		if ( isDefined( triggers[ i ].script_noteworthy ) && triggers[ i ].script_noteworthy == "area" )
		{
			level.areas[ level.areas.size ] = triggers[ i ];
			triggers[ i ] thread area_watch();
		}
	}
}

area_watch()
{
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isPlayer( player ) )
			continue;

		player.currentArea = self;
	}
}
