// Clean-room dedicated-server host migration module (no host migration on dedicated servers).
// SPDX-License-Identifier: AGPL-3.0-or-later

Callback_HostMigration()
{
}

hostMigrationTimerThink()
{
}

waitTillHostMigrationDone()
{
	if ( !isDefined( level.hostMigrationTimer ) )
		return 0;

	startTime = gettime();
	level waittill( "host_migration_end" );
	return gettime() - startTime;
}

waitLongDurationWithHostMigrationPause( duration )
{
	if ( duration <= 0 )
		return;

	wait( duration );
}

waitLongDurationWithGameEndTimeUpdate( duration )
{
	if ( duration <= 0 )
		return;

	wait( duration );
}
