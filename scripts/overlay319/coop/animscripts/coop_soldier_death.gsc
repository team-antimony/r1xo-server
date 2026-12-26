// coop soldier death animscript (clean-room, retail 3.19 generic_human.atr / common_gametype_survival).
// SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );

	self stopsounds();
	self animmode( "gravity" );

	self setFlaggedAnimKnobAllRestart( "deathanim", %exposed_death, %body, 1, 0.15, 1.0 );
	len = getAnimLength( %exposed_death );
	if ( !isDefined( len ) || len <= 0.1 )
		len = 1.4;

	self thread death_ragdoll_trigger( len * 0.65 );
	wait( len + 0.1 );
}

death_ragdoll_trigger( delay )
{
	self endon( "killanimscript" );
	wait( delay );
	if ( isDefined( self ) )
		self startRagdoll();
}
