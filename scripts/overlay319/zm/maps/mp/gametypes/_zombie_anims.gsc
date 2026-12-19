// Clean-room zombie animation clip tables (retail 3.19 generic_human.atr).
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
}

zombie_anims_init_idle()
{
	level.zombie_anim[ "idle_stand" ] = [];
	level.zombie_anim[ "idle_stand" ][ 0 ] = %zombie_stationary_idle_v7;
	level.zombie_anim[ "idle_crawl" ] = [];
	level.zombie_anim[ "idle_crawl" ][ 0 ] = %ai_zombie_idle_crawl;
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

	level.zombie_anim[ "flash" ] = [];
	level.zombie_anim[ "flash" ][ 0 ] = %ai_zombie_flash_react_01;
	level.zombie_anim[ "flash" ][ 1 ] = %ai_zombie_flash_react_02;
}

zombie_anims_init_traverse()
{
	level.zombie_anim[ "traverse_walk" ] = [];
	level.zombie_anim[ "traverse_walk" ][ 0 ] = %ai_zombie_traverse_v1;
	level.zombie_anim[ "traverse_walk" ][ 1 ] = %ai_zombie_traverse_v2;

	level.zombie_anim[ "traverse_run" ] = [];
	level.zombie_anim[ "traverse_run" ][ 0 ] = %ai_zombie_traverse_v5;

	level.zombie_anim[ "traverse_sprint" ] = [];
	level.zombie_anim[ "traverse_sprint" ][ 0 ] = %ai_zombie_traverse_v6;
	level.zombie_anim[ "traverse_sprint" ][ 1 ] = %ai_zombie_traverse_v7;

	level.zombie_anim[ "traverse_crawl" ] = [];
	level.zombie_anim[ "traverse_crawl" ][ 0 ] = %ai_zombie_traverse_crawl_v1;
	level.zombie_anim[ "traverse_crawl" ][ 1 ] = %ai_zombie_traverse_v4;

	level.zombie_anim[ "spawn" ] = [];
	level.zombie_anim[ "spawn" ][ 0 ] = %ai_zombie_traverse_ground_v2_walk;
	level.zombie_anim[ "spawn" ][ 1 ] = %ai_zombie_traverse_ground_v2_walk_altA;
	level.zombie_anim[ "spawn" ][ 2 ] = %ai_zombie_traverse_ground_v2_walk_altB;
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
