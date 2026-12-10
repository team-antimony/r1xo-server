// CoDOL 3.19 Winner's Circle (End-of-Match Top-3 Podium Ceremony)
//
// Opens the retail 3.19 Scaleform overlay ("sf_top3players" -> cppOpenTop3PlayersMenu)
// and stages the top 3 players on a 3D podium with a wider-than-BO3 camera so all three
// full bodies fit head-to-toe above the bottom playercards. Top-3 players can trigger
// their 4 WASD emote slots (+forward / +moveleft / +back / +moveright) during the ceremony.
#include maps\mp\_utility;
#include common_scripts\utility;

init()
{
	precacheMenu( "sf_top3players" );
	setDvarIfUninitialized( "scr_winners_circle", 1 );
	setDvarIfUninitialized( "scr_winners_circle_time", 9 );
}

runWinnersCircle( winner )
{
	if ( getDvarInt( "scr_winners_circle" ) <= 0 )
		return false;

	topPlayers = collectTop3Players( winner );
	if ( !topPlayers.size )
		return false;

	stage = findPodiumStage();
	if ( !isDefined( stage ) )
		return false;

	duration = getDvarFloat( "scr_winners_circle_time" );
	if ( duration < 3.0 )
		duration = 3.0;
	if ( duration > 20.0 )
		duration = 20.0;

	level.winnersCircleActive = true;
	level.winnersCircleActors = [];

	stagePodiumActors( stage, topPlayers );
	setupCeremonyCameras( stage, topPlayers );

	codolPrintLn( "CoDOL winners circle: staged " + topPlayers.size + " player(s) for " + duration + "s" );

	wait duration;

	cleanupWinnersCircle();
	return true;
}

collectTop3Players( winner )
{
	result = [];
	if ( !isDefined( level.placement ) || !isDefined( level.placement["all"] ) )
		return result;

	if ( level.teamBased && isDefined( winner ) && ( winner == "allies" || winner == "axis" ) )
	{
		foreach ( p in level.placement["all"] )
		{
			if ( result.size >= 3 )
				break;
			if ( isDefined( p ) && isDefined( p.pers["team"] ) && p.pers["team"] == winner )
				result[result.size] = p;
		}
	}

	foreach ( p in level.placement["all"] )
	{
		if ( result.size >= 3 )
			break;
		if ( !isDefined( p ) || !isDefined( p.pers["team"] ) || p.pers["team"] == "spectator" )
			continue;
		if ( !arrayContainsPlayer( result, p ) )
			result[result.size] = p;
	}
	return result;
}

arrayContainsPlayer( arr, player )
{
	foreach ( p in arr )
	{
		if ( p == player )
			return true;
	}
	return false;
}

findPodiumStage()
{
	// Prefer an authored mp_global_intermission anchor if its forward sightline
	// lands on clear level ground ~220 units ahead; otherwise pick the cleanest
	// open spawnpoint with a 220-unit unobstructed camera pullback.
	intermissions = getEntArray( "mp_global_intermission", "classname" );
	foreach ( ent in intermissions )
	{
		stage = tryStageFromCamera( ent.origin, ent.angles );
		if ( isDefined( stage ) )
			return stage;
	}

	spawns = getEntArray( "mp_tdm_spawn", "classname" );
	if ( !spawns.size )
		spawns = getEntArray( "mp_dm_spawn", "classname" );

	foreach ( sp in spawns )
	{
		stage = tryStageFromPodium( sp.origin, ( 0, sp.angles[1], 0 ) );
		if ( isDefined( stage ) )
			return stage;
	}

	if ( intermissions.size )
		return makeFallbackStage( intermissions[0].origin, intermissions[0].angles );
	if ( spawns.size )
		return makeFallbackStage( spawns[0].origin, ( 0, spawns[0].angles[1], 0 ) );
	return undefined;
}

tryStageFromCamera( camOrigin, camAngles )
{
	fwd = anglesToForward( ( 0, camAngles[1], 0 ) );
	probe = camOrigin + fwd * 220;
	ground = bulletTrace( probe + ( 0, 0, 96 ), probe - ( 0, 0, 160 ), false, undefined );
	if ( ground["fraction"] >= 1.0 || ground["normal"][2] < 0.75 )
		return undefined;

	podiumPos = ground["position"];
	camPos = podiumPos - fwd * 220 + ( 0, 0, 58 );
	los = bulletTrace( camPos, podiumPos + ( 0, 0, 44 ), false, undefined );
	if ( los["fraction"] < 0.95 )
		return undefined;

	return buildStageStruct( podiumPos, camPos, ( 0, camAngles[1] + 180, 0 ) );
}

tryStageFromPodium( podiumOrigin, podiumAngles )
{
	ground = bulletTrace( podiumOrigin + ( 0, 0, 48 ), podiumOrigin - ( 0, 0, 96 ), false, undefined );
	if ( ground["fraction"] >= 1.0 || ground["normal"][2] < 0.75 )
		return undefined;

	podiumPos = ground["position"];
	fwd = anglesToForward( podiumAngles );
	camPos = podiumPos + fwd * 220 + ( 0, 0, 58 );

	camGround = bulletTrace( camPos + ( 0, 0, 32 ), camPos - ( 0, 0, 96 ), false, undefined );
	if ( camGround["fraction"] >= 1.0 )
		return undefined;

	los = bulletTrace( camPos, podiumPos + ( 0, 0, 44 ), false, undefined );
	if ( los["fraction"] < 0.95 )
		return undefined;

	return buildStageStruct( podiumPos, camPos, podiumAngles );
}

makeFallbackStage( origin, angles )
{
	fwd = anglesToForward( ( 0, angles[1], 0 ) );
	ground = bulletTrace( origin + ( 0, 0, 48 ), origin - ( 0, 0, 96 ), false, undefined );
	podiumPos = origin;
	if ( ground["fraction"] < 1.0 )
		podiumPos = ground["position"];
	camPos = podiumPos + fwd * 210 + ( 0, 0, 58 );
	return buildStageStruct( podiumPos, camPos, ( 0, angles[1], 0 ) );
}

buildStageStruct( podiumPos, camPos, facingAngles )
{
	stage = spawnStruct();
	stage.podiumPos = podiumPos;
	stage.camPos = camPos;
	stage.facingAngles = ( 0, facingAngles[1], 0 );
	stage.camAngles = vectorToAngles( ( podiumPos + ( 0, 0, 44 ) ) - camPos );
	return stage;
}

stagePodiumActors( stage, topPlayers )
{
	fwd = anglesToForward( stage.facingAngles );
	right = anglesToRight( stage.facingAngles );

	// Slot 0 = #1 (center, forward), Slot 1 = #2 (viewer left, back), Slot 2 = #3 (viewer right, back)
	// Because actors face the camera, viewer left is +right of actor facing.
	offsets = [];
	offsets[0] = ( 0, 0, 0 );
	offsets[1] = right * 54 - fwd * 24;
	offsets[2] = right * -54 - fwd * 24;

	for ( i = 0; i < topPlayers.size && i < 3; i++ )
	{
		player = topPlayers[i];
		spot = stage.podiumPos + offsets[i];
		g = bulletTrace( spot + ( 0, 0, 48 ), spot - ( 0, 0, 96 ), false, undefined );
		if ( g["fraction"] < 1.0 )
			spot = g["position"];

		actor = spawnPodiumClone( player, spot, stage.facingAngles );
		if ( isDefined( actor ) )
		{
			actor.podiumRank = i + 1;
			actor.ownerPlayer = player;
			level.winnersCircleActors[level.winnersCircleActors.size] = actor;
			player thread watchWinnerEmotes( actor );
		}
	}
}

spawnPodiumClone( player, pos, angles )
{
	modelName = player.model;
	if ( !isDefined( modelName ) || modelName == "" )
		return undefined;

	actor = spawn( "script_model", pos );
	actor setModel( modelName );
	actor.angles = angles;
	actor.baseOrigin = pos;
	actor.baseAngles = angles;

	weap = player.primaryWeapon;
	if ( !isDefined( weap ) || weap == "" || weap == "none" )
		weap = player getCurrentWeapon();
	if ( isDefined( weap ) && weap != "" && weap != "none" )
	{
		wModel = getWeaponModel( weap );
		if ( isDefined( wModel ) && wModel != "" )
		{
			actor attach( wModel, "tag_weapon_right", true );
			actor.attachedWeaponModel = wModel;
		}
	}
	return actor;
}

setupCeremonyCameras( stage, topPlayers )
{
	topWeapIdx = [];
	for ( i = 0; i < 3; i++ )
	{
		if ( i < topPlayers.size && isDefined( topPlayers[i] ) )
			topWeapIdx[i] = getTop3WeaponIndex( topPlayers[i] );
		else
			topWeapIdx[i] = 0;
	}

	foreach ( player in level.players )
	{
		if ( !isDefined( player ) )
			continue;

		player closepopupMenu();
		player closeInGameMenu();
		player notify( "reset_outcome" );
		player freezeControlsWrapper( true );
		player setOrigin( stage.camPos );
		player setPlayerAngles( stage.camAngles );
		player setDepthOfField( 0, 128, 512, 4000, 6, 1.8 );
		player setClientDvar( "cg_everyoneHearsEveryone", 1 );

		// Retail 3.19 vfunc_AS_GetTop3SelfCurrentWeaponHudIcon_1 (0x5DA540) and
		// vfunc_AS_GetTop3PlayerCurrentWeaponHudIcon_1 (0x5DA5E0) read integer
		// weapon indices from top3_self_current_weapon and top3_player%d_current_weapon.
		player setClientDvars(
			"top3_self_current_weapon", getTop3WeaponIndex( player ),
			"top3_player0_current_weapon", topWeapIdx[0],
			"top3_player1_current_weapon", topWeapIdx[1],
			"top3_player2_current_weapon", topWeapIdx[2]
		);
		player openMenu( "sf_top3players" );
	}
}

getTop3WeaponIndex( player )
{
	weap = player.primaryWeapon;
	if ( !isDefined( weap ) || weap == "" || weap == "none" )
		weap = player getCurrentWeapon();
	if ( !isDefined( weap ) || weap == "" || weap == "none" )
		return 0;
	if ( !codol_isWeaponMounted( weap ) )
		return 0;
	return getWeaponIndexFromName( weap );
}

watchWinnerEmotes( actor )
{
	self endon( "disconnect" );
	level endon( "winners_circle_done" );
	actor endon( "death" );

	self notifyOnPlayerCommand( "wc_emote_w", "+forward" );
	self notifyOnPlayerCommand( "wc_emote_a", "+moveleft" );
	self notifyOnPlayerCommand( "wc_emote_s", "+back" );
	self notifyOnPlayerCommand( "wc_emote_d", "+moveright" );

	for ( ;; )
	{
		slot = self waittill_any_return( "wc_emote_w", "wc_emote_a", "wc_emote_s", "wc_emote_d" );
		if ( !isDefined( actor ) || ( isDefined( actor.emoteBusy ) && actor.emoteBusy ) )
			continue;
		actor thread playPodiumEmote( self, slot );
	}
}

playPodiumEmote( player, slot )
{
	self endon( "death" );
	level endon( "winners_circle_done" );

	self.emoteBusy = true;
	yawDelta = 15;
	if ( slot == "wc_emote_a" )
		yawDelta = -20;
	else if ( slot == "wc_emote_s" )
		yawDelta = 360;
	else if ( slot == "wc_emote_d" )
		yawDelta = 20;

	if ( isDefined( player ) )
		player playLocalSound( "mouse_click" );

	self rotateYaw( yawDelta, 0.35, 0.1, 0.1 );
	wait 0.4;
	if ( yawDelta != 360 )
		self rotateTo( self.baseAngles, 0.3, 0.1, 0.1 );
	wait 0.4;
	self.emoteBusy = false;
}

cleanupWinnersCircle()
{
	level notify( "winners_circle_done" );
	level.winnersCircleActive = undefined;

	foreach ( player in level.players )
	{
		if ( isDefined( player ) )
			player closeMenu();
	}

	if ( isDefined( level.winnersCircleActors ) )
	{
		foreach ( actor in level.winnersCircleActors )
		{
			if ( isDefined( actor ) )
				actor delete();
		}
		level.winnersCircleActors = [];
	}
}
