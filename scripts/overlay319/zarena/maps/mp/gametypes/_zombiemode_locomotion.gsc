// Clean-room locomotion playback helper for r1xo-server Zarena.
// SPDX-License-Identifier: AGPL-3.0-or-later

playback_rate()
{
	if ( isDefined( self.animplaybackrate ) && self.animplaybackrate > 0 )
		return self.animplaybackrate;
	return 1.0;
}
