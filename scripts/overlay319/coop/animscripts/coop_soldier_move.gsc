// coop soldier move animscript. See coop_soldier_init.gsc.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	self endon( "killanimscript" );

	self orientmode( "face motion" );
	self animmode( "normal" );

	for ( ;; )
		wait 0.2;
}
