// Clean-room shared fog/art helper module.
// SPDX-License-Identifier: AGPL-3.0-or-later

setfogsliders()
{
}

translateFogSlidersToScript()
{
}

updateFogFromScript()
{
	if ( !isDefined( level.fogexphalfplane ) )
		return;

	setExpFog( level.fognearplane, level.fogexphalfplane, level.fogred, level.foggreen, level.fogblue, 0 );
}
