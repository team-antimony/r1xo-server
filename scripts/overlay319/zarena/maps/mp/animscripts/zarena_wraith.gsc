#using_animtree( "generic_human" );

precache()
{
	level.zarena_wraith_ready = false;
	if ( !codol_isModelMounted( "za_island_pirateboss" ) )
		return;
	precacheModel( "za_island_pirateboss" );
	level.zarena_wraith_emerge_fx = loadFX( "zombie/island/fx_zi_wraith_emerge" );
	level.zarena_wraith_ready = true;
}

stage_origin()
{
	mark = ( -3744, 276, 492 );
	if ( canSpawn( mark ) )
		return mark;
	offsets = [];
	offsets[ 0 ] = ( 0, 0, 0 );
	offsets[ 1 ] = ( 0, -48, 0 );
	offsets[ 2 ] = ( -48, 0, 0 );
	offsets[ 3 ] = ( 48, 0, 0 );
	offsets[ 4 ] = ( 0, 48, 0 );
	foreach ( offset in offsets )
	{
		point = mark + offset;
		trace = bulletTrace( point + ( 0, 0, 96 ), point - ( 0, 0, 96 ), false, undefined );
		if ( !isDefined( trace ) || trace[ "fraction" ] >= 1 || trace[ "normal" ][ 2 ] < 0.5 )
			continue;
		point = trace[ "position" ] + ( 0, 0, 8 );
		if ( canSpawn( point ) && codol_navcomponent( point ) >= 0 )
			return point;
	}
	return undefined;
}

// Reserve a real actor before any future inventory debit. It is not a wave enemy.
stage( health )
{
	if ( level.gameEnded || level.zarena_region != "cavern" ||
	     !isDefined( level.zarena_wraith_ready ) || !level.zarena_wraith_ready ||
	     isDefined( level.zarena_wraith ) || !isDefined( level.zarena_melee_weapon ) || health <= 0 )
		return undefined;
	origin = stage_origin();
	if ( !isDefined( origin ) )
	{
		codolprintln( "CoDOL zarena Wraith: no valid floor near the cave start" );
		return undefined;
	}
	boss = level.zarena_spawner spawnActor();
	if ( !isDefined( boss ) )
	{
		codolprintln( "CoDOL zarena Wraith: no actor available for staging" );
		return undefined;
	}
	boss hide();
	boss setCanDamage( false );
	boss.ignoreall = true;
	boss.is_zombie = true;
	boss.zarena_wraith = true;
	boss.zarena_wraith_staged = true;
	boss.allowpain = false;
	boss detachAll();
	boss setModel( "za_island_pirateboss" );
	boss forceTeleport( origin, ( 0, 270, 0 ) );
	boss.health = health;
	boss.maxhealth = health;
	boss.aiweapon = level.zarena_melee_weapon;
	boss.meleeAttackDist = 64;
	boss.pathEnemyFightDist = 64;
	level.zarena_wraith = boss;
	level thread watch_lifetime( boss );
	return boss;
}

reveal( boss )
{
	if ( !isDefined( boss ) || !isDefined( level.zarena_wraith ) || boss != level.zarena_wraith ||
	     !boss.zarena_wraith_staged || level.gameEnded || level.zarena_region != "cavern" )
		return false;
	boss.zarena_wraith_staged = false;
	boss show();
	if ( level.zarena_wraith_emerge_fx > 0 )
		playFX( level.zarena_wraith_emerge_fx, boss.origin );
	boss thread entrance();
	return true;
}

entrance()
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	clip = %zom_wraith_spawn_entrance;
	self animscripted( "zarena_wraith_entrance", self.origin, self.angles, clip, "nophysics", %body, 1, 0.05 );
	wait( getAnimLength( clip ) );
	if ( level.zarena_region != "cavern" )
		return;
	self.zarena_wraith_live = true;
	self stopanimscripted();
	self setCanDamage( true );
	self.ignoreall = false;
	self thread maps\mp\gametypes\_zarena_pve::chase_player();
}

watch_lifetime( boss )
{
	while ( isDefined( boss ) && isAlive( boss ) && !level.gameEnded && level.zarena_region == "cavern" )
		wait 0.25;
	if ( isDefined( boss ) && isAlive( boss ) )
	{
		boss setCanDamage( true );
		boss doDamage( boss.health + 100, boss.origin );
	}
	if ( !isDefined( level.zarena_wraith ) || level.zarena_wraith == boss )
		level.zarena_wraith = undefined;
}

idle()
{
	self animmode( "nophysics" );
	if ( isDefined( self.zarena_wraith_live ) && self.zarena_wraith_live )
		self setAnimKnobAll( %zom_wraith_sword_idle, %body, 1, 0.1, 1 );
	for ( ;; )
		wait 0.1;
}

move()
{
	self animmode( "normal" );
	self orientmode( "face motion" );
	self setAnimKnobAll( %zom_wraith_sword_walk_f, %body, 1, 0.1, 1 );
	for ( ;; )
		wait 0.1;
}

attack()
{
	self endon( "death" );
	for ( ;; )
	{
		if ( !isDefined( self.zarena_wraith_live ) || !self.zarena_wraith_live ||
		     !self maps\mp\animscripts\zombie_combat::can_swing_at_enemy() )
		{
			self.safeToChangeScript = true;
			wait 0.05;
			continue;
		}
		self.safeToChangeScript = false;
		self orientmode( "face enemy" );
		self animmode( "zonly_physics" );
		clip = %zom_wraith_sword_melee_swipe;
		times = getNotetrackTimes( clip, "fire" );
		self setAnimKnobAllRestart( clip, %body, 1, 0.1, 1 );
		duration = getAnimLength( clip );
		if ( times.size > 0 )
		{
			wait( max( 0.05, duration * times[ 0 ] ) );
			if ( self maps\mp\animscripts\zombie_combat::can_swing_at_enemy() )
				self maps\mp\animscripts\zombie_combat::land_melee_hit();
			wait( max( 0.05, duration * ( 1 - times[ 0 ] ) ) );
		}
		else
			wait( duration );
		self.safeToChangeScript = true;
		self animmode( "normal" );
		wait 0.1;
	}
}
