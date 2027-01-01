// SPDX-License-Identifier: AGPL-3.0-or-later
// Clean-room CoDOL 3.19 Winner's Circle (End-of-Match Top-3 Podium Ceremony)
//
// Uses retail .mapents anchors (top_players_camera, top_players_loc), client-composed
// ET_SCRIPTMOVER podium clones (codol_setPodiumClone + codol_playV461Anim),
// setCardDisplaySlot(player, 1..3), ui_match_complete, sf_top3players, and emote_select.
#include maps\mp\_utility;
#include common_scripts\utility;

init()
{
	precacheMenu( "sf_top3players" );
	precacheMenu( "emote_select" );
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

	duration = clampDuration( getDvarFloat( "scr_winners_circle_time" ) );
	level.winnersCircleActive = true;
	level.winnersCircleActors = [];

	hideObjectiveVisuals();
	stagePodiumActors( stage, topPlayers );
	visionSetNaked( getPodiumVision(), 0.5 );
	wait 0.15;
	setupCeremonyCameras( stage, topPlayers );

	codolPrintLn( "CoDOL winners circle: staged " + topPlayers.size + " player(s) for " + duration + "s" );
	wait duration;

	cleanupWinnersCircle();
	return true;
}

clampDuration( duration )
{
	if ( duration < 3.0 )
		return 3.0;
	if ( duration > 20.0 )
		return 20.0;
	return duration;
}

getPodiumVision()
{
	map = getDvar( "mapname" );
	if ( map == "mp_battlecity" )
		return "mp_battlecity_tp";
	if ( map == "mp_battlecity_mountains" || map == "mp_battlecity_mountains_td" )
		return "mp_battlecity_mountains_tp";
	return map;
}

collectTop3Players( winner )
{
	result = [];
	if ( !isDefined( level.placement ) || !isDefined( level.placement["all"] ) )
		return result;

	// level.placement is computed once when the match ends; the ceremony runs seconds later, after the
	// scoreboard has kept changing (late kills, the killcam, the outcome screen), so the podium and the
	// cards (whose stats the client reads live) disagreed. Rank again, right now, from the live values.
	ranked = rankEligiblePlayers( level.placement["all"] );

	if ( level.teamBased && isDefined( winner ) && ( winner == "allies" || winner == "axis" ) )
		result = appendTeamTop3( result, winner, ranked );

	foreach ( p in ranked )
	{
		if ( result.size >= 3 )
			break;
		if ( !arrayContainsPlayer( result, p ) )
			result[result.size] = p;
	}

	for ( i = 0; i < result.size; i++ )
		codolPrintLn( "CoDOL winners circle: rank " + ( i + 1 ) + " " + result[i].name + " score " + podiumScore( result[i] ) + " kills " + podiumKills( result[i] ) + " deaths " + podiumDeaths( result[i] ) );
	return result;
}

podiumScore( p )
{
	if ( isDefined( p.score ) )
		return p.score;
	return 0;
}

podiumKills( p )
{
	if ( isDefined( p.kills ) )
		return p.kills;
	if ( isDefined( p.pers ) && isDefined( p.pers["kills"] ) )
		return p.pers["kills"];
	return 0;
}

podiumDeaths( p )
{
	if ( isDefined( p.deaths ) )
		return p.deaths;
	return 0;
}

// true when a belongs above b: score, then kills, then fewer deaths
podiumBeats( a, b )
{
	if ( podiumScore( a ) != podiumScore( b ) )
		return podiumScore( a ) > podiumScore( b );
	if ( podiumKills( a ) != podiumKills( b ) )
		return podiumKills( a ) > podiumKills( b );
	return podiumDeaths( a ) < podiumDeaths( b );
}

rankEligiblePlayers( source )
{
	ranked = [];
	foreach ( p in source )
	{
		if ( !isEligibleTop3( p ) )
			continue;
		ranked[ranked.size] = p;
	}

	for ( i = 1; i < ranked.size; i++ )
	{
		cur = ranked[i];
		for ( j = i - 1; j >= 0 && podiumBeats( cur, ranked[j] ); j-- )
			ranked[j + 1] = ranked[j];
		ranked[j + 1] = cur;
	}
	return ranked;
}

appendTeamTop3( result, winner, ranked )
{
	foreach ( p in ranked )
	{
		if ( result.size >= 3 )
			break;
		if ( isDefined( p ) && isDefined( p.pers["team"] ) && p.pers["team"] == winner )
			result[result.size] = p;
	}
	return result;
}

isEligibleTop3( p )
{
	return isDefined( p ) && isDefined( p.pers["team"] ) && p.pers["team"] != "spectator";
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
	authored = findAuthoredStage();
	if ( isDefined( authored ) )
		return authored;
	return findFallbackStage();
}

findAuthoredStage()
{
	cams = getstructarray( "top_players_camera", "targetname" );
	locs = getstructarray( "top_players_loc", "targetname" );
	if ( cams.size != 1 || locs.size < 3 )
		return undefined;

	slots = collectAuthoredSlots( locs );
	if ( !isDefined( slots ) )
		return undefined;

	stage = spawnStruct();
	stage.authored = true;
	stage.camPos = cams[0].origin;
	stage.camAngles = ( 0, 0, 0 );
	if ( isDefined( cams[0].angles ) )
		stage.camAngles = cams[0].angles;
	stage.slotPos = [];
	stage.slotAngles = [];

	for ( rank = 0; rank < 3; rank++ )
	{
		pos = computeAuthoredSlotPos( slots[rank], rank );
		stage.slotPos[rank] = pos;
		stage.slotAngles[rank] = computeAuthoredSlotAngles( pos, slots[rank], cams[0] );
	}
	return stage;
}

collectAuthoredSlots( locs )
{
	slots = [];
	foreach ( loc in locs )
	{
		if ( !isDefined( loc.script_index ) )
			continue;
		rank = int( loc.script_index );
		if ( rank < 0 || rank > 2 || isDefined( slots[rank] ) )
			return undefined;
		slots[rank] = loc;
	}
	if ( !isDefined( slots[0] ) || !isDefined( slots[1] ) || !isDefined( slots[2] ) )
		return undefined;
	return slots;
}

computeAuthoredSlotPos( loc, rank )
{
	ang = ( 0, 0, 0 );
	if ( isDefined( loc.angles ) )
		ang = loc.angles;
	fwd = anglesToForward( ang );
	advance = 120;
	if ( rank == 1 )
		advance = 100;
	else if ( rank == 2 )
		advance = 80;
	return loc.origin + fwd * advance;
}

computeAuthoredSlotAngles( pos, loc, cam )
{
	ang = ( 0, 0, 0 );
	if ( isDefined( loc.angles ) )
		ang = loc.angles;
	delta = ( cam.origin[0] - pos[0], cam.origin[1] - pos[1], 0 );
	if ( lengthSquared( delta ) <= 0.01 )
		return ang;
	facing = vectorToAngles( delta );
	return ( ang[0], facing[1], ang[2] );
}

findFallbackStage()
{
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

	return buildFallbackStage( podiumPos, camPos, ( 0, camAngles[1] + 180, 0 ) );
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

	return buildFallbackStage( podiumPos, camPos, podiumAngles );
}

makeFallbackStage( origin, angles )
{
	fwd = anglesToForward( ( 0, angles[1], 0 ) );
	ground = bulletTrace( origin + ( 0, 0, 48 ), origin - ( 0, 0, 96 ), false, undefined );
	podiumPos = origin;
	if ( ground["fraction"] < 1.0 )
		podiumPos = ground["position"];
	camPos = podiumPos + fwd * 210 + ( 0, 0, 58 );
	return buildFallbackStage( podiumPos, camPos, ( 0, angles[1], 0 ) );
}

buildFallbackStage( podiumPos, camPos, facingAngles )
{
	stage = spawnStruct();
	stage.authored = false;
	stage.camPos = camPos;
	stage.camAngles = vectorToAngles( ( podiumPos + ( 0, 0, 44 ) ) - camPos );

	fwd = anglesToForward( ( 0, facingAngles[1], 0 ) );
	right = anglesToRight( ( 0, facingAngles[1], 0 ) );
	offsets = [];
	offsets[0] = ( 0, 0, 0 );
	offsets[1] = right * 54 - fwd * 24;
	offsets[2] = right * -54 - fwd * 24;

	stage.slotPos = [];
	stage.slotAngles = [];
	for ( i = 0; i < 3; i++ )
	{
		spot = podiumPos + offsets[i];
		g = bulletTrace( spot + ( 0, 0, 48 ), spot - ( 0, 0, 96 ), false, undefined );
		if ( g["fraction"] < 1.0 )
			spot = g["position"];
		stage.slotPos[i] = spot;
		stage.slotAngles[i] = ( 0, facingAngles[1], 0 );
	}
	return stage;
}

stagePodiumActors( stage, topPlayers )
{
	for ( i = 0; i < topPlayers.size && i < 3; i++ )
	{
		player = topPlayers[i];
		actor = spawnPodiumClone( player, stage.slotPos[i], stage.slotAngles[i], i );
		if ( !isDefined( actor ) )
			continue;
		actor.podiumRank = i + 1;
		actor.ownerPlayer = player;
		level.winnersCircleActors[level.winnersCircleActors.size] = actor;
		if ( !player isBot() )
			player thread watchWinnerEmotes( actor, i );
	}
}

spawnPodiumClone( player, pos, angles, rankIndex )
{
	modelName = player.model;
	if ( !isDefined( modelName ) || modelName == "" )
		return undefined;

	actor = spawn( "script_model", pos );
	actor setModel( modelName );
	actor.angles = angles;
	actor.podiumFamily = resolvePodiumFamily( player );
	actor.podiumRankTag = rankTagForIndex( rankIndex );

	actor codol_setPodiumClone( player );
	if ( actor.podiumFamily != "unarmed" )
	{
		weap = player.primaryWeapon;
		if ( !isDefined( weap ) || weap == "" || weap == "none" )
			weap = player getCurrentWeapon();
		if ( isDefined( weap ) && weap != "" && weap != "none" )
			actor.weaponEnt = actor r1xo_attachPodiumWeapon( player, weap );
	}
	playPodiumIdle( actor );
	return actor;
}

rankTagForIndex( rankIndex )
{
	if ( rankIndex == 0 )
		return "1st";
	if ( rankIndex == 1 )
		return "2nd";
	return "3rd";
}

resolvePodiumFamily( player )
{
	weap = player.primaryWeapon;
	if ( !isDefined( weap ) || weap == "" || weap == "none" )
		weap = player getCurrentWeapon();
	if ( !isDefined( weap ) || weap == "" || weap == "none" )
		return "unarmed";
	if ( isSubStr( weap, "riotshield" ) )
		return "riot";
	if ( isSubStr( weap, "bow" ) )
		return "bow";
	if ( isSubStr( weap, "knife" ) || isSubStr( weap, "melee" ) )
		return "knife";
	return "rifle";
}

playPodiumIdle( actor )
{
	// Retail common_mp.ff animtrees/player_3rd_person.atr (V461_CAT_ATR id 7)
	// holds all 154 V461_CAT_ANI post_game_* idle/emote clips; animtrees/player.atr
	// is the SP first-person tree (0 post_game_* entries). Variant 1 (0x1000)
	// selects sub_7893F0 (XAnimSetCompleteGoalWeight) so transitions clear prior weights.
	animName = "post_game_" + actor.podiumRankTag + "_" + actor.podiumFamily + "_idle";
	if ( actor codol_playV461Anim( animName, "player_3rd_person", 1 ) )
		return;
	if ( actor codol_playV461Anim( "post_game_" + actor.podiumRankTag + "_rifle_idle", "player_3rd_person", 1 ) )
		return;
	actor codol_playV461Anim( "post_game_1st_rifle_idle", "player_3rd_person", 1 );
}

setupCeremonyCameras( stage, topPlayers )
{
	topWeapIdx = collectTop3Weapons( topPlayers );
	foreach ( player in level.players )
	{
		if ( !isDefined( player ) )
			continue;
		setupViewerCeremony( player, stage, topPlayers, topWeapIdx );
	}
}

collectTop3Weapons( topPlayers )
{
	topWeapIdx = [];
	for ( i = 0; i < 3; i++ )
	{
		if ( i < topPlayers.size && isDefined( topPlayers[i] ) )
			topWeapIdx[i] = getTop3WeaponIndex( topPlayers[i] );
		else
			topWeapIdx[i] = 0;
	}
	return topWeapIdx;
}

setupViewerCeremony( player, stage, topPlayers, topWeapIdx )
{
	player closepopupMenu();
	player closeInGameMenu();
	player notify( "reset_outcome" );
	player freezeControlsWrapper( true );
	player setOrigin( stage.camPos );
	player setPlayerAngles( stage.camAngles );
	player setDepthOfField( 0, 128, 512, 4000, 6, 1.8 );

	for ( r = 0; r < topPlayers.size && r < 3; r++ )
		player setCardDisplaySlot( topPlayers[r], r + 1 );

	player setClientDvars(
		"cg_everyoneHearsEveryone", 1,
		"ui_hide_playercards", 1,
		"ui_match_complete", 1,
		"top3_self_current_weapon", getTop3WeaponIndex( player ),
		"top3_player0_current_weapon", topWeapIdx[0],
		"top3_player1_current_weapon", topWeapIdx[1],
		"top3_player2_current_weapon", topWeapIdx[2]
	);
	player openMenu( "sf_top3players" );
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

watchWinnerEmotes( actor, rankIndex )
{
	self endon( "disconnect" );
	level endon( "winners_circle_done" );
	actor endon( "death" );

	for ( ;; )
	{
		self waittill( "menuresponse", menu, response );
		if ( menu != "emote_select" )
			continue;
		if ( isDefined( actor.emoteBusy ) && actor.emoteBusy )
			continue;
		slot = emoteSlotForResponse( response );
		if ( slot < 0 )
			continue;
		actor thread playSelectedEmote( self, slot );
	}
}

emoteSlotForResponse( response )
{
	if ( response == "emote_1" )
		return 0;
	if ( response == "emote_2" )
		return 1;
	if ( response == "emote_3" )
		return 2;
	if ( response == "emote_4" )
		return 3;
	return -1;
}

playSelectedEmote( player, slot )
{
	self endon( "death" );
	level endon( "winners_circle_done" );

	animName = resolvePlayerEmoteAnim( player, slot );
	if ( !isDefined( animName ) )
		return;

	self.emoteBusy = true;
	if ( isDefined( self.weaponEnt ) )
		self.weaponEnt hide();
	enterAnim = "post_game_" + self.podiumRankTag + "_" + self.podiumFamily + "_emote_in";
	leaveAnim = "post_game_" + self.podiumRankTag + "_" + self.podiumFamily + "_emote_out";
	if ( self codol_playV461Anim( enterAnim, "player_3rd_person", 1 ) )
		wait 0.6;
	if ( self codol_playV461Anim( animName, "player_3rd_person", 1 ) )
		wait 2.5;
	if ( self codol_playV461Anim( leaveAnim, "player_3rd_person", 1 ) )
		wait 0.6;
	if ( isDefined( self.weaponEnt ) )
		self.weaponEnt show();
	playPodiumIdle( self );
	self.emoteBusy = false;
}

resolvePlayerEmoteAnim( player, slot )
{
	if ( !isDefined( player ) )
		return undefined;
	charIdx = player getPlayerData( "currentCharacterIndex" );
	if ( !isDefined( charIdx ) || charIdx < 0 || charIdx >= 12 )
		charIdx = 0;
	item = player getPlayerData( "characterClasses", charIdx, "emotes", slot );
	if ( !isDefined( item ) || item == 0 )
		return defaultEmoteForSlot( slot );
	mapped = emoteAnimForItem( item );
	if ( isDefined( mapped ) )
		return mapped;
	return defaultEmoteForSlot( slot );
}

defaultEmoteForSlot( slot )
{
	if ( slot == 0 )
		return "post_game_emote_goodgame_salute_t7";
	if ( slot == 1 )
		return "post_game_emote_goodgame_clapping_t7";
	if ( slot == 2 )
		return "post_game_emote_boast_fist_pump_t7";
	return "post_game_emote_goodgame_thumbs_up_t7";
}

emoteAnimForItem( item )
{
	if ( item == 13674 ) return "post_game_emote_baseball_swing";
	if ( item == 13675 ) return "post_game_emote_back_flip";
	if ( item == 13681 ) return "post_game_emote_front_flip";
	if ( item == 13682 ) return "post_game_emote_gotta_take_this";
	if ( item == 13683 ) return "post_game_emote_pushup";
	if ( item == 14328 ) return "post_game_emote_blow_a_kiss";
	if ( item == 16936 ) return "post_game_emote_dust_shoulder";
	if ( item == 16938 ) return "post_game_emote_face_palm";
	if ( item == 17930 ) return "post_game_emote_battlecity_salute";
	if ( item == 60015 ) return "post_game_emote_goodgame_clapping_t7";
	if ( item == 60017 ) return "post_game_emote_goodgame_bow_t7";
	if ( item == 60018 ) return "post_game_emote_goodgame_thumbs_up_t7";
	if ( item == 60121 ) return "post_game_emote_boast_fist_pump_t7";
	if ( item == 60248 ) return "post_game_emote_goodgame_salute_t7";
	return undefined;
}

hideObjectiveVisuals()
{
	hideObjArray( level.bombZones );
	hideObjSingle( level.sdBomb );
	if ( isDefined( level.sdBombModel ) )
		level.sdBombModel hide();
	hideObjArray( level.domFlags );
	hideObjArray( level.flags );
	hideObjSingle( level.sabBomb );
	hideObjSingle( level.bombObject );
	hideObjSingle( level.radioObject );
	hideObjArray( level.radios );
	hideObjSingle( level.zone );
}

hideObjArray( objects )
{
	if ( !isDefined( objects ) )
		return;
	foreach ( obj in objects )
		hideObjSingle( obj );
}

hideObjSingle( obj )
{
	if ( !isDefined( obj ) || !isDefined( obj.visuals ) )
		return;
	foreach ( ent in obj.visuals )
	{
		if ( isDefined( ent ) )
			ent hide();
	}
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

	if ( !isDefined( level.winnersCircleActors ) )
		return;
	foreach ( actor in level.winnersCircleActors )
	{
		if ( isDefined( actor ) )
		{
			if ( isDefined( actor.weaponEnt ) )
				actor.weaponEnt delete();
			actor delete();
		}
	}
	level.winnersCircleActors = [];
}
