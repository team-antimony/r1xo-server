// coop soldier jump animscript (clean-room, retail 3.19 generic_human.atr / common_gametype_survival).
// SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
	self endon( "death" );

	self orientmode( "face motion" );
	self animmode( "normal" );
	self setFlaggedAnimKnobAll( "jumpanim", %run_lowready_f, %body, 1, 0.15, 1.0 );
	wait( 0.25 );
}
