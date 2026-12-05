precache()
{
	level.zarena_cutlass_ready = false;
	/* THE RIDER'S CLIPS. MEASURED on this map: the animation resolver runs the
	 * NCS164 path (za_island is on the whitelist), so a name must be registered
	 * with precacheMpAnim before scriptModelPlayAnim can resolve it. Both names
	 * are carried by animtrees/zombie_monkey.atr and by no other ATR of the
	 * zone, which is the resolver's "exactly one tree carries it" test.
	 *
	 * The balloon clips are the authored ones: the monkey rides the balloon in
	 * zom_monkey_balloon_idle and leaves it in zom_monkey_balloon_fall_out.
	 * precacheMpAnim is only legal before the first wait, hence this position
	 * ahead of the early returns. */
	precacheMpAnim( "zom_monkey_balloon_idle" );
	precacheMpAnim( "zom_monkey_balloon_fall_in" );
	precacheMpAnim( "zom_monkey_balloon_fall_loop" );
	precacheMpAnim( "zom_monkey_balloon_fall_out" );
	precacheMpAnim( "zom_monkey_taunt_01" );
	precacheMpAnim( "zom_monkey_taunt_02" );
	weapon = "supercutlass_mp";
	if ( !codol_isModelMounted( "za_island_monkey_balloon" ) ||
	     !codol_isModelMounted( "zombie_arena_powerup_superaxe" ) || getWeaponIndexFromName( weapon ) <= 0 )
		return;
	precacheItem( weapon );
	precacheModel( "za_island_monkey_balloon" );
	precacheModel( "zombie_arena_powerup_superaxe" );
	/* THE RIDER. The zone mounts four monkey bodies. MEASURED from the shipped
	 * animtree (animtrees/zombie_monkey.atr, dumped out of za_island.ff.zone):
	 * the only monkey clips this zone carries are the zom_monkey_* set --
	 * zom_monkey_balloon_idle/fall_in/fall_loop/fall_out under the "scripted"
	 * node, plus throw/taunt/attack/idle/death/sprint. Those are the UNDEAD
	 * monkey's clips. mp_livemonkey_brown/green/yellow are the multiplayer
	 * monkey-bomb bodies: their own clips live in the multiplayer tree, which
	 * this zone does not mount at all, so a play on them resolves and is
	 * published but the client has no bone track to apply it to -- the
	 * "monkey has no animation" report. mp_undeadmonkey is the one body whose
	 * rig the zom_monkey_* tracks were authored against.
	 *
	 * zarena_monkey_model overrides the choice for a look test without a
	 * rebuild (empty = built-in choice). */
	level.zarena_cutlass_monkey = "none";
	override = getDvar( "zarena_monkey_model" );
	if ( override != "" && codol_isModelMounted( override ) )
		level.zarena_cutlass_monkey = override;
	else if ( codol_isModelMounted( "mp_undeadmonkey" ) )
		level.zarena_cutlass_monkey = "mp_undeadmonkey";
	else if ( codol_isModelMounted( "mp_livemonkey_brown" ) )
		level.zarena_cutlass_monkey = "mp_livemonkey_brown";
	else if ( codol_isModelMounted( "mp_livemonkey_green" ) )
		level.zarena_cutlass_monkey = "mp_livemonkey_green";
	else if ( codol_isModelMounted( "mp_livemonkey_yellow" ) )
		level.zarena_cutlass_monkey = "mp_livemonkey_yellow";
	if ( level.zarena_cutlass_monkey != "none" )
		precacheModel( level.zarena_cutlass_monkey );
	level.zarena_cutlass_balloon_fx = loadFX( "zombie/island/fx_zi_balloon_pop" );
	level.zarena_cutlass_ready = true;
}

start_random_event( wave )
{
	if ( !level.zarena_cutlass_ready )
		return false;
	foreach ( player in getPlayers() )
	{
		if ( !maps\mp\gametypes\_zarena_team_skills::usable( player ) )
			continue;
		angles = player getPlayerAngles();
		forward = anglesToForward( ( 0, angles[ 1 ], 0 ) );
		start = player.origin + forward * 112 + ( 0, 0, 105 );
		end = player.origin + forward * 320 + ( 0, 0, 130 );
		if ( !bulletTracePassed( player.origin + ( 0, 0, 48 ), start, false, player ) ||
		     !bulletTracePassed( start, end, false, player ) )
			continue;
		balloon = spawn( "script_model", start );
		if ( !isDefined( balloon ) )
			continue;
		balloon setModel( "za_island_monkey_balloon" );
		/* The rider hangs under the balloon, one body-length down. */
		monkey = undefined;
		if ( isDefined( level.zarena_cutlass_monkey ) && level.zarena_cutlass_monkey != "none" )
			monkey = spawn_monkey_rider( start - ( 0, 0, 42 ) );
		ent = "none";
		if ( isDefined( monkey ) )
			ent = monkey getEntityNumber();
		codolprintln( "CoDOL zarena monkey: spawned balloon at " + start + " rider=" + level.zarena_cutlass_monkey + " ent=" + ent );
		level thread balloon_event( wave, balloon, end, monkey );
		return true;
	}
	return false;
}

/* THE RIDER ENTITY. An ACTOR, not a script_model.
 *
 * MEASURED (two live runs): scriptModelPlayAnim is accepted by the server for
 * this rider -- precacheMpAnim registers the clip, resolve_ncs164 finds it in
 * exactly one ATR, the 164 snapshot carries ES+0x60/0x98, and no
 * "cannot play animation" line is ever printed -- yet the client draws the
 * model in bind pose. docs/research/script-model-animation164.md records the
 * same gap: that path was never proven to render bones. An actor uses the
 * engine's ordinary animation path, the one every zombie on this island
 * already uses, so the rider really animates.
 *
 * The actor is held in the air by the same nogravity/noclip recipe
 * zarena_bugger.gsc uses for its flyer, and positioned by monkey_follow.
 * A spawner failure falls back to the old script_model prop so the event still
 * shows a rider on a map without one. */
spawn_monkey_rider( origin )
{
	if ( isDefined( level.zarena_spawner ) )
	{
		ai = level.zarena_spawner spawnActor();
		if ( isDefined( ai ) )
		{
			yaw = randomInt( 360 );
			ai forceteleport( origin, ( 0, yaw, 0 ) );
			/* detachAll first, exactly like the crab swap: the default spawn
			 * body carries its own attached parts, and setModel alone leaves
			 * them floating around the new model. */
			ai detachAll();
			ai setModel( level.zarena_cutlass_monkey );
			ai.maxhealth = 100000;
			ai.health = 100000;
			/* Same air-actor recipe as the flyer: clear the threat so the
			 * native locomotion stops issuing goals, remove the melee range,
			 * and take gravity out of the loop. */
			ai.ignoreall = true;
			ai.ignoreme = true;
			ai.meleeAttackDist = 0;
			ai.pathEnemyFightDist = 0;
			ai.stopAnimDistSq = 0;
			ai.disableArrivals = true;
			ai.disableExits = true;
			ai.dropweapon = false;
			ai.zarena_monkey_rider = true;
			ai animmode( "nogravity" );
			ai animmode( "noclip" );
			ai thread monkey_keep_airborne();
			codolprintln( "CoDOL zarena monkey: actor rider " + ai getEntityNumber() );
			return ai;
		}
	}
	prop = spawn( "script_model", origin );
	if ( !isDefined( prop ) )
		return undefined;
	prop setModel( level.zarena_cutlass_monkey );
	prop notSolid();
	codolprintln( "CoDOL zarena monkey: prop rider (no spawner actor)" );
	return prop;
}

/* CODOL_ActorSwitchScript clears scriptAnimMode on every animscript
 * replacement, so the air mode must be re-asserted until the drop. */
monkey_keep_airborne()
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		if ( level.gameEnded || !isAlive( self ) )
			return;
		if ( isDefined( self.zarena_dropping ) )
			return;
		self animmode( "nogravity" );
		self animmode( "noclip" );
		wait 0.1;
	}
}

/* One teardown for both rider kinds: an actor is retired through damage (the
 * wave sweeper already owns corpse removal), a script_model through delete. */
monkey_remove( monkey )
{
	if ( !isDefined( monkey ) )
		return;
	if ( isDefined( monkey.zarena_monkey_rider ) )
	{
		monkey doDamage( monkey.health + 100, monkey.origin );
		return;
	}
	monkey delete();
}

balloon_event( wave, balloon, end, monkey )
{
	balloon.health = 100000;
	balloon setCanDamage( true );
	balloon thread record_pop();
	/* The engine has no moveTo builtin (the stock one lives in _utility.gsc,
	 * which this package never loads), so the flight is a script glide on its
	 * own thread: balloon_event must keep polling for the pop while the
	 * balloon drifts, and the follow loop has to start with the flight. */
	level thread monkey_balloon_glide( balloon, end, 14 );
	if ( isDefined( monkey ) )
	{
		level thread monkey_follow( balloon, monkey );
		level thread monkey_ride( monkey );
	}
	deadline = getTime() + 14000;
	for ( ;; )
	{
		if ( !isDefined( balloon ) )
			break;
		if ( level.gameEnded || !level.zarena_wave_active || level.zarena_current_wave != wave || getTime() >= deadline )
			break;
		if ( isDefined( balloon.zarena_popped ) )
		{
			pos = balloon.origin;
			balloon delete();
			if ( isDefined( monkey ) )
				level thread monkey_drop( monkey );
			if ( level.zarena_cutlass_balloon_fx > 0 )
				playFX( level.zarena_cutlass_balloon_fx, pos );
			/* THE BALLOON ALWAYS CARRIES THE CUTLASS. This used to roll
			 * randomInt(2): half the pops handed out a molotov instead, which is
			 * the "捡了海盗刀没效果" report. Retail's monkey drop is the cutlass. */
			level thread drop_cutlass( pos, wave, false );
			return;
		}
		wait 0.05;
	}
	balloon delete();
	monkey_remove( monkey );
}

/* Straight-line flight for the balloon. Same 14 s, same endpoints, same
 * constant speed as the stock moveTo the line it replaces was written for. */
monkey_balloon_glide( balloon, end, seconds )
{
	start = balloon.origin;
	steps = int( seconds / 0.05 );
	for ( i = 1; i <= steps; i++ )
	{
		if ( !isDefined( balloon ) )
			return;
		frac = float( i ) / float( steps );
		balloon.origin = start + ( end - start ) * frac;
		wait 0.05;
	}
}

/* The rider tracks the balloon frame by frame. A linkTo would be cheaper, but
 * the balloon is deleted on pop and a dangling parent leaves the child
 * unlinked in the snapshot (C1 "parent ent # not in snapshot").
 *
 * The prop also swings: a script_model animation is published through the
 * snapshot's 164 model-animation fields, and on this client those do not move
 * the rider's bones (measured twice: the plays are accepted server-side with
 * no "cannot play animation" refusal, yet the model renders in bind pose).
 * The authored clip is still requested in monkey_ride so the animation starts
 * the moment the client does honour it, and the script swing below keeps the
 * rider visibly alive in the meantime. */
monkey_follow( balloon, monkey )
{
	level endon( "zarena_end_game" );
	started = getTime();
	while ( isDefined( balloon ) && isDefined( monkey ) )
	{
		if ( isDefined( monkey.zarena_dropping ) )
			return;
		t = ( getTime() - started ) / 1000.0;
		bob = 6 * sin( t * 2.6 );
		sway = 9 * sin( t * 1.9 );
		monkey.origin = balloon.origin - ( 0, 0, 42 + bob );
		monkey.angles = ( sway, balloon.angles[ 1 ], sway * 0.6 );
		wait 0.05;
	}
}

/* The rider's clip cycle. The balloon clips are authored as a fall sequence
 * (fall_in -> fall_loop -> fall_out), so balloon_idle is the only riding pose
 * the tree carries. A script_model play is a one-shot: it holds the last frame
 * when the clip ends. The cycle therefore re-issues the idle and slips in the
 * two taunts, which keeps the rider visibly moving for the balloon's whole
 * 14 s flight even if the idle clip is short or a held pose. */
monkey_ride( monkey )
{
	level endon( "zarena_end_game" );
	if ( !isDefined( monkey ) )
		return;
	/* An actor runs its own animscript; scriptModelPlayAnim is script_model
	 * only and would raise on it. */
	if ( isDefined( monkey.zarena_monkey_rider ) )
		return;
	wait 0.05;
	clips = [];
	clips[ 0 ] = "zom_monkey_balloon_idle";
	clips[ 1 ] = "zom_monkey_taunt_01";
	clips[ 2 ] = "zom_monkey_balloon_idle";
	clips[ 3 ] = "zom_monkey_taunt_02";
	for ( i = 0; i < clips.size; i++ )
	{
		if ( !isDefined( monkey ) )
			return;
		if ( isDefined( monkey.zarena_dropping ) )
			return;
		codolprintln( "CoDOL zarena monkey: play " + clips[ i ] );
		monkey scriptModelPlayAnim( clips[ i ] );
		wait 4.5;
	}
}

/* THE BALLOON BURST. The rider leaves the harness and falls. The authored exit
 * is the fall_in -> fall_loop -> fall_out triple under the tree's "scripted"
 * node, so the drop walks that order while the prop sinks to the first surface
 * under it; a bare delete here skipped the only exit the monkey has and dropped
 * it out of the sky in a frozen pose. */
monkey_drop( monkey )
{
	level endon( "zarena_end_game" );
	if ( !isDefined( monkey ) )
		return;
	codolprintln( "CoDOL zarena monkey: drop" );
	monkey.zarena_dropping = true;
	actor = isDefined( monkey.zarena_monkey_rider );
	if ( !actor )
		monkey scriptModelPlayAnim( "zom_monkey_balloon_fall_in" );
	ground = bulletTrace( monkey.origin + ( 0, 0, 8 ), monkey.origin - ( 0, 0, 1024 ), false, monkey );
	floor_z = undefined;
	if ( isDefined( ground ) && ground[ "fraction" ] < 1 )
		floor_z = ground[ "position" ][ 2 ];
	for ( i = 0; i < 40; i++ )
	{
		wait 0.05;
		if ( !isDefined( monkey ) )
			return;
		if ( i == 4 && !actor )
			monkey scriptModelPlayAnim( "zom_monkey_balloon_fall_loop" );
		next = monkey.origin - ( 0, 0, 16 );
		if ( isDefined( floor_z ) && next[ 2 ] <= floor_z + 8 )
			break;
		monkey.origin = next;
	}
	if ( isDefined( monkey ) && !actor )
		monkey scriptModelPlayAnim( "zom_monkey_balloon_fall_out" );
	wait 0.6;
	monkey_remove( monkey );
}

record_pop()
{
	for ( ;; )
	{
		self waittill( "damage", amount, attacker );
		if ( amount > 0 && isDefined( attacker ) && isPlayer( attacker ) && isAlive( attacker ) && !attacker.laststand )
		{
			self.zarena_popped = true;
			return;
		}
	}
}

drop_cutlass( origin, wave, fire_reward )
{
	trace = bulletTrace( origin, origin - ( 0, 0, 1024 ), false, undefined );
	if ( !isDefined( trace ) || trace[ "fraction" ] >= 1 || trace[ "normal" ][ 2 ] < 0.5 )
		return;
	pos = trace[ "position" ] + ( 0, 0, 20 );
	drop = spawn( "script_model", pos );
	if ( !isDefined( drop ) )
		return;
	drop setModel( "zombie_arena_powerup_superaxe" );
	drop notSolid();
	deadline = getTime() + 30000;
	while ( !level.gameEnded && level.zarena_wave_active && level.zarena_current_wave == wave && getTime() < deadline )
	{
		players = getPlayers();
		for ( i = 0; i < players.size; i++ )
		{
			player = players[ i ];
			if ( !maps\mp\gametypes\_zarena_team_skills::usable( player ) || distanceSquared( player.origin, pos ) > 64 * 64 )
				continue;
			granted = false;
			if ( fire_reward )
				granted = player maps\mp\gametypes\_zarena_events::give_fire_reward();
			if ( !granted )
				granted = player give_cutlass();
			if ( granted )
			{
				drop delete();
				return;
			}
		}
		wait 0.05;
	}
	drop delete();
}

give_cutlass()
{
	weapon = "supercutlass_mp";
	if ( isDefined( self.zarena_cutlass_until ) || self hasWeapon( weapon ) )
		return false;
	before = self getCurrentWeapon();
	self giveWeapon( weapon );
	if ( !self hasWeapon( weapon ) )
	{
		codolprintln( "CoDOL zarena cutlass: giveWeapon refused " + weapon + " for " + self getEntityNumber() );
		return false;
	}
	self.zarena_cutlass_before = before;
	self.zarena_cutlass_until = getTime() + 30000;
	self switchToWeapon( weapon );
	self thread cutlass_timer( self.zarena_cutlass_until );
	self showHudSplash( "za_pwup_cutlass", 0 );
	maps\mp\gametypes\_zarena_announcer::pickup_line( "cutlass" );
	codolprintln( "CoDOL zarena cutlass: granted to " + self getEntityNumber() );
	return true;
}

cutlass_timer( deadline )
{
	self endon( "disconnect" );
	while ( !level.gameEnded && getTime() < deadline )
	{
		if ( !isDefined( self.zarena_cutlass_until ) || self.zarena_cutlass_until != deadline )
			return;
		wait 0.1;
	}
	if ( isDefined( self.zarena_cutlass_until ) && self.zarena_cutlass_until == deadline )
		self remove_cutlass( true );
}

remove_cutlass( restore )
{
	if ( !isDefined( self.zarena_cutlass_until ) )
		return;
	self.zarena_cutlass_until = undefined;
	before = self.zarena_cutlass_before;
	self.zarena_cutlass_before = undefined;
	weapon = "supercutlass_mp";
	selected = self getCurrentWeapon() == weapon;
	if ( self hasWeapon( weapon ) )
		self takeWeapon( weapon );
	if ( !restore || !selected )
		return;
	if ( isDefined( before ) && before != "none" && self hasWeapon( before ) )
		self switchToWeapon( before );
	else
	{
		primaries = self getWeaponsListPrimaries();
		if ( primaries.size > 0 )
			self switchToWeapon( primaries[ 0 ] );
	}
}
