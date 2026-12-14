// Tactical Proximity Traps: Concussion Betty (concussion_betty_mp) & Flash Trap (flash_trap_mp).
// Re-engineered from IW5 _bouncingbetty.gsc and BO2 _proximity_grenade.gsc for CoDOL 3.19.
#include maps\mp\_utility;
#include common_scripts\utility;

init()
{
	if ( isDefined( level.tacticalTraps ) )
		return;
	level.tacticalTraps = [];

	level.concussionBettyModel = pickMountedModel( "projectile_concussion_betty_grenade projectile_bouncing_betty_grenade weapon_jammer com_plasticcase_friendly" );
	level.flashTrapModel = pickMountedModel( "weapon_flash_trap weapon_jammer projectile_bouncing_betty_grenade com_plasticcase_friendly" );
	precacheModel( level.concussionBettyModel );
	precacheModel( level.flashTrapModel );
	level.flashTrapLaserFx = loadFx( "misc/claymore_laser" );

	setDvarIfUninitialized( "scr_tacticalTrapRadius", 256 );
	level thread onConnect();
}

pickMountedModel( list )
{
	models = strTok( list, " " );
	for ( i = 0; i < models.size; i++ )
	{
		if ( codol_isModelMounted( models[i] ) )
			return models[i];
	}
	return "com_plasticcase_friendly";
}

onConnect()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		level waittill( "connected", player );
		player.tacticalTraps = [];
		player thread monitorUse();
	}
}

monitorUse()
{
	self notify( "codol_trap_monitor" );
	self endon( "codol_trap_monitor" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	for ( ;; )
	{
		self waittill( "grenade_fire", missile, weapon );
		if ( !isDefined( missile ) || !isDefined( weapon ) )
			continue;
		family = maps\mp\gametypes\_weapons::equipmentFamily( weapon );
		if ( family == "concussion_betty_mp" )
			missile thread deployTrap( self, weapon, "concussion" );
		else if ( family == "flash_trap_mp" )
			missile thread deployTrap( self, weapon, "flash" );
	}
}

deployTrap( owner, weapon, kind )
{
	self endon( "death" );
	level endon( "game_ended" );
	self waittill( "stationary" );
	if ( !isDefined( owner ) )
	{
		self delete();
		return;
	}

	trace = bulletTrace( self.origin + ( 0, 0, 6 ), self.origin - ( 0, 0, 48 ), false, self );
	origin = self.origin;
	if ( trace["fraction"] < 1.0 )
		origin = trace["position"];

	trap = spawn( "script_model", origin );
	if ( isDefined( self.angles ) )
		trap.angles = self.angles;
	else
		trap.angles = ( 0, owner.angles[1], 0 );
	if ( kind == "concussion" )
		trap setModel( level.concussionBettyModel );
	else
		trap setModel( level.flashTrapModel );

	trap.owner = owner;
	trap.team = owner.pers["team"];
	trap.weaponName = weapon;
	trap.trapKind = kind;
	trap.health = 999999;
	trap.maxhealth = 60;
	trap.damageTaken = 0;
	trap setCanDamage( 1 );

	cleanOwnerTraps( owner );
	limit = max( getIntProperty( "scr_maxPerPlayerExplosives", 2 ), 1 );
	if ( owner.tacticalTraps.size >= limit )
		destroyTrap( owner.tacticalTraps[0] );
	owner.tacticalTraps[owner.tacticalTraps.size] = trap;
	level.tacticalTraps[level.tacticalTraps.size] = trap;

	trap.pickup = spawn( "script_origin", origin + ( 0, 0, 22 ) );
	if ( kind == "flash" && isDefined( level.flashTrapLaserFx ) )
		trap thread trapPlayLaser();
	trap thread trapPickupLoop();
	trap thread trapDamageLoop();
	trap thread trapProximityLoop();
	owner thread trapWatchOwner( trap );
	level thread trapWatchEnd( trap );
	self delete();
}

trapPlayLaser()
{
	self endon( "death" );
	self endon( "trap_destroyed" );
	self endon( "trap_triggered" );
	level endon( "game_ended" );
	wait 0.05;
	if ( isDefined( self ) && isDefined( level.flashTrapLaserFx ) )
		playFXOnTag( level.flashTrapLaserFx, self, "tag_fx" );
}

trapProximityLoop()
{
	self endon( "death" );
	self endon( "trap_destroyed" );
	level endon( "game_ended" );

	wait 2.0;
	self.sensor = spawn( "trigger_radius", self.origin, 0, 100, 32 );
	for ( ;; )
	{
		self.sensor waittill( "trigger", player );
		if ( !isPlayer( player ) || !isAlive( player ) )
			continue;
		if ( player == self.owner )
			continue;
		if ( !maps\mp\gametypes\_weapons::friendlyFireCheck( self.owner, player, 0 ) )
			continue;
		if ( lengthSquared( player getVelocity() ) < 10 )
			continue;
		break;
	}

	self maps\mp\equipment\_pickup::close();
	self notify( "trap_triggered" );
	self playSound( "mine_betty_click" );

	if ( player HasAbilityModifier( "modDelayTriggeredExplosive" ) )
		wait 3.0;
	else
		wait 0.3;

	if ( self.trapKind == "concussion" )
	{
		self moveTo( self.origin + ( 0, 0, 48 ), 0.45, 0, 0.4 );
		wait 0.45;
	}

	self detonateTrap( self.owner );
}

detonateTrap( attacker )
{
	if ( !isDefined( self ) )
		return;

	radius = getDvarInt( "scr_tacticalTrapRadius" );
	if ( radius <= 0 )
		radius = 256;
	radiusSq = radius * radius;

	self playSound( "grenade_explode_metal" );

	foreach ( player in level.players )
	{
		if ( !isDefined( player ) || !isAlive( player ) )
			continue;
		if ( level.teamBased && player != self.owner && player.pers["team"] == self.team )
			continue;
		if ( distanceSquared( self.origin, player.origin ) > radiusSq )
			continue;
		if ( !sightTracePassed( self.origin + ( 0, 0, 16 ), player.origin + ( 0, 0, 40 ), false, player ) )
			continue;

		if ( self.trapKind == "concussion" )
		{
			player shellshock( "concussion_grenade_mp", 3.5 );
			player doDamage( 15, self.origin, attacker, self, 0, "MOD_EXPLOSIVE", 0, self.weaponName );
		}
		else
		{
			player maps\mp\_flashgrenades::applyFlash( 3.0, 1.0 );
			player doDamage( 10, self.origin, attacker, self, 0, "MOD_EXPLOSIVE", 0, self.weaponName );
		}

		if ( isDefined( attacker ) && isPlayer( attacker ) && attacker != player )
			attacker maps\mp\gametypes\_damagefeedback::updateDamageFeedback( "standard" );
	}

	destroyTrap( self );
}

trapDamageLoop()
{
	self endon( "death" );
	self endon( "trap_triggered" );
	for ( ;; )
	{
		self waittill( "damage", amount, attacker, direction, point, mod, model, tag, part, flags, weapon );
		if ( isDefined( attacker ) && !maps\mp\gametypes\_weapons::friendlyFireCheck( self.owner, attacker ) )
			continue;
		self.damageTaken += amount;
		if ( self.damageTaken >= self.maxhealth )
		{
			self notify( "trap_destroyed" );
			destroyTrap( self );
			return;
		}
	}
}

trapPickupLoop()
{
	hint = &"PLATFORM_PICKUPNEWWEAPON";
	if ( isDefined( self.trapKind ) && self.trapKind == "concussion" )
		hint = &"WEAPON_BOUNCING_BETTY_PICKUP";
	pickedUp = self maps\mp\equipment\_pickup::waitForPickup( self.pickup, self.owner, self.weaponName, hint );
	if ( isDefined( pickedUp ) && pickedUp )
		destroyTrap( self );
}

trapWatchOwner( trap )
{
	trap endon( "death" );
	self waittill_any( "disconnect", "joined_team", "joined_spectators" );
	destroyTrap( trap );
}

trapWatchEnd( trap )
{
	trap endon( "death" );
	level waittill( "game_ended" );
	destroyTrap( trap );
}

cleanOwnerTraps( owner )
{
	clean = [];
	foreach ( t in owner.tacticalTraps )
	{
		if ( isDefined( t ) )
			clean[clean.size] = t;
	}
	owner.tacticalTraps = clean;
}

destroyTrap( trap )
{
	if ( !isDefined( trap ) || isDefined( trap.r1Destroying ) )
		return;
	trap.r1Destroying = true;
	trap maps\mp\equipment\_pickup::close();
	level thread destroyTrapDetached( trap );
}

destroyTrapDetached( trap )
{
	if ( !isDefined( trap ) )
		return;
	trap notify( "death" );
	if ( isDefined( trap.sensor ) )
		trap.sensor delete();
	if ( isDefined( trap.pickup ) )
		trap.pickup delete();
	owner = trap.owner;
	trap delete();
	if ( isDefined( owner ) )
		cleanOwnerTraps( owner );

	remaining = [];
	foreach ( item in level.tacticalTraps )
	{
		if ( isDefined( item ) )
			remaining[remaining.size] = item;
	}
	level.tacticalTraps = remaining;
}
