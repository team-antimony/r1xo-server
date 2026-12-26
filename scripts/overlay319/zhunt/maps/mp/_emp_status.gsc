// SPDX-License-Identifier: AGPL-3.0-or-later
isEMPed()
{
	if ( isDefined( self.empGrenaded ) && self.empGrenaded && self.team != "spectator" )
		return true;
	if ( self.team == "spectator" )
		return false;

	if ( level.teamBased )
		return ( level.teamEMPed[self.team] );
	else
		return ( isDefined( level.empPlayer ) && level.empPlayer != self );
}
