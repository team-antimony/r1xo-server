#include maps\mp\_utility;
#include maps\mp\gametypes\_hud_util;
/*
	Prop Hunt (engine gametype name "ph", 3.19 row 31 MPUI_PH)

	OBJECTIVES_PH: hide as an object or find and kill the hiders; the roles swap. Rounds are engine rounds (main()); props and controls are r1-mod's hns
	mod (_r1xo_ph319.gsc, a copy of mods\hns _hns.gsc). The props are 3.19's own per-map lists, mp/ph_props_<map>.csv in
	common_gametype_mp (12 maps, column 0, read with the pooled-table decoder); scr_hns_models replaces them, and on
	any other map the hns rule (the map's own script_model models) applies. A list model the client does not number
	is dropped by _hns's own check. 3.19's trap / paint / radar items (hud_prophunt_trap, prop_paint* fx) are not ported.

	hns war.gsc's own notes (its random draw, team moves and endless rounds are replaced here by 3.19's rules):
	Hide and Seek (prop hunt), loaded in place of Team Deathmatch by r1-mod's cx_mod hns.

	Hiders (allies) become props of the current map, seekers (axis) wait blinded for the hide time and then
	hunt them. A hider that dies joins the seekers. The round ends when no hider is left (seekers score) or
	when the seek time runs out (hiders score), then the teams are drawn again. The game logic is in _hns.gsc.

	Port of the core round of iCore's Hide 'n Seek for CoD4 (github.com/KristofMorva/hns, MIT licence).
*/

main()
{
	if(getdvar("mapname") == "mp_background")
		return;

	maps\mp\gametypes\_globallogic::init();
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_globallogic::SetupCallbacks();

	// 3.19 default_xboxlive.cfg scr_ph_*: 4 minute rounds, 5 rounds, first to 3, sides swap every round, one life
	// ("elimination"). Each prop hunt round is an engine round: the hiders win on time, the seekers when no hider
	// is left, and a side that is wiped out or leaves loses the round.
	registerTimeLimitDvar( level.gameType, 4, 0, 1440 );
	registerScoreLimitDvar( level.gameType, 0, 0, 100 );
	registerRoundLimitDvar( level.gameType, 5, 0, 10 );
	registerWinLimitDvar( level.gameType, 3, 0, 10 );
	registerRoundSwitchDvar( level.gameType, 1, 0, 30 );
	registerNumLivesDvar( level.gameType, 1, 0, 10 );
	registerHalfTimeDvar( level.gameType, 0, 0, 1 );

	level.teamBased = true;
	level.onStartGameType = ::onStartGameType;
	level.getSpawnPoint = ::getSpawnPoint;
	level.onSpawnPlayer = maps\mp\gametypes\_r1xo_ph319::onSpawnPlayer;
	level.onPlayerKilled = maps\mp\gametypes\_r1xo_ph319::onPlayerKilled;
	level.onDeadEvent = ::onDeadEvent;
	level.onTimeLimit = ::onTimeLimit;

	game["dialog"]["gametype"] = "tm_death";
}


onStartGameType()
{
	setClientNameMode("auto_change");

	if ( !isdefined( game["switchedsides"] ) )
		game["switchedsides"] = false;

	// allies hide in the first round; the round switch swaps the roles
	level.ph_hiders = "allies";
	if ( game["switchedsides"] )
		level.ph_hiders = "axis";
	level.ph_seekers = getOtherTeam( level.ph_hiders );

	setObjectiveText( "allies", &"OBJECTIVES_PH" );
	setObjectiveText( "axis", &"OBJECTIVES_PH" );
	setObjectiveScoreText( "allies", &"OBJECTIVES_PH" );
	setObjectiveScoreText( "axis", &"OBJECTIVES_PH" );
	setObjectiveHintText( "allies", &"OBJECTIVES_PH_DEFENDER_HINT" );
	setObjectiveHintText( "axis", &"OBJECTIVES_PH_DEFENDER_HINT" );

	level.spawnMins = ( 0, 0, 0 );
	level.spawnMaxs = ( 0, 0, 0 );
	maps\mp\gametypes\_spawnlogic::placeSpawnPoints( "mp_tdm_spawn_allies_start" );
	maps\mp\gametypes\_spawnlogic::placeSpawnPoints( "mp_tdm_spawn_axis_start" );
	maps\mp\gametypes\_spawnlogic::addSpawnPoints( "allies", "mp_tdm_spawn" );
	maps\mp\gametypes\_spawnlogic::addSpawnPoints( "axis", "mp_tdm_spawn" );

	level.mapCenter = maps\mp\gametypes\_spawnlogic::findBoxCenter( level.spawnMins, level.spawnMaxs );
	setMapCenter( level.mapCenter );

	allowed[0] = level.gameType;
	maps\mp\gametypes\_gameobjects::main(allowed);

	// UAVs and the rest would give hiders away
	level.killstreakRewards = false;

	// the map's 3.19 list every map (setting scr_hns_models only once kept the first ph map's list for the whole
	// process); scr_ph_models replaces it
	models = getDvar( "scr_ph_models" );
	if ( models == "" )
		models = ph_mounted( ph_props319( getDvar( "mapname" ) ) );
	setDvar( "scr_hns_models", models );
	maps\mp\gametypes\_r1xo_ph319::init();
}


onDeadEvent( team )
{
	if ( team == level.ph_seekers )
		thread maps\mp\gametypes\_gamelogic::endGame( level.ph_hiders, game["strings"][ level.ph_seekers + "_eliminated" ] );
	else
		thread maps\mp\gametypes\_gamelogic::endGame( level.ph_seekers, game["strings"][ level.ph_hiders + "_eliminated" ] );
}


onTimeLimit()
{
	thread maps\mp\gametypes\_gamelogic::endGame( level.ph_hiders, game["strings"]["time_limit_reached"] );
}


getSpawnPoint()
{
	spawnPoints = maps\mp\gametypes\_spawnlogic::getTeamSpawnPoints( self.pers["team"] );
	return maps\mp\gametypes\_spawnlogic::getSpawnpoint_NearTeam( spawnPoints );
}


// 3.19 mp/ph_props_<map>.csv column 0
ph_props319( map )
{
	switch ( map )
	{
		case "mp_afghan":
			return "com_copypaper_box mil_ammo_case_brown_2 com_cardboardboxshortclosed_1 lantern_on com_red_toolbox com_cardboardbox01 machinery_oxygen_tank02 me_banana_box2 me_citrus_box2 com_barrel_russian_fuel_dirt ap_food_cart 727_coach_seat01 com_plasticcase_green_big_us_dirt machinery_generator com_bedroll com_pallet ch_mattress_2 ch_crate24x24 bc_hesco_barrier_sm bc_hesco_barrier_med mil_sandbag_desert_curved concrete_barrier_damaged_1 foliage_cod5_tree_pine05_large vehicle_zpu4_static";
		case "mp_crash_tropical":
			return "com_plastic_bucket me_plastic_crate1 com_propane_tank prop_potato_crate com_cash_register com_trashbag2_green com_airduct_circle_tropical com_tv2_d com_cardboardbox04 codo_com_trashcan_metal com_barrel_blue_rust com_restaurantchair_2 com_cafe_table2 com_pallet_2 codo_me_phonebooth_blue com_potted_plant_medium me_ac_window com_stove com_bike concrete_barrier_damaged_tropical vehicle_80s_sedan1_green_destroyed codo_com_signal_light_pole codo_me_refrigerator me_dumpster_close_sh foliage_tree_palm_med_2";
		case "mp_cross_fire":
			return "com_paintcan com_cardboardboxshortclosed_2 com_trashbag com_tv1 me_wood_cage_small me_woodcrateopen com_trashcan_metal_with_trash ch_washer_01 com_cafe_table1 com_cafe_chair ch_furniture_couch01 com_restaurantstainlessteelshelf_02 ch_furniture_couch02 me_dumpster_close com_dresser vehicle_80s_sedan1_tandest me_refrigerator2 me_telegraphpole foliage_tree_palm_bushy_1";
		case "mp_estate_tropical":
			return "me_plastic_crate3 com_flower_pot01 com_cardboardbox05 com_barrel_black_rust com_stepladder_large_closed foliage_tree_destroyed_fallen_log_a poolside_chair furniture_couch_leather1_tropical com_filecabinetblackclosed codo_ma_restaurant_barstool codo_com_grandfatherclocktall com_plasticcase_green_big foliage_banyan_lg estate_big_banyan vehicle_pickup_destroyed_static com_dresser_d furniture_pool_table vehicle_motoboat_static_alt";
		case "mp_fav_tropical":
			return "com_potted_plant_small machinery_oxygen_tank01 com_trashbag1_black ch_tombstone1 com_tv2 com_firehydrant com_airduct_01 com_trashbin01 bathroom_toilet com_barrel_green_dirt ch_bedframemetal_gray com_potted_plant_large com_newspaperbox_red com_restaurantstainlessteelshelf_01 vehicle_small_hatchback_d_white_static com_satellite_dish_big foliage_palm_tree_1_animated vehicle_forklift";
		case "mp_highrise":
			return "com_parkingcone01 com_computer_case utility_sign_wet_floor me_citrus_box1 prop_telephone_box cafe_coffee_machine01 com_trashbag2_black ma_sloped_back_chair_1 bank_side_table com_folding_chair com_office_chair_black p_glo_dolly com_stepladder_large ch_crate24x36 hr_trashcan_plastic_large com_barrel_white_rust com_trashbin02 hr_plastic_moving_crate ap_couch01 prop_photocopier_destructible_02 p_glo_tools_chest_tall_1";
		case "mp_mountain":
			return "p_rus_boots p_rus_filing_cabinet_modern_grey dest_file_cabinet01_grey_d0 clk_nitrogen_tank p_rus_sign_cliff_02 com_plasticcase_black_big_snow_iw6 codo_berlin_crate_metal codo_berlin_crate_metal_snow codo_office_chair codo_com_trashbin01 dg_plasticbarrel_closed_blue_snow beacon_pallet_lighter_01_snow p_glo_trashcan_trash dg_plasticbarrel_closed_tan_snow dg_plasticbarrel_closed_blue lockers_tall01_iw6_1x1_anim P_rus_table_steel mtn_console_a_destructible p_glo_tool_chest mtn_console_med_b_destructible p_rus_scaffolding rus_cargo_palette_snow p_rus_mancatcher_sno p_rus_i_beams_stack_sno t5_veh_forklift_snow";
		case "mp_qadeem_sh":
			return "qad_brochure_rack pool_towel1_beige com_lamp_ornate_off dub_lounge_sofa_02_pillow accessories_ashtray_standing pool_towel_hanging_beige com_laptop_open qad_luggage01 qad_luggage04 qad_chair_ornate_1 qad_sm_round_table qad_vase_02 foliage_dub_potted_palm_01 qad_props_lug_cart vehicle_luxurysedan_2008_destructible dub_lounge_sofa_02 qad_bench_01 dub_lounge_sofa_04 qad_tree_palm_tall_2";
		case "mp_raid":
			return "basketball p_pent_wastebasket hill_decorative_metal_statue2 p_rus_towel_pile_unfold p_glo_rock_rough_medium03 furniture_lounge_pillow01 dest_propanetanks_02_d0 moab_cactus_pricklypear_clump1 accessories_potato_bag_raid ma_patio_heater_b ow_restaurant_barstool ct_china_vase furniture_watercooler01_static weights_large berlin_com_office_chair_black furniture_chaise_lounge_lod machinery_washer_blue p_glo_tools_wheelbarrow furniture_chair5 p_glo_rock_single_mp_raid foliage_tree_birch_green_1 treadmill";
		case "mp_seatown":
			return "accessories_basket_tall_round_2 accessories_sack_coffee diner_stool_02 me_woodcrateclosed me_box_citrusfruitfull_2 me_fruit_watermelon_oblong me_basket_rattan01 me_basket_rattan04 com_crate02 com_northafrica_woodchair furniture_bench_wicker furniture_chair_wicker furniture_table_end1 com_barrel_biohazard_rust ct_china_vase_green me_dumpster_close_green me_refrigerator com_boat_fishing_1 ch_crate48x64 stn_pig_hanging";
		case "mp_terminal_cls":
			return "ap_luggage01 com_widescreen_monitor_on_1 ma_touchscreen_register com_trafficcone01_uk com_trash_bin_sml01 com_plasticcase_rifle com_plasticcase_bomb_open com_trashcan ma_garbage_bin_1_far ma_square_table_1_far ma_stacking_chair_1_far ctl_furniture_chair_office_roller_animated dub_lounge_chair_03 com_barrel_benzin furniture_bench_plastic com_vending_can_new2_lit vehicle_cart_airport_terminal ma_industrial_fridge_1 machinery_baggage_container_white road_barrier_orange";
		case "mp_village":
			return "food_soda_twelvepack01 clutter_makin_empty_bucket_village com_junktire_lod p_glo_cardboardbox_3 com_small_yellow_pole furniture_aircompressor01 com_stove_d_village ap_table_02 com_walltable1 haybale vlg_hostel_column_01 me_dumpster_close_green_village";
	}
	return "";
}

// only models this server and the 3.19 client both number (an unnumbered prop is invisible on the client)
ph_mounted( list )
{
	out = "";
	foreach ( name in strTok( list, " " ) )
	{
		if ( !codol_isModelMounted( name ) )
			continue;
		if ( out != "" )
			out += " ";
		out += name;
	}
	return out;
}
