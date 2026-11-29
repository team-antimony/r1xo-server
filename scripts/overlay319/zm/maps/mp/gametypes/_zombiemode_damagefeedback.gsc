// Client-owned feedback pool; native disconnect cleanup owns its HUD elements.
init()
{
	level.splitscreen = false;
	level.hardcoreMode = false;
	maps\mp\gametypes\_damagefeedback::init();
}

init_player()
{
	self.zm_damage_popups = [];
	self.zm_damage_outlines = [];
	self.zm_damage_anchors = [];
	self.zm_damage_popup_index = 0;
	// Match the range: six values plus four outlines each fit the current bank.
	for ( i = 0; i < 6; i++ )
	{
		anchor = spawn( "script_model", self.origin );
		anchor notSolid();
		self.zm_damage_anchors[ i ] = anchor;
		self.zm_damage_popups[ i ] = self popup_hud( false );
		for ( copy = 0; copy < 4; copy++ )
			self.zm_damage_outlines[ i * 4 + copy ] = self popup_hud( true );
	}
	self thread cleanup_anchors( self.zm_damage_anchors );
}

cleanup_anchors( anchors )
{
	self waittill( "disconnect" );
	foreach ( anchor in anchors )
		if ( isDefined( anchor ) )
			anchor delete();
}

popup_hud( shadow )
{
	h = newClientHudElem( self );
	h.horzAlign = "center";
	h.vertAlign = "middle";
	h.alignX = "center";
	h.alignY = "middle";
	h.font = "objective";
	h.fontScale = 1.2;
	h.alpha = 0;
	h.archived = false;
	// The retail Zombies HUD uses the foreground script-HUD draw pass.
	h.foreground = true;
	h.hidewheninmenu = true;
	h.color = ( 1, 1, 1 );
	h.sort = 12;
	if ( shadow )
	{
		h.color = ( 0.04, 0.025, 0.01 );
		h.sort = 11;
	}
	return h;
}

hit( amount, lethal, point, headshot, shotgun, scatter )
{
	if ( !isDefined( amount ) || amount <= 0 || !isDefined( self.zm_damage_popups ) || level.gameEnded )
		return;
	if ( !lethal )
		self maps\mp\gametypes\_damagefeedback::updateDamageFeedback( "standard" );
	slot = self.zm_damage_popup_index;
	self.zm_damage_popup_index = ( slot + 1 ) % self.zm_damage_popups.size;
	// codoMP_319: CoDOL's popup tick (common_gametype_zm), at most every 80 ms
	// so a fast gun or a shotgun spread does not stack it.
	if ( !isDefined( self.zm_damage_popup_sound_at ) || getTime() - self.zm_damage_popup_sound_at >= 80 )
	{
		self.zm_damage_popup_sound_at = getTime();
		self playLocalSound( "zmb_damage_popup" );
	}
	self thread damage_popup( slot, int( amount ), point, headshot, shotgun, scatter );
}

damage_popup( slot, amount, point, headshot, shotgun, scatter )
{
	self endon( "disconnect" );
	// A recycled slot cancels its previous fade, including same-frame pellets.
	event = "zm_damage_popup_" + slot;
	self notify( event );
	self endon( event );
	anchor = undefined;
	if ( shotgun )
	{
		anchor = self.zm_damage_anchors[ slot ];
		anchor.origin = point;
	}
	color = ( 1, 1, 1 );
	if ( headshot )
		color = ( 1, 0.5, 0.12 );
	self.zm_damage_popups[ slot ].color = color;
	x = 0;
	y = 0;
	// Explosive, shotgun and penetrated bullet hits spread around the aim/impact point.
	if ( scatter )
	{
		angle = ( slot % 2 ) * 180 + int( slot / 2 ) * 60 + randomFloatRange( -12, 12 );
		radius = randomFloatRange( 27, 39 );
		x = cos( angle ) * radius;
		y = sin( angle ) * radius;
	}
	drift = randomFloatRange( -20, 20 );
	self.zm_damage_popups[ slot ] launch_popup( amount, x, y, drift, anchor );
	for ( copy = 0; copy < 4; copy++ )
	{
		dx = -0.35 + ( copy % 2 ) * 0.7;
		dy = -0.35 + int( copy / 2 ) * 0.7;
		self.zm_damage_outlines[ slot * 4 + copy ] launch_popup( amount, x + dx, y + dy, drift, anchor );
	}
	wait 0.3;
	self.zm_damage_popups[ slot ] fade_popup();
	for ( copy = 0; copy < 4; copy++ )
		self.zm_damage_outlines[ slot * 4 + copy ] fade_popup();
}

launch_popup( amount, x, y, drift, anchor )
{
	// Keep the circular offsets in screen space, including ADS world projection.
	self moveOverTime( 0.001 );
	self.horzAlign = "center";
	self.vertAlign = "middle";
	if ( isDefined( anchor ) )
	{
		self.horzAlign = "fullscreen";
		self.vertAlign = "fullscreen";
	}
	self.x = x;
	self.y = y;
	self setValue( amount );
	self clearTargetEnt();
	if ( isDefined( anchor ) )
		self setTargetEnt( anchor );
	self fadeOverTime( 0.001 );
	self.alpha = 1;
	self moveOverTime( 0.6 );
	self.x = x + drift;
	self.y = y - 124;
}

fade_popup()
{
	self fadeOverTime( 0.3 );
	self.alpha = 0;
}
