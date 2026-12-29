// coop soldier death animscript (clean-room, retail 3.19 generic_human.atr / common_gametype_survival).
// SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );

	self stopsounds();
	self animmode( "gravity" );

	animClip = %exposed_death;
	if ( isDefined( self.a ) && isDefined( self.a.pose ) && self.a.pose == "crouch" )
	{
		if ( randomInt( 2 ) == 0 )
			animClip = %exposed_crouch_death_fetal;
		else
			animClip = %exposed_crouch_death_twist;
	}
	else if ( isDefined( self.a ) && isDefined( self.a.movement ) && self.a.movement == "run" )
	{
		if ( randomInt( 2 ) == 0 )
			animClip = %run_death_facedown;
		else
			animClip = %run_death_roll;
	}
	else
	{
		pick = randomInt( 3 );
		if ( pick == 0 )
			animClip = %stand_death_fallside;
		else if ( pick == 1 )
			animClip = %stand_death_chest_stunned;
		else
			animClip = %stand_death_head_straight_back;
	}

	self setFlaggedAnimKnobAllRestart( "deathanim", animClip, %body, 1, 0.15, 1.0 );
	len = getAnimLength( animClip );
	if ( !isDefined( len ) || len <= 0.1 )
		len = 1.4;

	self thread death_ragdoll_trigger( len * 0.65 );
	wait( len + 0.1 );
}

death_ragdoll_trigger( delay )
{
	self endon( "killanimscript" );
	wait( delay );
	if ( isDefined( self ) )
		self startRagdoll();
}
