// Clean-room multiplayer quick-message radio handler.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	game[ "menu_quickcommands" ] = "quickcommands";
	game[ "menu_quickstatements" ] = "quickstatements";
	game[ "menu_quickresponses" ] = "quickresponses";

	precacheMenu( game[ "menu_quickcommands" ] );
	precacheMenu( game[ "menu_quickstatements" ] );
	precacheMenu( game[ "menu_quickresponses" ] );
}

quickcommands( response )
{
	self endon( "disconnect" );
	if ( !isDefined( self.pers[ "team" ] ) || self.pers[ "team" ] == "spectator" )
		return;

	self.spamdelay = true;
	wait( 1.0 );
	self.spamdelay = undefined;
}

quickstatements( response )
{
	self endon( "disconnect" );
	if ( !isDefined( self.pers[ "team" ] ) || self.pers[ "team" ] == "spectator" )
		return;

	self.spamdelay = true;
	wait( 1.0 );
	self.spamdelay = undefined;
}

quickresponses( response )
{
	self endon( "disconnect" );
	if ( !isDefined( self.pers[ "team" ] ) || self.pers[ "team" ] == "spectator" )
		return;

	self.spamdelay = true;
	wait( 1.0 );
	self.spamdelay = undefined;
}
