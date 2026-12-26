// coop soldier combat animscript (clean-room, retail 3.19 generic_human.atr / common_gametype_survival).
// SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
	self endon( "death" );

	self orientmode( "face enemy" );
	self animmode( "normal" );
	self.safetochangescript = true;

	for ( ;; )
	{
		self setFlaggedAnimKnobAll( "combatanim", %exposed_aim_5, %body, 1, 0.15, 1.0 );
		self setAnim( %exposed_shoot_auto_v2, 1, 0.1, 1.0 );
		wait( 0.4 );
	}
}
