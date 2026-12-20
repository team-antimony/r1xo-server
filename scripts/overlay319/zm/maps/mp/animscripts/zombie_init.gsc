// Clean-room zombie init animation script.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\animscripts\zombie_shared;
#using_animtree ("generic_human");

main()
{
	zombie_note_init();
	maps\mp\gametypes\_zombie_anims::zombie_anims_init();

	if ( !isDefined( self.a ) )
	{
		self.a = spawnStruct();
	}
	self.a.pose = "stand";
	self.a.movement = "walk";
	self.a.meleeState = "right";

	self.animname = "zombie";
	self.has_legs = true;
	self.allowpain = true;
	self.zombie_pose = "stand";
	self.zombie_movement = "walk";

	self.animplaybackrate = 0.9 + randomFloat( 0.2 );
	self.moveplaybackrate = self.animplaybackrate;
	self.meleeattackdist = 64;
	self.stopanimdistsq = 1024;
	self.safetochangescript = true;

	self setTalkToSpecies( "zombie" );
	// Start an idle/walk clip immediately so actors never appear in T-pose on spawn frames.
	initClip = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "walk" );
	if ( isDefined( initClip ) )
	{
		self setFlaggedAnimKnobAll( "initanim", initClip, %body, 1, 0.1, self.animplaybackrate );
	}
}
