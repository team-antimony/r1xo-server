// Modified for r1xo-server (2026-12): guard chap1 generator lamp model with codol_isModelMounted.
// SPDX-License-Identifier: AGPL-3.0-or-later
// Farm M6: the addon supplies the cameras, two wire paths and six roadside starts.
precache()
{
	level.zhunt_generator_depart = false;
	precacheModel( "tag_origin" );
	precacheString( &"ZHUNT_KIOSK_NEARBY_HINT" );
	level.zhunt_generator_on_fx = loadFx( "misc/dm_powerbox_open" );
	level.zhunt_wire_glow = loadFx( "misc/dm_light_yellow" );
	level.zhunt_wire_trail = loadFx( "maps/mp_hunted_spring/mp_hunt_sparks_d" );
	level.zhunt_floodlight_ground = loadFx( "misc/spotlight_dlight_dm" );
	level.zhunt_apc_headlight = loadFx( "misc/spotlight_btr80" );
}

play( task )
{
	scene = spawnStruct();
	scene.starts = getEntArray( "tp_m7_start", "targetname" );
	gate = maps\mp\gametypes\_zhunt_flow::entityWithNote( "m6_gate" );
	views = [];
	foreach ( name in strTok( "m6_cutscene_camera_a|m6_cutscene_camera|m6_cutscene_camera_b", "|" ) )
	{
		point = getEnt( name, "targetname" );
		if ( isDefined( point ) ) views[views.size] = point;
	}
	if ( views.size != 3 || scene.starts.size < 6 || !isDefined( gate ) || !isDefined( level.zhunt_vehicle ) )
	{
		maps\mp\gametypes\_zhuntmode::finish( false, "missing_generator_scene" );
		return;
	}
	level.zhunt_cinematic = true;
	scene.cameras = [];
	scene.charges = [];
	foreach ( point in views )
	{
		camera = spawn( "script_model", point.origin );
		camera setModel( "tag_origin" );
		camera.angles = point.angles;
		scene.cameras[scene.cameras.size] = camera;
	}
	level thread cleanupOnEnd( scene );
	// Slot 2 selects the retail charge timer; it must stop drawing when M6 ends.
	maps\mp\gametypes\_zhunt_hud::publishAll( 2, 0 );
	maps\mp\gametypes\_zhunt_hud::showMissionComplete( task.reward );
	cut( scene, 0 );
	maps\mp\gametypes\_zhunt_enemies::beginFarmRoad();
	level thread followScene( scene );
	level thread powerOn( scene );
	// 15:01 overhead with its five-second medal, 15:10 gate, 15:13 roadside.
	wait( 9 );
	cut( scene, 1 );
	maps\mp\gametypes\_zhunt_hud::clearObjectiveMarker();
	level.zhunt_generator_depart = true;
	foreach ( tag in strTok( "tag_front_light_right|tag_turret_light", "|" ) )
		if ( codol_hasTag( level.zhunt_vehicle, tag ) )
			playFxOnTag( level.zhunt_apc_headlight, level.zhunt_vehicle, tag );
	wait( 1 );
	gate playSound( "zhunt_cutscene_gate_open" );
	// The gate slides towards the near wall on camera right.
	gate moveY( -192, 1.65, 0.15, 0.2 );
	gate waittill( "movedone" );
	foreach ( blocker in getEntArray( "obstacle_" + task.id + "_col", "targetname" ) )
		blocker delete();
	wait( 0.35 );
	cut( scene, 2 );
	scene.active thread panWithTruck( level.zhunt_vehicle );
	wait( 6.5 );
	scene.black = overlay( 240, 112 );
	scene.black.color = ( 0, 0, 0 );
	scene.black.alpha = 0;
	scene.black setShader( "white", 1000, 600 );
	scene.black fadeOverTime( 0.4 );
	scene.black.alpha = 1;
	wait( 0.4 );
	scene.hint = overlay( 106, 113 );
	scene.hint.font = "objective";
	scene.hint.fontScale = 1.25;
	scene.hint setText( &"ZHUNT_KIOSK_NEARBY_HINT" );
	wait( 1.5 );
	level.zhunt_checkpoint = scene.starts[0];
	index = 0;
	foreach ( player in level.players )
	{
		if ( player.sessionstate != "playing" ) continue;
		point = scene.starts[index];
		player setOrigin( point.origin );
		player setPlayerAngles( point.angles );
		index++;
	}
	releaseViews( scene );
	scene.black fadeOverTime( 0.55 );
	scene.black.alpha = 0;
	wait( 0.55 );
	level notify( "zhunt_generator_scene_done" );
	cleanup( scene );
}

cut( scene, index )
{
	scene.active = scene.cameras[index];
	scene.hide_hud = index != 0;
	syncViewers( scene );
}

syncViewers( scene )
{
	foreach ( player in level.players )
	{
		if ( player.sessionstate != "playing" ||
			( isDefined( player.zhunt_generator_camera ) && player.zhunt_generator_camera == scene.active ) ) continue;
		player freezeControls( true );
		player cameraLinkTo( scene.active, "tag_origin" );
		if ( scene.hide_hud ) player setClientDvar( "hud_drawHud", 0 );
		player.zhunt_generator_camera = scene.active;
	}
}

followScene( scene )
{
	// A player can respawn or finish entering while the rest of the party watches.
	while ( isDefined( scene.active ) )
	{
		wait( 0.1 );
		if ( isDefined( scene.active ) ) syncViewers( scene );
	}
}

panWithTruck( truck )
{
	level endon( "zhunt_stage_finished" );
	self endon( "death" );
	initialYaw = self.angles[1];
	while ( isDefined( truck ) )
	{
		bearing = vectorToAngles( truck.origin - self.origin );
		self rotateTo( ( 0, clamp( bearing[1], 0, initialYaw ), 0 ), 0.1 );
		wait( 0.1 );
	}
}

powerOn( scene )
{
	level endon( "zhunt_stage_finished" );
	point = getEnt( "gen_complete_fx", "targetname" );
	if ( isDefined( point ) )
	{
		playFx( level.zhunt_generator_on_fx, point.origin );
		point playSound( "zhunt_power_gen_on" );
	}
	wait( 2.25 );
	foreach ( name in strTok( "electric_double_tap_1|electric_double_tap_2", "|" ) )
	{
		wire = getEnt( name, "targetname" );
		if ( isDefined( wire ) ) wire thread energizeWire( scene );
	}
	wait( 4.75 );
	// The camera sees the head of the lamp chain on the right of the building.
	lamp = maps\mp\gametypes\_zhunt_flow::entityWithNote( "light_off" );
	for ( index = 1; isDefined( lamp ); index++ )
	{
		if ( codol_isModelMounted( "com_lightbox_on_spot_sh" ) )
			lamp setModel( "com_lightbox_on_spot_sh" );
		face = maps\mp\gametypes\_zhunt_flow::entityWithNote( "light_on_fx_" + index );
		if ( isDefined( face ) && isDefined( face.target ) )
		{
			floor = getEnt( face.target, "targetname" );
			if ( isDefined( floor ) )
			{
				playFx( level.zhunt_generator_on_fx, face.origin, vectorNormalize( floor.origin - face.origin ) );
				floor thread lightGround();
			}
		}
		if ( !isDefined( lamp.target ) ) break;
		lamp = getEnt( lamp.target, "targetname" );
		wait( 0.5 );
	}
}

energizeWire( scene )
{
	level endon( "zhunt_stage_finished" );
	charge = spawn( "script_model", self.origin );
	charge setModel( "tag_origin" );
	scene.charges[scene.charges.size] = charge;
	playFxOnTag( level.zhunt_wire_glow, charge, "tag_origin" );
	point = self;
	for ( step = 0; isDefined( point.target ); step++ )
	{
		next = getEnt( point.target, "targetname" );
		if ( !isDefined( next ) ) break;
		if ( step % 2 == 0 ) playFx( level.zhunt_wire_trail, point.origin );
		// Including the native mover's completion tick, each link takes 0.10 seconds.
		charge moveTo( next.origin, 0.08 );
		charge waittill( "movedone" );
		point = next;
	}
	playFx( level.zhunt_wire_trail, point.origin );
	charge stopCharge();
}

stopCharge()
{
	stopFxOnTag( level.zhunt_wire_glow, self, "tag_origin" );
	self delete();
}

lightGround()
{
	// The lit model supplies the lens and white cone. Its paired map target is the pool of light.
	glow = spawnFx( level.zhunt_floodlight_ground, self.origin );
	codol_fxKillOnDelete( glow );
	triggerFx( glow );
	level waittill( "zhunt_stage_finished" );
	glow delete();
}

overlay( y, sort )
{
	elem = newHudElem();
	elem.horzAlign = "fullscreen";
	elem.vertAlign = "fullscreen";
	elem.alignX = "center";
	elem.alignY = "middle";
	elem.x = 320;
	elem.y = y;
	elem.sort = sort;
	elem.foreground = true;
	elem.archived = false;
	return elem;
}

releaseViews( scene )
{
	scene.active = undefined;
	foreach ( player in level.players )
	{
		if ( !isDefined( player.zhunt_generator_camera ) ) continue;
		player cameraUnlink();
		player setClientDvar( "hud_drawHud", 1 );
		player.zhunt_generator_camera = undefined;
	}
}

cleanup( scene )
{
	releaseViews( scene );
	foreach ( charge in scene.charges )
		if ( isDefined( charge ) ) charge stopCharge();
	foreach ( camera in scene.cameras ) camera delete();
	if ( isDefined( scene.black ) ) scene.black destroy();
	if ( isDefined( scene.hint ) ) scene.hint destroy();
	level.zhunt_cinematic = false;
	if ( !level.zhunt_stage_finished )
		foreach ( player in level.players )
			if ( player.sessionstate == "playing" ) player freezeControls( false );
}

cleanupOnEnd( scene )
{
	level endon( "zhunt_generator_scene_done" );
	level waittill( "zhunt_stage_finished" );
	cleanup( scene );
}
