// Clean-room runtime CreateFX effect/sound struct helpers (editor UI omitted).
// SPDX-License-Identifier: AGPL-3.0-or-later

createEffect( type, fxid )
{
	ent = spawnStruct();
	if ( !isDefined( level.createFXent ) )
		level.createFXent = [];

	level.createFXent[ level.createFXent.size ] = ent;
	ent.v = [];
	ent.v[ "type" ] = type;
	ent.v[ "fxid" ] = fxid;
	ent.v[ "angles" ] = ( 0, 0, 0 );
	ent.v[ "origin" ] = ( 0, 0, 0 );
	ent.drawn = true;
	return ent;
}

createLoopSound()
{
	ent = spawnStruct();
	if ( !isDefined( level.createFXent ) )
		level.createFXent = [];

	level.createFXent[ level.createFXent.size ] = ent;
	ent.v = [];
	ent.v[ "type" ] = "soundfx";
	ent.v[ "fxid" ] = "No FX";
	ent.v[ "soundalias" ] = "nil";
	ent.v[ "angles" ] = ( 0, 0, 0 );
	ent.v[ "origin" ] = ( 0, 0, 0 );
	ent.drawn = true;
	return ent;
}

createIntervalSound()
{
	ent = createLoopSound();
	ent.v[ "type" ] = "soundfx_interval";
	ent.v[ "delay_min" ] = 1;
	ent.v[ "delay_max" ] = 2;
	return ent;
}

set_forward_and_up_vectors()
{
	self.v[ "up" ] = anglesToUp( self.v[ "angles" ] );
	self.v[ "forward" ] = anglesToForward( self.v[ "angles" ] );
}

post_entity_creation_function()
{
}

restart_fx_looper()
{
	self stop_fx_looper();
	self set_forward_and_up_vectors();
	if ( self.v[ "type" ] == "loopfx" )
	{
		if ( isDefined( level._effect[ self.v[ "fxid" ] ] ) )
			self.looper = playLoopedFx( level._effect[ self.v[ "fxid" ] ], self.v[ "delay" ], self.v[ "origin" ], 0, self.v[ "forward" ], self.v[ "up" ] );
	}
	else if ( self.v[ "type" ] == "oneshotfx" )
	{
		if ( isDefined( level._effect[ self.v[ "fxid" ] ] ) )
		{
			self.looper = spawnFx( level._effect[ self.v[ "fxid" ] ], self.v[ "origin" ], self.v[ "forward" ], self.v[ "up" ] );
			triggerFx( self.looper, self.v[ "delay" ] );
		}
	}
}

stop_fx_looper()
{
	if ( isDefined( self.looper ) )
		self.looper delete();
}

createfx()
{
}

createfx_showOrigin( id, org, delay, org2, type, exploder, id2, fireFx, fireFxDelay, fireFxSound, fxSound, fxQuake, fxDamage, soundalias, repeat, delay_min, delay_max, damage_radius, fireFxTimeout )
{
}
