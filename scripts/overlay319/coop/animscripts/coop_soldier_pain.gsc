// coop soldier pain animscript (clean-room, retail 3.19 generic_human.atr / common_gametype_survival).
// SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
	self endon( "death" );

	if ( isDefined( self.allowpain ) && !self.allowpain )
		return;

	now = getTime();
	if ( isDefined( self.soldier_last_pain ) && now - self.soldier_last_pain < 1500 )
		return;
	self.soldier_last_pain = now;

	self orientmode( "face motion" );
	self animmode( "gravity" );

	animClip = %exposed_pain_face;
	if ( isDefined( self.survival_shield ) && self.survival_shield )
	{
		animClip = %riotshield_crouch_pain;
	}
	else if ( isDefined( self.a ) && isDefined( self.a.pose ) && self.a.pose == "crouch" )
	{
		if ( randomInt( 2 ) == 0 )
			animClip = %exposed_crouch_pain_chest;
		else
			animClip = %exposed_crouch_pain_flinch;
	}
	else if ( isDefined( self.a ) && isDefined( self.a.movement ) && self.a.movement == "run" )
	{
		animClip = %run_pain_stomach_stumble;
	}
	else if ( randomInt( 2 ) == 1 )
	{
		animClip = %stand_exposed_extendedpain_chest;
	}

	self setFlaggedAnimKnobAllRestart( "painanim", animClip, %body, 1, 0.12, 1.0 );
	len = getAnimLength( animClip );
	if ( !isDefined( len ) || len <= 0.1 )
		len = 0.55;
	wait( len );
	self animmode( "normal" );
}
