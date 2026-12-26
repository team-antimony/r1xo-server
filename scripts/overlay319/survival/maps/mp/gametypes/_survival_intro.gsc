// SPDX-License-Identifier: AGPL-3.0-or-later

// BV1M4411w7qY 73.28-74.48: the whole map, then a vertical dive that levels
// out at the chosen spawn. Heights and easing are reconstructed from the clip.
descend( spawnpoint )
{
	self endon( "disconnect" );
	if ( level.gameEnded )
		return;

	eye = self landing_eye( spawnpoint );
	look = spawnpoint.angles;
	column = self find_open_column( eye, look );
	shoulder = column + ( 0, 0, 400 );
	center = level.mapCenter;
	camera = spawn( "script_model", ( center[0], center[1], eye[2] + 4200 ) );
	camera setModel( "tag_origin" );
	camera.angles = ( 90, look[1], 0 );
	self thread delete_on_disconnect( camera );
	self cameraLinkTo( camera, "tag_origin" );
	// SUBTITLE_TFANCR_UK_1MC_BOOST in localized_common_gametype_survival.
	self playLocalSound( "UK_1mc_boost" );

	camera moveTo( shoulder, 0.85, 0.4, 0.15 );
	camera waittill( "movedone" );
	// If a closed roof provides no visible approach, cut below the ceiling
	// at the roof and finish the pitch and approach in the visible room.
	sight = bulletTrace( eye, shoulder, false, self );
	if ( sight["fraction"] < 1 )
		camera.origin = eye + ( sight["position"] - eye ) * 0.85;
	camera moveTo( eye, 0.25, 0, 0.1 );
	camera rotateTo( look, 0.25, 0.05, 0.1 );
	camera waittill( "movedone" );
	self cameraUnlink();
	self notify( "survival_intro_finished" );
	camera delete();
}

landing_eye( spawnpoint )
{
	// ClientSpawn starts standing at 60 and runs its first 100 ms from rest.
	// The map's starts are raised above the floor. Match the first snapshot's
	// eye here; subsequent falling remains ordinary player movement.
	fall = 0.5 * getDvarFloat( "g_gravity" ) * 0.1 * 0.1;
	floor = bulletTrace( spawnpoint.origin, spawnpoint.origin - ( 0, 0, fall ), false, self );
	return floor["position"] + ( 0, 0, 60 );
}

find_open_column( eye, look )
{
	rise = ( 0, 0, 400 );
	if ( bulletTracePassed( eye, eye + rise, false, self ) )
		return eye;
	for ( turn = 0; turn < 4; turn++ )
	{
		direction = anglesToForward( ( 0, look[1] + 90 * turn, 0 ) );
		for ( offset = 96; offset <= 384; offset += 96 )
		{
			column = eye + direction * offset;
			if ( bulletTracePassed( eye, column + rise, false, self ) &&
				bulletTracePassed( column, column + rise, false, self ) )
				return column;
		}
	}
	return eye;
}

delete_on_disconnect( camera )
{
	self endon( "survival_intro_finished" );
	self waittill( "disconnect" );
	if ( isDefined( camera ) )
		camera delete();
}
