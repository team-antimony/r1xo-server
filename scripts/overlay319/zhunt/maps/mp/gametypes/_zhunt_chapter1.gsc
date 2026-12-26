// SPDX-License-Identifier: AGPL-3.0-or-later
// Chapter data comes from the authenticated addon StringTables and MapEnts.
// Shared task, campaign, shop, actor and HUD services have no chapter IDs.
levelMain()
{
	level.isSP = false;
	maps = strTok( "mp_deathmarch_chap1|mp_deathmarch_chap1_b", "|" );
	if ( !maps\mp\gametypes\_zhunt_campaign::init( 1, maps ) )
		return;
	map = getDvar( "mapname" );
	visionSetNaked( map, 0 );
	visionSetPain( map, 0 );
	if ( level.zhunt_stage == 0 )
		setExpFog( 680, 3200, 0.16, 0.13, 0.10, 0.48, 0 );
	else
		setExpFog( 740, 3600, 0.15, 0.14, 0.13, 0.42, 0 );
	level.zhunt_mission_table = "mp/zhunt_mission_" + getDvar( "mapname" ) + ".csv";
	level.zhunt_story_table = "mp/zhunt_story_" + getDvar( "mapname" ) + ".csv";
	level.zhunt_spawn_table = "mp/zhunt_zone_spawn_" + getDvar( "mapname" ) + ".csv";
	maps\mp\gametypes\_zhunt_story::bindRecorders();
	level.zhunt_runChapter = maps\mp\gametypes\_zhunt_flow::run;
	level.zhunt_openRoute = ::openRoute;
	level.zhunt_taskDialogue = ::taskDialogue;
	maps\mp\gametypes\_zhunt_umbrella::init();
	level.zhunt_progressDialogue = ::progressDialogue;
	level.zhunt_defenseStarted = ::defenseStarted;
	level.zhunt_beforeDefense = ::beforeDefense;
	level.zhunt_entry_lines = [];
	if ( level.zhunt_stage == 0 )
	{
		level.zhunt_boss_intro_dialogue = ::bossIntroDialogue;
		level.zhunt_victory_dialogue = ::victoryDialogue;
		level.zhunt_farm_chatter = "34|35|36|37|40|44|45|46|59|60|61|62";
		prepareCrashPlane();
		level thread farmCheckpoint( "trig_zom_farm2_2_spawn", "47", false );
		level thread farmCheckpoint( "_goto_target_10", "48|49|50|51", true );
		maps\mp\gametypes\_zhunt_generator::precache();
		level.zhunt_entry_lines[0] = &"ZHUNT_CHAP1_INTRO_1";
		level.zhunt_entry_lines[1] = &"ZHUNT_CHAP1_INTRO_2";
		level.zhunt_entry_lines[2] = &"ZHUNT_CHAP1_INTRO_3";
		level.zhunt_entry_lines[3] = &"ZHUNT_CHAP1_INTRO_4";
	}
	else
	{
		level.zhunt_victory_dialogue = ::bossVictorySplash;
		level.zhunt_entry_lines[0] = &"ZHUNT_CHAP1B_INTRO_1";
		level.zhunt_entry_lines[1] = &"ZHUNT_CHAP1B_INTRO_2";
		level.zhunt_entry_lines[2] = &"ZHUNT_CHAP1B_INTRO_3";
		level.zhunt_entry_lines[3] = &"ZHUNT_CHAP1B_INTRO_4";
	}
	// Both original main/video/*chap1*_boss_intro.bk2 are 6.499990 seconds.
	level.zhunt_boss_intro_seconds = 6.5;
	level.zhunt_boss_entry_target = "tp_m13_start";
	if ( level.zhunt_stage == 1 )
		level.zhunt_boss_entry_target = "tp_m8_start";
}

beforeDefense( task )
{
	if ( task.kind != "obstacle" )
		return true;
	if ( !isDefined( level.zhunt_vehicle ) )
		return false;
	while ( !level.zhunt_grinder_active && !level.gameEnded && !level.zhunt_travelling )
		wait( 0.05 );
	return !level.gameEnded && !level.zhunt_travelling;
}

// The original mission GSC is absent. These row-to-event bindings are a
// reconstruction from the video and the restored dialogue content.
taskDialogue( task, completed )
{
	// Both routes start in radiation. The drill clears the upper map's dust;
	// downtown, Johnny leaves the escort at the end of the evacuation street.
	if ( task.id == "1" && !completed ) maps\mp\gametypes\_zhunt_umbrella::start();
	if ( task.id == "2" && completed ) maps\mp\gametypes\_zhunt_umbrella::stop();
	rows = "";
	if ( level.zhunt_stage == 0 )
	{
		if ( task.id == "1" && !completed ) rows = "1|2|3|5|7";
		if ( task.id == "2" && !completed ) rows = "8|9|10|11|12";
		if ( task.id == "2" && completed ) rows = "16|17|18";
		if ( task.id == "5" && !completed ) rows = "21|22|23|24";
		if ( task.id == "6" && !completed ) rows = "25";
		if ( task.id == "6" && completed ) rows = "29|33";
		// A teammate may have crossed the field or tower ahead of the escort.
		if ( !completed && ( task.id == "8" || task.id == "9" ) &&
			( isDefined( level.zhunt_dialogue_seen["47"] ) || isDefined( level.zhunt_dialogue_seen["48"] ) ) ) return;
		if ( task.id == "8" && !completed ) rows = "34|35|36|37";
		if ( task.id == "9" && !completed )
		{
			maps\mp\gametypes\_zhunt_story::discardPending( "34|35|36|37" );
			rows = "40|44|45|46|59|60|61|62";
		}
		if ( task.id == "13" && !completed )
			maps\mp\gametypes\_zhunt_story::discardPending( level.zhunt_farm_chatter + "|47" );
	}
	else
	{
		if ( task.id == "1" && !completed ) rows = "1|2|3|4";
		if ( task.id == "2" && !completed )
		{
			level thread [[level.zhunt_street_sighting]]();
			rows = "5|6|7|8|9|10|11|12";
		}
		if ( task.id == "3" && !completed ) level thread [[level.zhunt_office_sighting]]();
		if ( task.id == "4" && !completed ) rows = "16|17";
		if ( task.id == "4" && completed ) rows = "21|22|23";
	}
	if ( rows != "" )
		maps\mp\gametypes\_zhunt_story::queue( rows );
}

// The first call starts about 2.2 seconds before the comic cuts to the HOG.
bossIntroDialogue()
{
	level endon( "game_ended" );
	level endon( "zhunt_stage_finished" );
	maps\mp\gametypes\_zhunt_story::discardPending( level.zhunt_farm_chatter + "|47|48|49|50|51" );
	wait( level.zhunt_boss_intro_seconds - 2.2 );
	maps\mp\gametypes\_zhunt_story::queue( "53|54|55" );
}

// The helicopter call follows the kill and finishes before the result screen.
victoryDialogue()
{
	wait( 4.5 );
	maps\mp\gametypes\_zhunt_story::queue( "56" );
	level waittill( "zhunt_dialogue_finished_56" );
	bossVictorySplash();
}

bossVictorySplash()
{
	splash = "zhunt_boss_eliminated_reward";
	maps\mp\gametypes\_zhunt_hud::showTeamSplash( splash, level.zhunt_task.reward );
	wait( float( tableLookup( "mp/splashTable.csv", 0, splash, 4 ) ) );
}

// Johnny warns in the grass, then calls out the plane at the tower. Both
// volumes are trigger_once and can be reached ahead of the team's objective.
farmCheckpoint( name, rows, launchPlane )
{
	level endon( "game_ended" );
	level endon( "zhunt_stage_finished" );
	volume = maps\mp\gametypes\_zhunt_flow::entityWithNote( name );
	if ( !isDefined( volume ) ) return;
	for ( ;; )
	{
		volume waittill( "trigger", player );
		if ( isPlayer( player ) && player.sessionstate == "playing" ) break;
	}
	while ( !isDefined( level.zhunt_dialogue_seen ) ) wait( 0.05 );
	if ( !launchPlane && isDefined( level.zhunt_dialogue_seen["48"] ) ) return;
	stale = level.zhunt_farm_chatter;
	if ( launchPlane ) stale += "|47";
	maps\mp\gametypes\_zhunt_story::discardPending( stale );
	maps\mp\gametypes\_zhunt_story::queue( rows );
	if ( launchPlane )
	{
		// A runner can reach the tower while HQ is still speaking. Launch with
		// Johnny's actual call so that the impact stays in the exchange.
		level waittill( "zhunt_dialogue_started_48" );
		level thread flyCrashPlane();
	}
}

prepareCrashPlane()
{
	plane = getEnt( "ac130_crash_model", "targetname" );
	if ( !isDefined( plane ) ) return;
	plane hide();
	plane.zhunt_wing_fires = [];
	precacheModel( "tag_origin" );
	for ( i = 1; i <= 4; i++ )
	{
		// The addon marks the four engine fires with barrel models already
		// positioned on the wings. Preserve their authored attachment offsets.
		wing = getEnt( "fireball_" + i, "targetname" );
		if ( !isDefined( wing ) ) continue;
		wing setModel( "tag_origin" );
		wing linkTo( plane );
		plane.zhunt_wing_fires[plane.zhunt_wing_fires.size] = wing;
	}
	level.zhunt_crash_fire = loadFx( "fire/firelp_vhc_lrg_pm_farview" );
	level.zhunt_crash_blast = loadFx( "explosions/100ton_bomb" );
}

flyCrashPlane()
{
	plane = getEnt( "ac130_crash_model", "targetname" );
	if ( !isDefined( plane ) || isDefined( plane.zhunt_in_flight ) ) return;
	dest = maps\mp\gametypes\_zhunt_flow::structs( plane.target, "targetname" );
	if ( !dest.size ) return;
	plane.zhunt_in_flight = true;
	impact = dest[0].origin;
	// The addon supplies the airframe pose and its linked impact point.
	// The descent time is reconstructed from Johnny's call to the impact cloud.
	duration = 8.5;
	heading = vectorToAngles( impact - plane.origin );
	plane show();
	foreach ( wing in plane.zhunt_wing_fires )
		playFxOnTag( level.zhunt_crash_fire, wing, "tag_origin" );
	plane rotateTo( ( heading[0], heading[1], plane.angles[2] ), duration );
	plane moveTo( impact, duration );
	deadline = getTime() + int( duration * 1000 );
	// The recorded crash sound starts about 3.5 seconds before the impact shake.
	soundPending = soundExists( "airplane_crash" );
	while ( getTime() < deadline && !level.gameEnded && !level.zhunt_travelling )
	{
		if ( soundPending && getTime() >= deadline - 3500 )
		{
			playSoundAtPos( impact, "airplane_crash" );
			soundPending = false;
		}
		wait( 0.05 );
	}
	foreach ( wing in plane.zhunt_wing_fires )
	{
		stopFxOnTag( level.zhunt_crash_fire, wing, "tag_origin" );
		wing delete();
	}
	plane delete();
	if ( !level.gameEnded && !level.zhunt_travelling )
	{
		playFx( level.zhunt_crash_blast, impact );
		// The tower overlooks the crash from about 4,500 units away.
		earthquake( 0.7, 1.2, impact, 10000 );
	}
}

progressDialogue( task, oldPercent, newPercent )
{
	// These event names are original spawn-table values; percentage bindings
	// replace the missing mission GSC and are reconstruction tuning.
	if ( level.zhunt_stage == 0 && task.id == "2" )
	{
		for ( wave = 2; wave <= 5; wave++ )
		{
			threshold = ( wave - 1 ) * 20;
			if ( oldPercent < threshold && newPercent >= threshold )
				maps\mp\gametypes\_zhunt_enemies::activate( "obstacle_" + wave + "_spwan" );
		}
	}
	if ( level.zhunt_stage == 0 && task.id == "6" )
	{
		for ( wave = 2; wave <= 4; wave++ )
		{
			threshold = ( wave - 1 ) * 25;
			if ( oldPercent < threshold && newPercent >= threshold )
				maps\mp\gametypes\_zhunt_enemies::activate( "protect_" + wave + "_spawn" );
		}
		if ( oldPercent < 30 && newPercent >= 30 ) maps\mp\gametypes\_zhunt_story::queue( "26" );
		if ( oldPercent < 60 && newPercent >= 60 ) maps\mp\gametypes\_zhunt_story::queue( "27" );
		if ( oldPercent < 90 && newPercent >= 90 ) maps\mp\gametypes\_zhunt_story::queue( "28" );
	}
	if ( level.zhunt_stage == 1 && task.id == "4" )
	{
		if ( oldPercent < 33 && newPercent >= 33 ) maps\mp\gametypes\_zhunt_enemies::activate( "parkinglot_2_spawn" );
		if ( oldPercent < 66 && newPercent >= 66 ) maps\mp\gametypes\_zhunt_enemies::activate( "parkinglot_3_spawn" );
		if ( oldPercent < 30 && newPercent >= 30 ) maps\mp\gametypes\_zhunt_story::queue( "19" );
		if ( oldPercent < 90 && newPercent >= 90 ) maps\mp\gametypes\_zhunt_story::queue( "20" );
	}
}

defenseStarted( task )
{
	if ( level.zhunt_stage == 0 && task.id == "2" )
		maps\mp\gametypes\_zhunt_enemies::activate( "obstacle_1_spwan" );
	if ( level.zhunt_stage == 0 && task.id == "6" )
	{
		maps\mp\gametypes\_zhunt_story::queue( "30" );
		maps\mp\gametypes\_zhunt_enemies::activate( "protect_mission_zombie_for_mission_6" );
		maps\mp\gametypes\_zhunt_enemies::activate( "protect_1_spawn" );
	}
	if ( level.zhunt_stage == 1 && task.id == "4" )
		maps\mp\gametypes\_zhunt_enemies::activate( "parkinglot_1_spawn" );
}

openRoute( task )
{
	if ( level.zhunt_stage == 0 && task.id == "6" && task.kind == "protect" )
	{
		maps\mp\gametypes\_zhunt_generator::play( task );
		return;
	}
	if ( task.kind == "obstacle" )
	{
		maps\mp\gametypes\_zhunt_hud::showMissionComplete( task.reward );
		foreach ( blocker in getEntArray( "obstacle_" + task.id + "_col", "targetname" ) )
			blocker delete();
	}
	if ( task.kind == "domination" )
	{
		for ( i = 1; i <= 2; i++ )
		{
			blocker = getEnt( "domination_lock_door_" + i + "_col", "targetname" );
			if ( isDefined( blocker ) )
				blocker delete();
			door = getEnt( "domination_lock_door_" + i, "targetname" );
			if ( isDefined( door ) )
				door moveZ( 200, 2 );
		}
	}
}
