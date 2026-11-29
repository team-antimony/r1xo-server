// Scout (specialty_paint / PERKS_PAINT): private head markers for live Roarers.
// Uses the mounted Build164 boss marker; no change to hitboxes or damage.
// SPDX-License-Identifier: AGPL-3.0-or-later
init()
{
	precacheShader( "hud_fofbox_hostile_boss" );
	level.zm_weakpoints_ended = false;
	level thread on_connect();
	level thread on_end();
}

on_connect()
{
	level endon( "end_game" );
	for ( ;; )
	{
		level waittill( "connected", player );
		state = spawnStruct();
		state.entries = [];
		player.zm_weakpoints = state;
		player thread track( state );
		player thread on_disconnect( state );
	}
}

track( state )
{
	self endon( "disconnect" );
	level endon( "end_game" );
	for ( ;; )
	{
		self refresh( state );
		wait 0.05;
	}
}

can_see_markers()
{
	return !level.zm_weakpoints_ended && !level.gameEnded &&
		isAlive( self ) && self.sessionstate == "playing" &&
		!( isDefined( self.laststand ) && self.laststand ) &&
		!( isDefined( self.zm_escaped ) && self.zm_escaped ) &&
		getDvarInt( "scr_game_perks" ) && self hasPerk( "specialty_paint" );
}

is_target( target )
{
	return isDefined( target ) && isAlive( target ) &&
		isDefined( target.zm_special_kind ) &&
		( target.zm_special_kind == "heavy" || target.zm_special_kind == "heavy_armed" ) &&
		( target codol_hasTag( "j_head" ) );
}

refresh( state )
{
	if ( !self can_see_markers() )
	{
		clear( state );
		return;
	}
	foreach ( entry in state.entries )
		entry.keep = false;
	foreach ( target in level.zombies )
	{
		if ( !is_target( target ) )
			continue;
		entry = undefined;
		foreach ( previous in state.entries )
		{
			if ( isDefined( previous.target ) && previous.target == target )
			{
				entry = previous;
				break;
			}
		}
		if ( !isDefined( entry ) )
		{
			entry = spawnStruct();
			entry.target = target;
			entry.anchor = spawn( "script_model", target getTagOrigin( "j_head" ) );
			entry.anchor notSolid();
			entry.hud = newClientHudElem( self );
			entry.hud.horzAlign = "fullscreen";
			entry.hud.vertAlign = "fullscreen";
			entry.hud.alignX = "center";
			entry.hud.alignY = "middle";
			// Damage popups already reserve 30 of the 31 current HUD slots.
			// Share the skills' independent archival bank so every head is sent.
			entry.hud.archived = true;
			entry.hud.foreground = true;
			entry.hud.hidewheninmenu = true;
			entry.hud.color = ( 1, 0.15, 0.15 );
			entry.hud.alpha = 1;
			entry.hud.sort = 9;
			// Screen-space diameter, like the reference's thin circle. A material
			// targeting an invisible anchor has no waypoint arrow or distance text.
			entry.hud setShader( "hud_fofbox_hostile_boss", 20, 20 );
			entry.hud setTargetEnt( entry.anchor );
			state.entries[ state.entries.size ] = entry;
		}
		entry.keep = true;
		// Sample the animated bone, including roar/stomp, instead of origin+height.
		entry.anchor.origin = target getTagOrigin( "j_head" );
	}
	retained = [];
	foreach ( entry in state.entries )
	{
		if ( entry.keep )
			retained[ retained.size ] = entry;
		else
			destroy_entry( entry );
	}
	state.entries = retained;
}

destroy_entry( entry )
{
	if ( isDefined( entry.hud ) )
		entry.hud destroy();
	if ( isDefined( entry.anchor ) )
		entry.anchor delete();
}

clear( state )
{
	foreach ( entry in state.entries )
		destroy_entry( entry );
	state.entries = [];
}

on_disconnect( state )
{
	self waittill( "disconnect" );
	// Native code owns disconnected HUDs; captured refs also release our anchors.
	clear( state );
}

on_end()
{
	level waittill( "end_game" );
	level.zm_weakpoints_ended = true;
	foreach ( player in getPlayers() )
		if ( isDefined( player.zm_weakpoints ) )
			clear( player.zm_weakpoints );
}
