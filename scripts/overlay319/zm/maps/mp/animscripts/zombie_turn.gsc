// Clean-room zombie turn animation script.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self orientmode( "face motion" );
	for ( ;; )
	{
		wait( 0.05 );
	}
}
