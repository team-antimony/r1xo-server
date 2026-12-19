// Clean-room Zarena zombie turn animscript.
// SPDX-License-Identifier: AGPL-3.0-or-later

#using_animtree( "generic_human" );

main()
{
	self endon( "killanimscript" );
	self endon( "death" );
	self.safetochangescript = true;
	self orientMode( "face goal" );
	wait 0.15;
}
