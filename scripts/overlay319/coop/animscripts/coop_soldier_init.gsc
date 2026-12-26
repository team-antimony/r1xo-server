// coop soldier init animscript (clean-room, retail 3.19 generic_human.atr / common_gametype_survival).
// SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );

	if ( !isDefined( self.a ) )
		self.a = spawnStruct();
	self.a.pose = "stand";
	self.a.movement = "run";

	self.animplaybackrate = 1.0;
	self.moveplaybackrate = 1.0;
	if ( isDefined( self.survival_speed ) && self.survival_speed > 0.2 )
		self.moveplaybackrate = self.survival_speed;

	self.safetochangescript = true;
	self setFlaggedAnimKnobAll( "initanim", %exposed_idle_alert_v1, %body, 1, 0.1, self.animplaybackrate );
}
