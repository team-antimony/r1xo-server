// coop soldier stop/aim/stance animscript (clean-room, retail 3.19 generic_human.atr / common_gametype_survival).
// SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree ("generic_human");

wantsCrouch()
{
	if ( isDefined( self.survival_shield ) && self.survival_shield )
		return true;
	if ( isDefined( self.survival_cover_crouch ) && self.survival_cover_crouch )
		return true;
	if ( isDefined( self.survival_move_phase ) &&
	     ( self.survival_move_phase == "hidden" || self.survival_move_phase == "sniper_hold" ) )
		return true;
	return false;
}

enterStopTransition( shield, wantCrouch )
{
	if ( shield || self.a.movement != "run" )
		return;
	if ( wantCrouch )
	{
		self setFlaggedAnimKnobAllRestart( "transanim", %run_2_crouch_f, %body, 1, 0.18, 1.0 );
		self.a.pose = "crouch";
		wait( 0.28 );
	}
	else
	{
		self setFlaggedAnimKnobAllRestart( "transanim", %run_2_stand_f_6, %body, 1, 0.18, 1.0 );
		self.a.pose = "stand";
		wait( 0.28 );
	}
}

updatePoseTransition( shield, wantCrouch )
{
	if ( shield )
	{
		self.a.pose = "crouch";
		return false;
	}
	if ( wantCrouch && self.a.pose != "crouch" )
	{
		self setFlaggedAnimKnobAllRestart( "transanim", %exposed_stand_2_crouch, %body, 1, 0.18, 1.0 );
		self.a.pose = "crouch";
		wait( 0.35 );
		return true;
	}
	if ( !wantCrouch && self.a.pose == "crouch" )
	{
		self setFlaggedAnimKnobAllRestart( "transanim", %exposed_crouch_2_stand, %body, 1, 0.18, 1.0 );
		self.a.pose = "stand";
		wait( 0.35 );
		return true;
	}
	return false;
}

playReloadAnim()
{
	self.survival_reload_pending = false;
	self orientmode( "face enemy" );
	if ( self.a.pose == "crouch" )
		self setFlaggedAnimKnobAllRestart( "reloadanim", %exposed_crouch_reload, %body, 1, 0.2, 1.0 );
	else
		self setFlaggedAnimKnobAllRestart( "reloadanim", %cqb_stand_reload_steady, %body, 1, 0.2, 1.0 );
	wait( 1.05 );
}

updateStopPose( shield, lastState )
{
	firing = isDefined( self.survival_firing ) && self.survival_firing;
	hasEnemy = isDefined( self.enemy );
	hidden = isDefined( self.survival_move_phase ) && self.survival_move_phase == "hidden";

	if ( shield )
	{
		self orientmode( "face enemy" );
		if ( lastState != "shield_aim" )
			self setFlaggedAnimKnobAll( "stopanim", %riotshield_crouch_aim_5, %body, 1, 0.22, 1.0 );
		return "shield_aim";
	}
	if ( hidden )
	{
		self orientmode( "face current" );
		if ( lastState != "cover_hide" )
			self setFlaggedAnimKnobAll( "stopanim", %covercrouch_hide_idle, %body, 1, 0.25, 1.0 );
		return "cover_hide";
	}
	if ( firing || hasEnemy )
	{
		self orientmode( "face enemy" );
		if ( self.a.pose == "crouch" )
		{
			if ( lastState != "crouch_aim" )
				self setFlaggedAnimKnobAll( "stopanim", %exposed_crouch_aim_5, %body, 1, 0.2, 1.0 );
			if ( firing )
				self setAnimRestart( %exposed_crouch_shoot_auto_v2, 1, 0.08, 1.0 );
			return "crouch_aim";
		}
		if ( lastState != "stand_aim" )
			self setFlaggedAnimKnobAll( "stopanim", %exposed_aim_5, %body, 1, 0.2, 1.0 );
		if ( firing )
			self setAnimRestart( %exposed_shoot_auto_v2, 1, 0.08, 1.0 );
		return "stand_aim";
	}
	self orientmode( "face current" );
	if ( self.a.pose == "crouch" )
	{
		if ( lastState != "crouch_idle" )
			self setFlaggedAnimKnobAll( "stopanim", %exposed_crouch_idle_alert_v1, %body, 1, 0.25, 1.0 );
		return "crouch_idle";
	}
	if ( lastState != "stand_idle" )
		self setFlaggedAnimKnobAll( "stopanim", %cqb_stand_idle, %body, 1, 0.25, 1.0 );
	return "stand_idle";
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

	self animmode( "normal" );
	self.safetochangescript = true;

	shield = isDefined( self.survival_shield ) && self.survival_shield;
	self enterStopTransition( shield, self wantsCrouch() );
	self.a.movement = "stop";

	lastState = "";
	for ( ;; )
	{
		if ( self updatePoseTransition( shield, self wantsCrouch() ) )
			lastState = "";
		if ( !shield && isDefined( self.survival_reload_pending ) && self.survival_reload_pending )
		{
			self playReloadAnim();
			lastState = "";
			continue;
		}
		lastState = self updateStopPose( shield, lastState );
		wait( 0.15 );
	}
}
