// coop soldier close-combat/melee animscript (clean-room, retail 3.19 generic_human.atr / common_gametype_survival).
// SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
	self endon( "death" );

	if ( !isDefined( self.a ) )
		self.a = spawnStruct();
	if ( !isDefined( self.a.pose ) )
		self.a.pose = "stand";
	self.a.movement = "stop";

	self orientmode( "face enemy" );
	self animmode( "normal" );

	shield = isDefined( self.survival_shield ) && self.survival_shield;
	for ( ;; )
	{
		self.safetochangescript = false;
		if ( shield )
		{
			self.a.pose = "crouch";
			self setFlaggedAnimKnobAllRestart( "meleeanim", %riotshield_basha_attack, %body, 1, 0.15, 1.0 );
			len = getAnimLength( %riotshield_basha_attack );
			if ( !isDefined( len ) || len <= 0.2 )
				len = 0.75;
			wait( len * 0.85 );
			self.safetochangescript = true;
			self setFlaggedAnimKnobAll( "combatanim", %riotshield_crouch_aim_5, %body, 1, 0.2, 1.0 );
			wait( 0.35 );
		}
		else
		{
			self.a.pose = "stand";
			firing = isDefined( self.survival_firing ) && self.survival_firing;
			meleeRecent = isDefined( self.survival_melee_swing ) && ( getTime() - self.survival_melee_swing < 400 );
			if ( meleeRecent && !firing )
			{
				self setFlaggedAnimKnobAllRestart( "meleeanim", %stand_2_melee_1, %body, 1, 0.15, 1.0 );
				len = getAnimLength( %stand_2_melee_1 );
				if ( !isDefined( len ) || len <= 0.2 )
					len = 0.7;
				wait( len * 0.85 );
				self.safetochangescript = true;
				self setFlaggedAnimKnobAll( "combatanim", %exposed_aim_5, %body, 1, 0.18, 1.0 );
				wait( 0.2 );
			}
			else
			{
				self.safetochangescript = true;
				self setFlaggedAnimKnobAll( "combatanim", %exposed_aim_5, %body, 1, 0.18, 1.0 );
				if ( firing )
					self setAnimRestart( %exposed_shoot_auto_v2, 1, 0.08, 1.0 );
				wait( 0.2 );
			}
		}
	}
}
