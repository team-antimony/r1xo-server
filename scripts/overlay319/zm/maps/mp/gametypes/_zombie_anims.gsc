// Clean-room zombie animation clip tables (verified retail 3.19 generic_human.atr & cg_zm NCS).
// SPDX-License-Identifier: AGPL-3.0-or-later

#using_animtree( "generic_human" );

zombie_anims_init()
{
	if ( isDefined( level.zombie_anim ) )
	{
		return;
	}
	level.zombie_anim = [];
	zombie_anims_init_idle();
	zombie_anims_init_move();
	zombie_anims_init_combat();
	zombie_anims_init_reactions();
	zombie_anims_init_traverse();
	zombie_anims_init_jump_down();
	zombie_anims_init_boardtear();
	zombie_anims_init_special_deaths();
	zombie_anims_init_juggernaut();
}

zombie_anims_init_boardtear()
{
	level.zombie_anim[ "boardtear_m" ] = [];
	level.zombie_anim[ "boardtear_m" ][ 0 ] = %ai_zombie_boardtear_m_1;
	level.zombie_anim[ "boardtear_m" ][ 1 ] = %ai_zombie_boardtear_m_2;
	level.zombie_anim[ "boardtear_m" ][ 2 ] = %ai_zombie_boardtear_m_3;
	level.zombie_anim[ "boardtear_m" ][ 3 ] = %ai_zombie_boardtear_m_4;
	level.zombie_anim[ "boardtear_m" ][ 4 ] = %ai_zombie_boardtear_m_5;
	level.zombie_anim[ "boardtear_m" ][ 5 ] = %ai_zombie_boardtear_m_6;

	level.zombie_anim[ "boardtear_l" ] = [];
	level.zombie_anim[ "boardtear_l" ][ 0 ] = %ai_zombie_boardtear_l_1;
	level.zombie_anim[ "boardtear_l" ][ 1 ] = %ai_zombie_boardtear_l_2;
	level.zombie_anim[ "boardtear_l" ][ 2 ] = %ai_zombie_boardtear_l_3;
	level.zombie_anim[ "boardtear_l" ][ 3 ] = %ai_zombie_boardtear_l_4;
	level.zombie_anim[ "boardtear_l" ][ 4 ] = %ai_zombie_boardtear_l_5;
	level.zombie_anim[ "boardtear_l" ][ 5 ] = %ai_zombie_boardtear_l_6;

	level.zombie_anim[ "boardtear_r" ] = [];
	level.zombie_anim[ "boardtear_r" ][ 0 ] = %ai_zombie_boardtear_r_1;
	level.zombie_anim[ "boardtear_r" ][ 1 ] = %ai_zombie_boardtear_r_2;
	level.zombie_anim[ "boardtear_r" ][ 2 ] = %ai_zombie_boardtear_r_3;
	level.zombie_anim[ "boardtear_r" ][ 3 ] = %ai_zombie_boardtear_r_4;
	level.zombie_anim[ "boardtear_r" ][ 4 ] = %ai_zombie_boardtear_r_5;
	level.zombie_anim[ "boardtear_r" ][ 5 ] = %ai_zombie_boardtear_r_6;

	level.zombie_anim[ "boardtear_crawl" ] = [];
	level.zombie_anim[ "boardtear_crawl" ][ 0 ] = %ai_zombie_boardtear_crawl_m_1;
	level.zombie_anim[ "boardtear_crawl" ][ 1 ] = %ai_zombie_boardtear_crawl_m_2;
	level.zombie_anim[ "boardtear_crawl" ][ 2 ] = %ai_zombie_boardtear_crawl_m_3;
	level.zombie_anim[ "boardtear_crawl" ][ 3 ] = %ai_zombie_boardtear_crawl_m_4;
	level.zombie_anim[ "boardtear_crawl" ][ 4 ] = %ai_zombie_boardtear_crawl_m_5;
	level.zombie_anim[ "boardtear_crawl" ][ 5 ] = %ai_zombie_boardtear_crawl_m_6;

	level.zombie_anim[ "boardbash" ] = [];
	level.zombie_anim[ "boardbash" ][ 0 ] = %ai_zombie_boardbash_m;
	level.zombie_anim[ "boardbash" ][ 1 ] = %ai_zombie_boardbash_l;
	level.zombie_anim[ "boardbash" ][ 2 ] = %ai_zombie_boardbash_r;

	level.zombie_anim[ "window_attack" ] = [];
	level.zombie_anim[ "window_attack" ][ 0 ] = %ai_zombie_window_attack_arm_L_out;
	level.zombie_anim[ "window_attack" ][ 1 ] = %ai_zombie_window_attack_arm_R_out;

	level.zombie_anim[ "taunt" ] = [];
	level.zombie_anim[ "taunt" ][ 0 ] = %ai_zombie_taunts_2;
	level.zombie_anim[ "taunt" ][ 1 ] = %ai_zombie_taunts_5;
}

zombie_anims_init_idle()
{
	level.zombie_anim[ "idle_base" ] = [];
	level.zombie_anim[ "idle_base" ][ 0 ] = %ai_zombie_idle_base;

	level.zombie_anim[ "idle_add" ] = [];
	level.zombie_anim[ "idle_add" ][ 0 ] = %ai_zombie_idle_v1;

	level.zombie_anim[ "idle_stand" ] = [];
	level.zombie_anim[ "idle_stand" ][ 0 ] = %ai_zombie_idle_v1;
	level.zombie_anim[ "idle_stand" ][ 1 ] = %zombie_wander_idle_v1;
	level.zombie_anim[ "idle_stand" ][ 2 ] = %zombie_wander_idle_v2;
	level.zombie_anim[ "idle_stand" ][ 3 ] = %zombie_wander_idle_v3;
	level.zombie_anim[ "idle_stand" ][ 4 ] = %zombie_wander_idle_v4;

	level.zombie_anim[ "idle_crawl" ] = [];
	level.zombie_anim[ "idle_crawl" ][ 0 ] = %ai_zombie_idle_crawl;
	level.zombie_anim[ "idle_crawl" ][ 1 ] = %ai_zombie_idle_crawl_base;
	level.zombie_anim[ "idle_crawl" ][ 2 ] = %ai_zombie_idle_crawl_base_loop;
}

zombie_anims_init_move()
{
	level.zombie_anim[ "walk" ] = [];
	level.zombie_anim[ "walk" ][ 0 ] = %ai_zombie_walk_v2_t5;
	level.zombie_anim[ "walk" ][ 1 ] = %ai_zombie_walk_v2;
	level.zombie_anim[ "walk" ][ 2 ] = %ai_zombie_walk_v3;
	level.zombie_anim[ "walk" ][ 3 ] = %ai_zombie_walk_v4;
	level.zombie_anim[ "walk" ][ 4 ] = %ai_zombie_walk_v6;
	level.zombie_anim[ "walk" ][ 5 ] = %ai_zombie_walk_v9;

	level.zombie_anim[ "run" ] = [];
	level.zombie_anim[ "run" ][ 0 ] = %ai_zombie_walk_fast_v1;
	level.zombie_anim[ "run" ][ 1 ] = %ai_zombie_walk_fast_v2;
	level.zombie_anim[ "run" ][ 2 ] = %ai_zombie_walk_fast_v3;
	level.zombie_anim[ "run" ][ 3 ] = %ai_zombie_run_v2;
	level.zombie_anim[ "run" ][ 4 ] = %ai_zombie_run_v1;
	level.zombie_anim[ "run" ][ 5 ] = %ai_zombie_run_v3;

	level.zombie_anim[ "sprint" ] = [];
	level.zombie_anim[ "sprint" ][ 0 ] = %ai_zombie_sprint_v1;
	level.zombie_anim[ "sprint" ][ 1 ] = %ai_zombie_sprint_v2;

	level.zombie_anim[ "crawl" ] = [];
	level.zombie_anim[ "crawl" ][ 0 ] = %ai_zombie_crawl;
	level.zombie_anim[ "crawl" ][ 1 ] = %ai_zombie_crawl_v1;
	level.zombie_anim[ "crawl" ][ 2 ] = %ai_zombie_crawl_v2;
	level.zombie_anim[ "crawl" ][ 3 ] = %ai_zombie_crawl_v3;
}

zombie_anims_init_combat()
{
	level.zombie_anim[ "attack_stand" ] = [];
	level.zombie_anim[ "attack_stand" ][ 0 ] = %ai_zombie_attack_v2;
	level.zombie_anim[ "attack_stand" ][ 1 ] = %ai_zombie_attack_v4;
	level.zombie_anim[ "attack_stand" ][ 2 ] = %ai_zombie_attack_v6;
	level.zombie_anim[ "attack_stand" ][ 3 ] = %ai_zombie_attack_v1;
	level.zombie_anim[ "attack_stand" ][ 4 ] = %ai_zombie_attack_forward_v1;
	level.zombie_anim[ "attack_stand" ][ 5 ] = %ai_zombie_attack_forward_v2;

	level.zombie_anim[ "attack_walk" ] = [];
	level.zombie_anim[ "attack_walk" ][ 0 ] = %ai_zombie_walk_attack_v1;
	level.zombie_anim[ "attack_walk" ][ 1 ] = %ai_zombie_walk_attack_v2;
	level.zombie_anim[ "attack_walk" ][ 2 ] = %ai_zombie_walk_attack_v3;
	level.zombie_anim[ "attack_walk" ][ 3 ] = %ai_zombie_walk_attack_v4;

	level.zombie_anim[ "attack_run" ] = [];
	level.zombie_anim[ "attack_run" ][ 0 ] = %ai_zombie_run_attack_v1;
	level.zombie_anim[ "attack_run" ][ 1 ] = %ai_zombie_run_attack_v2;
	level.zombie_anim[ "attack_run" ][ 2 ] = %ai_zombie_run_attack_v3;

	level.zombie_anim[ "attack_crawl" ] = [];
	level.zombie_anim[ "attack_crawl" ][ 0 ] = %ai_zombie_attack_crawl;
	level.zombie_anim[ "attack_crawl" ][ 1 ] = %ai_zombie_attack_crawl_lunge;

	level.zombie_anim[ "death" ] = [];
	level.zombie_anim[ "death" ][ 0 ] = %ai_zombie_death_v1;
	level.zombie_anim[ "death" ][ 1 ] = %ai_zombie_death_v2;
	level.zombie_anim[ "death" ][ 2 ] = %ch_dazed_a_death;
	level.zombie_anim[ "death" ][ 3 ] = %ch_dazed_b_death;
	level.zombie_anim[ "death" ][ 4 ] = %ch_dazed_c_death;
	level.zombie_anim[ "death" ][ 5 ] = %ch_dazed_d_death;

	level.zombie_anim[ "death_crawl" ] = [];
	level.zombie_anim[ "death_crawl" ][ 0 ] = %ai_zombie_crawl_death_v1;
	level.zombie_anim[ "death_crawl" ][ 1 ] = %ai_zombie_crawl_death_v2;
}

zombie_anims_init_reactions()
{
	level.zombie_anim[ "pain" ] = [];
	level.zombie_anim[ "pain" ][ 0 ] = %ai_zombie_shot_arm_left;
	level.zombie_anim[ "pain" ][ 1 ] = %ai_zombie_shot_arm_right;

	level.zombie_anim[ "pain_left" ] = [];
	level.zombie_anim[ "pain_left" ][ 0 ] = %ai_zombie_shot_arm_left;

	level.zombie_anim[ "pain_right" ] = [];
	level.zombie_anim[ "pain_right" ][ 0 ] = %ai_zombie_shot_arm_right;

	level.zombie_anim[ "thundergun_hit" ] = [];
	level.zombie_anim[ "thundergun_hit" ][ 0 ] = %ai_zombie_thundergun_hit_deadfallknee;
	level.zombie_anim[ "thundergun_hit" ][ 1 ] = %ai_zombie_thundergun_hit_forwardtoface;

	level.zombie_anim[ "thundergun_getup" ] = [];
	level.zombie_anim[ "thundergun_getup" ][ 0 ] = %ai_zombie_thundergun_getup_quick_a;

	level.zombie_anim[ "flash" ] = [];
	level.zombie_anim[ "flash" ][ 0 ] = %ai_zombie_flash_react_01;
	level.zombie_anim[ "flash" ][ 1 ] = %ai_zombie_flash_react_02;
}

zombie_anims_init_traverse()
{
	level.zombie_anim[ "traverse_walk" ] = [];
	level.zombie_anim[ "traverse_walk" ][ 0 ] = %ai_zombie_traverse_v1;
	level.zombie_anim[ "traverse_walk" ][ 1 ] = %ai_zombie_traverse_v2;
	level.zombie_anim[ "traverse_walk" ][ 2 ] = %ai_zombie_traverse_v3;

	level.zombie_anim[ "traverse_run" ] = [];
	level.zombie_anim[ "traverse_run" ][ 0 ] = %ai_zombie_traverse_v5;

	level.zombie_anim[ "traverse_sprint" ] = [];
	level.zombie_anim[ "traverse_sprint" ][ 0 ] = %ai_zombie_traverse_v6;
	level.zombie_anim[ "traverse_sprint" ][ 1 ] = %ai_zombie_traverse_v7;

	level.zombie_anim[ "traverse_crawl" ] = [];
	level.zombie_anim[ "traverse_crawl" ][ 0 ] = %ai_zombie_traverse_crawl_v1;
	level.zombie_anim[ "traverse_crawl" ][ 1 ] = %ai_zombie_traverse_v4;

	level.zombie_anim[ "mantle_over_40" ] = [];
	level.zombie_anim[ "mantle_over_40" ][ 0 ] = %ai_mantle_over_40;

	level.zombie_anim[ "mantle_over_36" ] = [];
	level.zombie_anim[ "mantle_over_36" ][ 0 ] = %ai_mantle_over_36;

	level.zombie_anim[ "mantle_on_40" ] = [];
	level.zombie_anim[ "mantle_on_40" ][ 0 ] = %ai_mantle_on_40;

	level.zombie_anim[ "mantle_on_56" ] = [];
	level.zombie_anim[ "mantle_on_56" ][ 0 ] = %ai_mantle_on_56;

	level.zombie_anim[ "jump_up_climb" ] = [];
	level.zombie_anim[ "jump_up_climb" ][ 0 ] = %ai_zombie_jump_up_2_climb;

	level.zombie_anim[ "crawl_jump_up_climb" ] = [];
	level.zombie_anim[ "crawl_jump_up_climb" ][ 0 ] = %ai_zombie_crawl_jump_up_2_climb;

	level.zombie_anim[ "spawn" ] = [];
	level.zombie_anim[ "spawn" ][ 0 ] = %ai_zombie_traverse_ground_v2_walk;
	level.zombie_anim[ "spawn" ][ 1 ] = %ai_zombie_traverse_ground_v2_walk_altA;
	level.zombie_anim[ "spawn" ][ 2 ] = %ai_zombie_traverse_ground_v2_walk_altB;
}

zombie_anims_init_jump_down()
{
	level.zombie_anim[ "jump_down_40" ] = [];
	level.zombie_anim[ "jump_down_40" ][ 0 ] = %ai_zombie_jump_down_40;
	level.zombie_anim[ "jump_down_72" ] = [];
	level.zombie_anim[ "jump_down_72" ][ 0 ] = %ai_zombie_jump_down_72;
	level.zombie_anim[ "jump_down_96" ] = [];
	level.zombie_anim[ "jump_down_96" ][ 0 ] = %ai_zombie_jump_down_96;
	level.zombie_anim[ "jump_down_120" ] = [];
	level.zombie_anim[ "jump_down_120" ][ 0 ] = %ai_zombie_jump_down_120;
	level.zombie_anim[ "jump_down_127" ] = [];
	level.zombie_anim[ "jump_down_127" ][ 0 ] = %ai_zombie_jump_down_127;
	level.zombie_anim[ "jump_down_184" ] = [];
	level.zombie_anim[ "jump_down_184" ][ 0 ] = %ai_zombie_jump_down_184;
	level.zombie_anim[ "jump_down_190" ] = [];
	level.zombie_anim[ "jump_down_190" ][ 0 ] = %ai_zombie_jump_down_190;
	level.zombie_anim[ "jump_down_240" ] = [];
	level.zombie_anim[ "jump_down_240" ][ 0 ] = %ai_zombie_jump_down_240;
	level.zombie_anim[ "jump_down_286" ] = [];
	level.zombie_anim[ "jump_down_286" ][ 0 ] = %ai_zombie_jump_down_286;

	level.zombie_anim[ "crawl_jump_down_72" ] = [];
	level.zombie_anim[ "crawl_jump_down_72" ][ 0 ] = %ai_zombie_crawl_jump_down_72;
	level.zombie_anim[ "crawl_jump_down_97" ] = [];
	level.zombie_anim[ "crawl_jump_down_97" ][ 0 ] = %ai_zombie_crawl_jump_down_97;
	level.zombie_anim[ "crawl_jump_down_127" ] = [];
	level.zombie_anim[ "crawl_jump_down_127" ][ 0 ] = %ai_zombie_crawl_jump_down_127;
	level.zombie_anim[ "crawl_jump_down_184" ] = [];
	level.zombie_anim[ "crawl_jump_down_184" ][ 0 ] = %ai_zombie_crawl_jump_down_184;
	level.zombie_anim[ "crawl_jump_down_189" ] = [];
	level.zombie_anim[ "crawl_jump_down_189" ][ 0 ] = %ai_zombie_crawl_jump_down_189;
	level.zombie_anim[ "crawl_jump_down_240" ] = [];
	level.zombie_anim[ "crawl_jump_down_240" ][ 0 ] = %ai_zombie_crawl_jump_down_240;
	level.zombie_anim[ "crawl_jump_down_286" ] = [];
	level.zombie_anim[ "crawl_jump_down_286" ][ 0 ] = %ai_zombie_crawl_jump_down_286;
}

zombie_anims_init_special_deaths()
{
	level.zombie_anim[ "death_tesla" ] = [];
	level.zombie_anim[ "death_tesla" ][ 0 ] = %ai_zombie_tesla_death_a;
	level.zombie_anim[ "death_tesla" ][ 1 ] = %ai_zombie_tesla_death_b;
	level.zombie_anim[ "death_tesla" ][ 2 ] = %ai_zombie_tesla_death_c;
	level.zombie_anim[ "death_tesla" ][ 3 ] = %ai_zombie_tesla_death_d;
	level.zombie_anim[ "death_tesla" ][ 4 ] = %ai_zombie_tesla_death_e;

	level.zombie_anim[ "death_tesla_crawl" ] = [];
	level.zombie_anim[ "death_tesla_crawl" ][ 0 ] = %ai_zombie_tesla_crawl_death_a;
	level.zombie_anim[ "death_tesla_crawl" ][ 1 ] = %ai_zombie_tesla_crawl_death_b;

	level.zombie_anim[ "death_freeze" ] = [];
	level.zombie_anim[ "death_freeze" ][ 0 ] = %ai_zombie_freeze_death_a;
	level.zombie_anim[ "death_freeze" ][ 1 ] = %ai_zombie_freeze_death_b;
	level.zombie_anim[ "death_freeze" ][ 2 ] = %ai_zombie_freeze_death_c;
	level.zombie_anim[ "death_freeze" ][ 3 ] = %ai_zombie_freeze_death_d;
	level.zombie_anim[ "death_freeze" ][ 4 ] = %ai_zombie_freeze_death_e;

	level.zombie_anim[ "death_blackhole" ] = [];
	level.zombie_anim[ "death_blackhole" ][ 0 ] = %ai_zombie_blackhole_death_v1;
	level.zombie_anim[ "death_blackhole" ][ 1 ] = %ai_zombie_blackhole_death_v2;
	level.zombie_anim[ "death_blackhole" ][ 2 ] = %ai_zombie_blackhole_death_v3;

	level.zombie_anim[ "death_blackhole_crawl" ] = [];
	level.zombie_anim[ "death_blackhole_crawl" ][ 0 ] = %ai_zombie_blackhole_crawl_death_v1;
	level.zombie_anim[ "death_blackhole_crawl" ][ 1 ] = %ai_zombie_blackhole_crawl_death_v2;
	level.zombie_anim[ "death_blackhole_crawl" ][ 2 ] = %ai_zombie_blackhole_crawl_death_v3;

	level.zombie_anim[ "death_napalm" ] = [];
	level.zombie_anim[ "death_napalm" ][ 0 ] = %ai_zombie_napalm_death_01;
	level.zombie_anim[ "death_napalm" ][ 1 ] = %ai_zombie_napalm_death_02;
	level.zombie_anim[ "death_napalm" ][ 2 ] = %ai_zombie_napalm_death_03;

	level.zombie_anim[ "death_thundergun" ] = [];
	level.zombie_anim[ "death_thundergun" ][ 0 ] = %ai_zombie_thundergun_hit_doublebounce_death;
	level.zombie_anim[ "death_thundergun" ][ 1 ] = %ai_zombie_thundergun_hit_faceplant_death;
	level.zombie_anim[ "death_thundergun" ][ 2 ] = %ai_zombie_thundergun_hit_legsout_left_death;
	level.zombie_anim[ "death_thundergun" ][ 3 ] = %ai_zombie_thundergun_hit_legsout_right_death;
}

zombie_anims_init_juggernaut()
{
	level.zombie_anim[ "jugg_idle" ] = [];
	level.zombie_anim[ "jugg_idle" ][ 0 ] = %Juggernaut_stand_idle_zm;

	level.zombie_anim[ "jugg_walk" ] = [];
	level.zombie_anim[ "jugg_walk" ][ 0 ] = %Juggernaut_walkF_zm;
	level.zombie_anim[ "jugg_walk" ][ 1 ] = %ai_heavy_cyborg_walk_v1;
	level.zombie_anim[ "jugg_walk" ][ 2 ] = %ai_heavy_cyborg_walk_v2;
	level.zombie_anim[ "jugg_walk" ][ 3 ] = %ai_heavy_cyborg_walk_v3;

	level.zombie_anim[ "jugg_run" ] = [];
	level.zombie_anim[ "jugg_run" ][ 0 ] = %Juggernaut_runF_zm;

	level.zombie_anim[ "jugg_sprint" ] = [];
	level.zombie_anim[ "jugg_sprint" ][ 0 ] = %Juggernaut_sprint_zm;

	level.zombie_anim[ "jugg_attack" ] = [];
	level.zombie_anim[ "jugg_attack" ][ 0 ] = %ai_heavy_cyborg_attack_stomp;
	level.zombie_anim[ "jugg_attack" ][ 1 ] = %Juggernaut_stand_fire_burst_zm;

	level.zombie_anim[ "jugg_scream" ] = [];
	level.zombie_anim[ "jugg_scream" ][ 0 ] = %Juggernaut_scream;

	level.zombie_anim[ "jugg_flash" ] = [];
	level.zombie_anim[ "jugg_flash" ][ 0 ] = %Juggernaut_flash_react;

	level.zombie_anim[ "jugg_trap" ] = [];
	level.zombie_anim[ "jugg_trap" ][ 0 ] = %Juggernaut_trap_through;
}

zombie_anim_pool( group )
{
	zombie_anims_init();
	if ( !isDefined( level.zombie_anim[ group ] ) )
	{
		return undefined;
	}
	return level.zombie_anim[ group ];
}

zombie_random_anim( group )
{
	pool = zombie_anim_pool( group );
	if ( !isDefined( pool ) || pool.size < 1 )
	{
		return undefined;
	}
	return pool[ randomInt( pool.size ) ];
}

zombie_pool_first( group )
{
	pool = zombie_anim_pool( group );
	if ( !isDefined( pool ) || pool.size < 1 )
	{
		return undefined;
	}
	return pool[ 0 ];
}
