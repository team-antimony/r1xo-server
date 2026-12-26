// Persistent MP backpack skills, using the mounted C1 perk artwork.
// SPDX-License-Identifier: AGPL-3.0-or-later
init()
{
	level.codolPerkHudDefs = [];
	for ( row = 0; row < 256; row++ )
	{
		name = tableLookupByRow( "mp/coPerkStatsTable.csv", row, 1 );
		if ( name == "" )
			break;
		slot = tableLookupByRow( "mp/coPerkStatsTable.csv", row, 5 );
		if ( slot != "perk1" && slot != "perk2" && slot != "perk3" &&
		     slot != "upgrade1" && slot != "upgrade2" && slot != "upgrade3" )
			continue;
		icon = tableLookupByRow( "mp/coPerkStatsTable.csv", row, 3 );
		if ( icon == "" )
			continue;
		precacheShader( icon );
		level.codolPerkHudDefs[ name ] = icon;
	}
	level thread cleanup_on_end();
}

set_loadout( perk1, perk2, perk3 )
{
	// Survival's original HUD already displays the native perk slots.
	if ( isDefined( level.coop_survival ) && level.coop_survival )
	{
		if ( isDefined( self.codolPerkHud ) )
			self clear();
		return;
	}
	self clear();
	if ( level.gameEnded || game["state"] == "postgame" )
		return;
	perks = [];
	perks[0] = perk1;
	perks[1] = perk2;
	perks[2] = perk3;
	for ( slot = 0; slot < 3; slot++ )
	{
		name = perks[slot];
		// Use the validated, granted selection, not a stale profile/class menu.
		if ( !isDefined( name ) || !isDefined( level.codolPerkHudDefs[name] ) || !self hasPerk( name ) )
			continue;
		upgrade = tableLookup( "mp/coPerkStatsTable.csv", 1, name, 8 );
		if ( isDefined( level.codolPerkHudDefs[upgrade] ) && self hasPerk( upgrade ) )
			name = upgrade;
		self draw_icon( name, slot );
	}
	self watch_lifetime();
}

draw_icon( name, slot )
{
	h = newClientHudElem( self );
	h.horzAlign = "right_adjustable";
	h.vertAlign = "bottom_adjustable";
	h.alignX = "left";
	h.alignY = "top";
	// Same safe-area-aware 32-unit diamond layout as the backpack HUD.
	h.x = -192 - slot * 14;
	h.y = -59 - ( slot % 2 ) * 13;
	h.alpha = 1;
	h.foreground = true;
	h.hidewheninmenu = true;
	h.hidewhendead = true;
	// Keep the skills out of the current bank used by transient HUDs.
	h.archived = true;
	h setShader( level.codolPerkHudDefs[name], 32, 32 );
	self.codolPerkHud[ self.codolPerkHud.size ] = h;
}

watch_lifetime()
{
	self thread cleanup_on_death();
	self thread cleanup_on_disconnect();
	self thread cleanup_on_spectate();
}

clear()
{
	if ( isDefined( self.codolPerkHud ) )
		foreach ( icon in self.codolPerkHud )
			if ( isDefined( icon ) )
				icon destroy();
	self.codolPerkHud = [];
	self notify( "codol_perk_hud_replaced" );
}

cleanup_on_death()
{
	self endon( "codol_perk_hud_replaced" );
	self endon( "disconnect" );
	self waittill( "death" );
	self clear();
}

cleanup_on_disconnect()
{
	self endon( "codol_perk_hud_replaced" );
	icons = self.codolPerkHud;
	self waittill( "disconnect" );
	// The native disconnect can already have removed self and its HUDs.
	// Only use captured handles; writing player fields here is invalid.
	foreach ( icon in icons )
		if ( isDefined( icon ) )
			icon destroy();
}

cleanup_on_spectate()
{
	self endon( "codol_perk_hud_replaced" );
	self endon( "disconnect" );
	self waittill( "joined_spectators" );
	self clear();
}

cleanup_on_end()
{
	level waittill( "game_ended" );
	foreach ( player in level.players )
		player clear();
}
