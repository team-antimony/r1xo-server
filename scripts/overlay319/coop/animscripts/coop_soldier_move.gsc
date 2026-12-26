// coop soldier move animscript (clean-room, retail 3.19 generic_human.atr / common_gametype_survival).
// SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
	self endon( "death" );

	self orientmode( "face motion" );
	self animmode( "normal" );
	self.safetochangescript = true;

	lastRate = -1.0;
	for ( ;; )
	{
		rate = 1.0;
		if ( isDefined( self.moveplaybackrate ) && self.moveplaybackrate > 0.2 )
			rate = self.moveplaybackrate;
		else if ( isDefined( self.survival_speed ) && self.survival_speed > 0.2 )
			rate = self.survival_speed;

		if ( rate != lastRate )
		{
			self setFlaggedAnimKnobAll( "runanim", %run_lowready_f, %body, 1, 0.2, rate );
			lastRate = rate;
		}
		wait( 0.25 );
	}
}
