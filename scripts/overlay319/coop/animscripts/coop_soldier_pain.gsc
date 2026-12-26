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
	self setFlaggedAnimKnobAllRestart( "painanim", %exposed_pain_face, %body, 1, 0.12, 1.0 );
	len = getAnimLength( %exposed_pain_face );
	if ( !isDefined( len ) || len <= 0.1 )
		len = 0.55;
	wait( len );
	self animmode( "normal" );
}
