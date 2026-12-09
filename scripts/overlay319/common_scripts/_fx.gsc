// Clean-room runtime map FX runner (oneshot, looped, sound, and trigger FX).
// SPDX-License-Identifier: AGPL-3.0-or-later

#include common_scripts\_createfx;

initFX()
{
	if ( !isDefined( level._effect ) )
		level._effect = [];
	if ( !isDefined( level.createFXent ) )
		level.createFXent = [];

	for ( i = 0; i < level.createFXent.size; i++ )
	{
		ent = level.createFXent[ i ];
		ent set_forward_and_up_vectors();

		if ( ent.v[ "type" ] == "loopfx" )
			ent thread loopfx_thread();
		else if ( ent.v[ "type" ] == "oneshotfx" )
			ent thread oneshotfx_thread();
		else if ( ent.v[ "type" ] == "soundfx" )
			ent thread soundfx_thread();
	}
}

loopfx_thread()
{
	if ( !isDefined( level._effect[ self.v[ "fxid" ] ] ) )
		return;

	delay = 1.0;
	if ( isDefined( self.v[ "delay" ] ) && self.v[ "delay" ] > 0 )
		delay = self.v[ "delay" ];

	self.looper = playLoopedFx( level._effect[ self.v[ "fxid" ] ], delay, self.v[ "origin" ], 0, self.v[ "forward" ], self.v[ "up" ] );
}

oneshotfx_thread()
{
	if ( !isDefined( level._effect[ self.v[ "fxid" ] ] ) )
		return;

	delay = 0.0;
	if ( isDefined( self.v[ "delay" ] ) )
		delay = self.v[ "delay" ];

	self.looper = spawnFx( level._effect[ self.v[ "fxid" ] ], self.v[ "origin" ], self.v[ "forward" ], self.v[ "up" ] );
	triggerFx( self.looper, delay );
}

soundfx_thread()
{
	if ( !isDefined( self.v[ "soundalias" ] ) || self.v[ "soundalias" ] == "nil" )
		return;

	org = spawn( "script_origin", self.v[ "origin" ] );
	org playLoopSound( self.v[ "soundalias" ] );
}

OneShotfx( fxId, fxPos, waittime, fxPos2 )
{
	ent = createEffect( "oneshotfx", fxId );
	ent.v[ "origin" ] = fxPos;
	ent.v[ "delay" ] = waittime;
	if ( isDefined( fxPos2 ) )
		ent.v[ "angles" ] = vectorToAngles( fxPos2 - fxPos );
	return ent;
}

OneShotfxthread()
{
	self oneshotfx_thread();
}

LoopFx( fxId, fxPos, waittime, fxPos2, fxStart, fxStop, timeout )
{
	ent = createEffect( "loopfx", fxId );
	ent.v[ "origin" ] = fxPos;
	ent.v[ "delay" ] = waittime;
	if ( isDefined( fxPos2 ) )
		ent.v[ "angles" ] = vectorToAngles( fxPos2 - fxPos );
	return ent;
}

LoopSound( alias, fxPos, waittime )
{
	ent = createLoopSound();
	ent.v[ "soundalias" ] = alias;
	ent.v[ "origin" ] = fxPos;
	return ent;
}

create_triggerfx()
{
	if ( !isDefined( level._effect[ self.v[ "fxid" ] ] ) )
		return;

	self set_forward_and_up_vectors();
	self.looper = spawnFx( level._effect[ self.v[ "fxid" ] ], self.v[ "origin" ], self.v[ "forward" ], self.v[ "up" ] );
	triggerFx( self.looper, self.v[ "delay" ] );
}

GrenadeExplosionfx( pos )
{
	playFx( level._effect[ "mechanical explosion" ], pos );
	earthquake( 0.15, 0.5, pos, 250 );
}

gunfireloopfx( fxId, fxPos, shotsMin, shotsMax, shotdelayMin, shotdelayMax, betweenSetsMin, betweenSetsMax )
{
}

watersheeting( player )
{
}
