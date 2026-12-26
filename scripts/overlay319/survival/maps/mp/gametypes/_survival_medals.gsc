// SPDX-License-Identifier: AGPL-3.0-or-later

actorKilled( actor, headshot, meansOfDeath, weapon )
{
	if ( headshot )
		self queue( "headshot" );
	if ( isDefined( meansOfDeath ) && isDefined( weapon ) && !isDefined( actor.survival_wounded ) &&
		( meansOfDeath == "MOD_RIFLE_BULLET" || meansOfDeath == "MOD_PISTOL_BULLET" || meansOfDeath == "MOD_HEAD_SHOT" ) &&
		maps\mp\_utility::getWeaponClass( weapon ) == "weapon_sniper" )
		self queue( "one_shot_kill" );
	if ( getSubStr( actor.survival_type, 0, 4 ) == "jug_" || actor.survival_type == "gs_kingpin" )
		self queue( "jugg_stopper" );
}

aircraftDestroyed( attacker )
{
	if ( isDefined( attacker ) && isPlayer( attacker ) && isDefined( attacker.survival_cash ) )
		attacker queue( "flyswatter" );
}

transportIntercepted()
{
	self endon( "disconnect" );
	splash = newClientHudElem( self );
	splash.horzAlign = "center";
	splash.vertAlign = "top";
	splash.alignX = "center";
	splash.y = 114;
	splash.fontScale = 2;
	splash.foreground = true;
	splash.hidewheninmenu = true;
	splash setText( level.survival_transport_intercept_title );
	wait( 2.0 );
	splash destroy();
}

queue( medal )
{
	if ( level.gameEnded )
		return;
	if ( isDefined( self.survival_medal_queue ) )
	{
		// Keep unlike awards in order while coalescing repeated pending ones.
		foreach ( pending in self.survival_medal_queue )
			if ( pending == medal )
				return;
		self.survival_medal_queue[self.survival_medal_queue.size] = medal;
		return;
	}
	self.survival_medal_queue = [];
	self.survival_medal_queue[0] = medal;
	self thread present();
}

present()
{
	self endon( "disconnect" );
	level endon( "survival_over" );
	while ( !level.gameEnded && self.survival_medal_queue.size > 0 )
	{
		if ( isDefined( self.survival_downed_splash_until ) && getTime() < self.survival_downed_splash_until )
		{
			wait ( ( self.survival_downed_splash_until - getTime() ) / 1000.0 );
			continue;
		}
		medal = self.survival_medal_queue[0];
		for ( i = 1; i < self.survival_medal_queue.size; i++ )
			self.survival_medal_queue[i - 1] = self.survival_medal_queue[i];
		self.survival_medal_queue[i - 1] = undefined;
		// Slot 0 is consumed by the retail splash menu. Its signed rows own
		// the localized labels, material, and display duration.
		trial = undefined;
		if ( medal == "survival_trial_start" )
		{
			trial = level.survival_plus_event;
			if ( !isDefined( trial ) || trial.status != "active" )
				continue;
		}
		self ShowHudSplash( medal, 0 );
		wait( float( tableLookup( "mp/splashTable.csv", 0, medal, 4 ) ) );
		// The instruction follows the start badge, even if a revive delayed it.
		if ( isDefined( trial ) && trial == level.survival_plus_event && trial.status == "active" &&
			isDefined( level.survival_plus_descriptions[trial.main] ) )
			self iPrintLnBold( level.survival_plus_descriptions[trial.main] );
	}
	self.survival_medal_queue = undefined;
}
