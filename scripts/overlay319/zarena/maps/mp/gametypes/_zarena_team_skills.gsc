// Clean-room team skill usability check for r1xo-server Zarena.
// SPDX-License-Identifier: AGPL-3.0-or-later

usable( player )
{
	if ( !isDefined( player ) || !isAlive( player ) )
		return false;
	return true;
}
