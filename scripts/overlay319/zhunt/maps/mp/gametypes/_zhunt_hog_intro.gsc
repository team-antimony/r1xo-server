// SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree( "generic_human" );

precache()
{
	precacheModel( "tag_origin" );
	precacheShader( "zhunt_boss_name_bg" );
	precacheString( &"ZHUNT_BOSS_NAME_MINIBOSS" );
}

play( task )
{
	level endon( "zhunt_stage_finished" );
	point = getEnt( "m13_boss_fight_intro_cam", "targetname" );
	if ( !isDefined( point ) ) return;
	spawner = spawnActorSpawner( "actor_zombie_miniboss", task.origin, task.point.angles, 1 );
	if ( !isDefined( spawner ) ) return;
	hog = spawner spawnActor();
	spawner delete();
	if ( !isDefined( hog ) ) return;
	hog codol_setZhuntBossRadar( false );
	hog.ignoreall = true;
	hog setCanDamage( false );
	// This actor belongs to the shot and is separate from the encounter roster.
	scene = spawnStruct();
	scene.hog = hog;
	scene.camera = spawn( "script_model", point.origin );
	scene.camera setModel( "tag_origin" );
	scene.camera.angles = point.angles;
	scene.viewers = [];
	level thread cleanupOnEnd( scene );
	wait( 0.1 );
	// At 19:35 the HOG releases its forward, clenched-fist pose and stands up
	// while the fence and the wreck stay fixed in frame.
	forward = anglesToForward( ( 0, point.angles[1], 0 ) );
	// Scale the camera-relative offset with the model to preserve the framing.
	shotOrigin = point.origin + ( forward * 70 - ( 0, 0, 23 ) ) * hog.zhunt_model_scale;
	shotAngles = ( 0, point.angles[1] + 178, 0 );
	hog teleport( shotOrigin, shotAngles );
	pose = %zombie_miniboss_attack_roar_end;
	hog animScripted( "zhunt_hog_pose", shotOrigin, shotAngles, pose, "nophysics", undefined, 0, 0 );
	hog setAnimTime( pose, 0.125 );
	foreach ( player in level.players )
	{
		if ( player.sessionstate != "playing" ) continue;
		player cameraLinkTo( scene.camera, "tag_origin" );
		scene.viewers[scene.viewers.size] = player;
	}
	scene.badge = element( 400, 120, 110 );
	scene.badge setShader( "zhunt_boss_name_bg", 74, 28 );
	scene.name = element( 407, 120, 111 );
	scene.name.font = "objective";
	scene.name.fontScale = 1.55;
	scene.name setText( &"ZHUNT_BOSS_NAME_MINIBOSS" );
	scene.black = element( 320, 240, 112 );
	scene.black.color = ( 0, 0, 0 );
	scene.black setShader( "white", 1000, 600 );
	// Publish the linked camera and opaque first frame beneath the comic.
	scene.black.alpha = 1;
	wait( 0.1 );
	foreach ( player in level.players )
		player maps\mp\gametypes\_zhunt_hud::closeBossIntro();
	scene.black fadeOverTime( 0.1 );
	scene.black.alpha = 0;
	wait( 0.55 );
	scene.black fadeOverTime( 1.05 );
	scene.black.alpha = 1;
	wait( 0.4 );
	hog animScripted( "zhunt_hog_recover", shotOrigin, shotAngles, pose, "nophysics", undefined, 1, 0 );
	hog setAnimTime( pose, 0.125 );
	wait( 0.65 );
	endShot( scene );
	wait( 0.95 );
	level thread revealFight( scene );
}

revealFight( scene )
{
	level endon( "zhunt_stage_finished" );
	scene.black fadeOverTime( 1.5 );
	scene.black.alpha = 0;
	wait( 1.5 );
	scene.black destroy();
	level notify( "zhunt_hog_shot_done" );
}

element( x, y, sort )
{
	elem = newHudElem();
	elem.horzAlign = "fullscreen";
	elem.vertAlign = "fullscreen";
	elem.alignX = "center";
	elem.alignY = "middle";
	elem.x = x;
	elem.y = y;
	elem.sort = sort;
	elem.archived = false;
	elem.foreground = true;
	return elem;
}

endShot( scene )
{
	if ( isDefined( scene.camera ) )
	{
		foreach ( player in scene.viewers )
		{
			if ( !isDefined( player ) ) continue;
			player cameraUnlink();
		}
		scene.camera delete();
	}
	if ( isDefined( scene.hog ) ) scene.hog delete();
	if ( isDefined( scene.name ) ) scene.name destroy();
	if ( isDefined( scene.badge ) ) scene.badge destroy();
}

cleanupOnEnd( scene )
{
	level endon( "zhunt_hog_shot_done" );
	level waittill( "zhunt_stage_finished" );
	endShot( scene );
	if ( isDefined( scene.black ) ) scene.black destroy();
}
