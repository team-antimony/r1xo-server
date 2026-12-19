// Presentation consumes committed skill events; it never grants ownership or
// applies damage. These are mounted Build164 arena FX, not UI icon names.
init()
{
	fx = [];
	fx[ "tank" ] = loadFX( "maps/zombie_arena/fx_za_skill_tank_aura" );
	fx[ "support" ] = loadFX( "maps/zombie_arena/fx_za_skill_support_aura" );
	fx[ "heal" ] = loadFX( "maps/zombie_arena/fx_za_skill_heal" );
	fx[ "absorb" ] = loadFX( "maps/zombie_arena/fx_za_skill_damage_absorb" );
	fx[ "heal_all" ] = loadFX( "zombie/arena/heal_all" );
	fx[ "hit" ] = loadFX( "zombie/arena/aura_damaged" );
	fx[ "arc" ] = loadFX( "zombie/arena/tesla_shock" );
	fx[ "blast" ] = loadFX( "zombie/arena/rampager_carpet_bomb_exp" );
	fx[ "burn" ] = loadFX( "zombie/fire_head" );
	level.zarena_skill_fx = fx;
}

sound( alias )
{
	if ( soundExists( alias ) )
		self playLocalSound( alias );
}

at( kind, origin )
{
	if ( !isDefined( level.zarena_skill_fx ) || !isDefined( level.zarena_skill_fx[ kind ] ) )
		return;
	fx = level.zarena_skill_fx[ kind ];
	if ( fx > 0 )
		playFX( fx, origin );
}

// Each real buff has its own owned loop. The watch reconciles after travel,
// spawn and skill changes; life-end/stop synchronously release every loop.
loop( field, kind, enabled )
{
	if ( !isDefined( level.zarena_skill_fx ) )
		return;
	if ( !isDefined( self.zarena_skill_loops ) )
		self.zarena_skill_loops = [];
	was = isDefined( self.zarena_skill_loops[ field ] ) && self.zarena_skill_loops[ field ];
	if ( was == enabled )
		return;
	fx = level.zarena_skill_fx[ kind ];
	if ( fx > 0 )
	{
		if ( enabled )
			playFxOnTag( fx, self, "tag_origin" );
		else
			stopFxOnTag( fx, self, "tag_origin" );
	}
	self.zarena_skill_loops[ field ] = enabled;
}

update( enabled )
{
	tank = false;
	support = false;
	absorb = false;
	if ( enabled )
	{
		tank = self maps\mp\gametypes\_zarena_skills::has( 3 );
		support = self maps\mp\gametypes\_zarena_skills::has( 102 ) || self maps\mp\gametypes\_zarena_skills::has( 103 );
		absorb = isDefined( self.zarena_team_absorb_until ) && getTime() < self.zarena_team_absorb_until;
	}
	self loop( "zarena_tank_fx", "tank", tank );
	self loop( "zarena_support_fx", "support", support );
	self loop( "zarena_absorb_fx", "absorb", absorb );
}

// Bounded per-holder feedback for a committed result. Fast automatic weapons
// do not flood the sound channel or replicate an effect for every pellet.
proc( id, origin )
{
	if ( !isDefined( id ) || level.gameEnded || !isDefined( self ) )
		return;
	if ( !isDefined( self.zarena_skill_feedback_at ) )
		self.zarena_skill_feedback_at = [];
	now = getTime();
	if ( isDefined( self.zarena_skill_feedback_at[ id ] ) && now < self.zarena_skill_feedback_at[ id ] )
		return;
	self.zarena_skill_feedback_at[ id ] = now + 750;
	if ( id == 101 || id == 105 || id == 106 )
		at( "heal", origin );
	else if ( id == 107 )
		at( "heal_all", origin );
	else if ( id == 7 )
		at( "absorb", origin );
	else if ( id == 301 || id == 404 || id == 405 )
		at( "arc", origin );
	else if ( id == 306 || id == 307 )
		at( "blast", origin );
	else if ( id == 402 )
		at( "burn", origin + ( 0, 0, 48 ) );
	else if ( id == 2 || id == 3 || id == 102 || id == 304 || id == 201 || id == 204 || id == 205 || id == 206 || id == 401 )
		at( "hit", origin );
	if ( id == 1 || id == 5 || id == 303 || id == 406 )
		self sound( "zmb_powerup_grabbed" );
	else if ( id == 6 || id == 7 || id == 103 || id == 407 || id == 408 )
		self sound( "zmb_ui_skill_protected" );
	else if ( id == 404 || id == 405 || id == 301 )
		self sound( "zmb_tesla_zap" );
}

// Native bullet modifiers already changed the accepted HP delta. This hook
// supplies feedback only, using the same ID set, after finishActorDamage.
bullet_hit( enemy, means, hitloc )
{
	if ( means != "MOD_RIFLE_BULLET" && means != "MOD_PISTOL_BULLET" )
		return;
	if ( self maps\mp\gametypes\_zarena_skills::has( 206 ) && ( hitloc == "head" || hitloc == "helmet" ) )
		self proc( 206, enemy.origin );
	else if ( self maps\mp\gametypes\_zarena_skills::has( 205 ) && enemy.targetname == "zarena_skill_special" )
		self proc( 205, enemy.origin );
	else if ( self maps\mp\gametypes\_zarena_skills::has( 204 ) )
		self proc( 204, enemy.origin );
	else if ( self maps\mp\gametypes\_zarena_skills::has( 201 ) )
		self proc( 201, enemy.origin );
}
