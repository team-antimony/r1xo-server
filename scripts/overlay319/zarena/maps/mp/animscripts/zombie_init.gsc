// Clean-room Zarena zombie animscripts init for za_island (r1xo-server 3.19).
// SPDX-License-Identifier: AGPL-3.0-or-later

#using_animtree( "generic_human" );

main()
{
	if ( !isDefined( level.za_anim_init ) )
	{
		level.za_anim_init = true;
		level.za_anims = [];
		level.za_anims[ "idle" ] = %ai_zombie_idle_v1;
		level.za_anims[ "walk" ] = %ai_zombie_walk_v1;
		level.za_anims[ "run" ] = %ai_zombie_run_v1;
		level.za_anims[ "attack" ] = %ai_zombie_attack_v1;
		level.za_anims[ "death" ] = %ai_zombie_death_v1;
		level.za_anims[ "flashed" ] = %ai_zombie_flash_react_01;
		level.za_anims[ "taunt" ] = %ai_zombie_taunts_4;
		level.za_anims[ "jump" ] = %ai_zombie_traverse_ground_climbout_fast;
	}
	self.safetochangescript = true;
	self.animplaybackrate = 1.0;
}
