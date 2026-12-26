// coop soldier death animscript (clean-room, retail 3.19 generic_human.atr / common_gametype_survival).
// SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );

	self stopsounds();
	self setFlaggedAnimKnobAll( "deathanim", %exposed_death, %body, 1, 0.1, 1.0 );
	wait( 1.0 );
}
