// coop soldier move animscript (clean-room, retail 3.19 generic_human.atr / common_gametype_survival).
// SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree ("generic_human");

pickMoveClip( shield )
{
	if ( shield )
		return "shield";
	if ( isDefined( self.survival_firing ) && self.survival_firing )
	{
		self orientmode( "face enemy" );
		return "run_n_gun";
	}
	self orientmode( "face motion" );
	if ( isDefined( self.enemy ) && distanceSquared( self.origin, self.enemy.origin ) <= 750 * 750 )
		return "run_n_gun";
	if ( isDefined( self.survival_move_phase ) &&
	     ( self.survival_move_phase == "ranged_reposition" || self.survival_move_phase == "peek" ) )
		return "run_n_gun";
	return "lowready";
}

applyMoveClip( clipName, rate )
{
	if ( clipName == "shield" )
		self setFlaggedAnimKnobAll( "runanim", %riotshield_crouchwalk_f, %body, 1, 0.22, rate );
	else if ( clipName == "run_n_gun" )
		self setFlaggedAnimKnobAll( "runanim", %run_n_gun_f, %body, 1, 0.22, rate );
	else
		self setFlaggedAnimKnobAll( "runanim", %run_lowready_f, %body, 1, 0.22, rate );
}

enterMoveTransition( shield )
{
	if ( shield )
	{
		self.a.pose = "crouch";
		return;
	}
	if ( self.a.pose == "crouch" )
	{
		self setFlaggedAnimKnobAllRestart( "transanim", %crouch_2run_f, %body, 1, 0.18, 1.0 );
		self.a.pose = "stand";
		wait( 0.25 );
	}
	else if ( self.a.movement == "stop" )
	{
		self setFlaggedAnimKnobAllRestart( "transanim", %stand_2_run_f_2, %body, 1, 0.18, 1.0 );
		wait( 0.22 );
	}
}

main()
{
	self endon( "killanimscript" );
	self endon( "death" );

	if ( !isDefined( self.a ) )
		self.a = spawnStruct();
	if ( !isDefined( self.a.pose ) )
		self.a.pose = "stand";
	if ( !isDefined( self.a.movement ) )
		self.a.movement = "stop";

	self orientmode( "face motion" );
	self animmode( "normal" );
	self.safetochangescript = true;

	shield = isDefined( self.survival_shield ) && self.survival_shield;
	self enterMoveTransition( shield );
	self.a.movement = "run";

	lastClip = "";
	lastRate = -1.0;
	for ( ;; )
	{
		rate = 1.0;
		if ( isDefined( self.moveplaybackrate ) && self.moveplaybackrate > 0.2 )
			rate = self.moveplaybackrate;
		else if ( isDefined( self.survival_speed ) && self.survival_speed > 0.2 )
			rate = self.survival_speed;

		clipName = self pickMoveClip( shield );
		if ( clipName != lastClip || rate != lastRate )
		{
			self applyMoveClip( clipName, rate );
			lastClip = clipName;
			lastRate = rate;
		}
		wait( 0.2 );
	}
}
