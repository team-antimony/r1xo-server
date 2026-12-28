// SPDX-License-Identifier: AGPL-3.0-or-later
// Chapter 1's authenticated misc/dm_ring_01 contains three sphere models.
// Their horizontal half-extent is 98.168 at scale 10.2 (1001 game units).
init()
{
	level.zhunt_umbrella_fx = loadFx( "misc/dm_ring_01" );
	precacheModel( "tag_origin" );
	precacheString( &"ZHUNT_OUT_OF_DOME_HINT" );
	precacheShader( "zhunt_message_bg" );
	precacheShader( "zhunt_message_warning" );
	level.zhunt_umbrella_active = false;
}

start()
{
	if ( level.zhunt_umbrella_active || !isDefined( level.zhunt_vehicle ) ) return;
	truck = level.zhunt_vehicle;
	anchor = spawn( "script_model", truck.origin );
	anchor setModel( "tag_origin" );
	// The FX offsets its beam toward the roof radar in vehicle space.
	anchor linkTo( truck, "tag_origin", (0,0,0), (0,0,0) );
	level.zhunt_umbrella_anchor = anchor;
	level.zhunt_umbrella_active = true;
	level thread monitor();
}

stop()
{
	if ( !isDefined( level.zhunt_umbrella_active ) || !level.zhunt_umbrella_active ) return;
	level.zhunt_umbrella_active = false;
	level notify( "zhunt_umbrella_stopped" );
	if ( isDefined( level.zhunt_umbrella_anchor ) )
	{
		stopFxOnTag( level.zhunt_umbrella_fx, level.zhunt_umbrella_anchor, "tag_origin" );
		level.zhunt_umbrella_anchor delete();
		level.zhunt_umbrella_anchor = undefined;
	}
	foreach ( player in level.players )
	{
		player.zhunt_umbrella_seen = undefined;
		player clearWarning();
	}
}

monitor()
{
	level endon( "zhunt_umbrella_stopped" );
	while ( !level.gameEnded && !level.zhunt_stage_finished && !level.zhunt_travelling && isDefined( level.zhunt_vehicle ) )
	{
		now = getTime();
		// Include late arrivals once without restarting the visible field.
		arrivals = [];
		foreach ( player in level.players )
		{
			if ( !isDefined( player.zhunt_umbrella_seen ) )
			{
				arrivals[arrivals.size] = player;
				player.zhunt_umbrella_seen = true;
			}
			if ( level.zhunt_cinematic || player.sessionstate != "playing" || !isAlive( player ) ||
				distanceSquared( player.origin, level.zhunt_umbrella_anchor.origin ) <= 1000 * 1000 )
			{
				player clearWarning();
				continue;
			}
			if ( !isDefined( player.zhunt_radiation_next ) )
				player showWarning();
			if ( now >= player.zhunt_radiation_next )
			{
				player.zhunt_radiation_next = now + 1000;
				// 25:02.75 and 25:03.75 show 900 -> 810 -> 720 HP.
				// Environmental damage uses the chapter's ordinary death/revive callbacks.
				damage = max( 1, int( player.maxhealth * 0.1 ) );
				player doDamage( damage, player.origin, level.zhunt_vehicle, player, 0, "MOD_GAS", 0, "none" );
			}
		}
		if ( arrivals.size )
			playFxOnTagForClients( level.zhunt_umbrella_fx, level.zhunt_umbrella_anchor, "tag_origin", arrivals );
		wait( 0.1 );
	}
	// Separate thread because stop notifies this monitor.
	level thread stop();
}

showWarning()
{
	self.zhunt_radiation_next = getTime();
	self.zhunt_radiation_hud = [];
	bg = self warningElement( 0, 120 );
	bg.alpha = 0.72;
	bg setShader( "zhunt_message_bg", 256, 32 );
	icon = self warningElement( -102, 121 );
	icon.alpha = 0.62;
	icon setShader( "zhunt_message_warning", 20, 19 );
	// The first glyph starts to the right of the icon at every HUD scale.
	text = self warningElement( -88, 121 );
	text.alignX = "left";
	text.font = "big";
	text.fontScale = 1.4;
	text.color = ( 0.88, 0.90, 0.85 );
	text.alpha = 0.64;
	text setText( &"ZHUNT_OUT_OF_DOME_HINT" );
}

warningElement( x, sort )
{
	elem = newClientHudElem( self );
	elem.horzAlign = "center";
	elem.vertAlign = "middle";
	elem.alignX = "center";
	elem.alignY = "middle";
	elem.x = x;
	elem.y = -136;
	elem.sort = sort;
	elem.foreground = true;
	elem.hidewheninmenu = true;
	elem.archived = false;
	self.zhunt_radiation_hud[self.zhunt_radiation_hud.size] = elem;
	return elem;
}

clearWarning()
{
	if ( !isDefined( self.zhunt_radiation_next ) ) return;
	self.zhunt_radiation_next = undefined;
	foreach ( elem in self.zhunt_radiation_hud ) elem destroy();
	self.zhunt_radiation_hud = undefined;
}
