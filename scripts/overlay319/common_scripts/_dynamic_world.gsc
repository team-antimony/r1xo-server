// Clean-room dynamic world interactive prop hooks (metal detectors, vending machines, etc.).
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
}

player_init()
{
}

ai_init()
{
}

triggerTouchThink( enterFunc, exitFunc )
{
	self endon( "death" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isDefined( player ) )
			continue;
		if ( isDefined( enterFunc ) )
			self thread [[ enterFunc ]]( player );
		if ( isDefined( exitFunc ) )
			self thread [[ exitFunc ]]( player );
	}
}
