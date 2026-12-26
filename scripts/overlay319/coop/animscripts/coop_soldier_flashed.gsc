// coop soldier flashed animscript (clean-room, retail 3.19 generic_human.atr / common_gametype_survival).
// SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
	self endon( "death" );

	self orientmode( "face current" );
	self animmode( "normal" );
	self setFlaggedAnimKnobAll( "flashanim", %exposed_idle_reacta, %body, 1, 0.15, 1.0 );
	wait( 0.5 );
}
