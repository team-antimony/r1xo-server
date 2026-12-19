// Clean-room ZM zombie animscripts init & shared clip bindings for r1xo-server 3.19.
// Uses retail generic_human.atr ai_zombie_* nodes.
// SPDX-License-Identifier: AGPL-3.0-or-later

#using_animtree( "generic_human" );

main()
{
	if ( !isDefined( level.zm_anim_init ) )
	{
		level.zm_anim_init = true;
		level.zm_anims = [];
		level.zm_anims[ "idle" ] = %ai_zombie_idle_v1;
		level.zm_anims[ "walk" ] = %ai_zombie_walk_v1;
		level.zm_anims[ "run" ] = %ai_zombie_run_v1;
		level.zm_anims[ "sprint" ] = %ai_zombie_sprint_v1;
		level.zm_anims[ "attack" ] = %ai_zombie_attack_v1;
		level.zm_anims[ "death" ] = %ai_zombie_death_v1;
		level.zm_anims[ "flashed" ] = %ai_zombie_flash_react_01;
		level.zm_anims[ "taunt" ] = %ai_zombie_taunts_4;
		level.zm_anims[ "jump" ] = %ai_zombie_traverse_ground_climbout_fast;
	}
	self.safetochangescript = true;
	self.animplaybackrate = 1.0;
}

play_zombie_anim( animRef, blendTime, rate )
{
	if ( !isDefined( animRef ) )
	{
		return;
	}
	if ( !isDefined( blendTime ) )
	{
		blendTime = 0.2;
	}
	if ( !isDefined( rate ) )
	{
		rate = 1.0;
	}
	self setFlaggedAnimKnobAllRestart( "zm_anim", animRef, %body, 1.0, blendTime, rate );
}
