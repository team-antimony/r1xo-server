// coop soldier pain animscript (clean-room, retail 3.19 generic_human.atr / common_gametype_survival).
// SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
	self endon( "death" );

	self orientmode( "face motion" );
	self animmode( "normal" );
	self setFlaggedAnimKnobAll( "painanim", %exposed_pain_face, %body, 1, 0.1, 1.0 );
	wait( 0.4 );
}
