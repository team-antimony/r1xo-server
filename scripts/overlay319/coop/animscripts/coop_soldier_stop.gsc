// coop soldier stop animscript (clean-room, retail 3.19 generic_human.atr / common_gametype_survival).
// SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
	self endon( "death" );

	self orientmode( "face motion" );
	self animmode( "normal" );
	self.safetochangescript = true;

	len = getAnimLength( %exposed_idle_alert_v1 );
	if ( !isDefined( len ) || len <= 0.2 )
		len = 2.0;

	for ( ;; )
	{
		self setFlaggedAnimKnobAllRestart( "stopanim", %exposed_idle_alert_v1, %body, 1, 0.3, 1.0 );
		wait( len );
	}
}
