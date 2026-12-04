// SPDX-License-Identifier: AGPL-3.0-or-later
// r1-server: displays sv_motd (or g_motd) to each human player once on their first spawn.

init()
{
	level thread onPlayerConnect();
}

onPlayerConnect()
{
	level endon( "game_ended" );

	for ( ;; )
	{
		level waittill( "connected", player );
		player thread showMotdOnFirstSpawn();
	}
}

showMotdOnFirstSpawn()
{
	self endon( "disconnect" );
	level endon( "game_ended" );

	if ( isDefined( self.pers["codolCombatBot"] ) || isDefined( self.pers["isBot"] ) )
		return;

	if ( isDefined( self.pers["r1MotdShown"] ) && self.pers["r1MotdShown"] )
		return;

	self waittill( "spawned_player" );

	// Short delay so the MOTD does not collide with the initial fade-in or team splash.
	wait 1.5;

	if ( isDefined( self.pers["codolCombatBot"] ) || isDefined( self.pers["isBot"] ) )
		return;

	motd = getDvar( "sv_motd" );
	if ( !isDefined( motd ) || motd == "" )
		motd = getDvar( "g_motd" );
	if ( !isDefined( motd ) || motd == "" )
		return;

	self.pers["r1MotdShown"] = true;
	self iPrintLnBold( motd );
	self iPrintLn( motd );
}
