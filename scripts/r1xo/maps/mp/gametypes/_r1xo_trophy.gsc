// r1-mod: the trophy system (trophy_mp, trophydisco_mp).
//
// QA's trophy is a thrown offhand whose projectile is the folded model (mp_trophy_system_folded); the deployed model,
// its bombsquad overlay and the interception are server script, and neither QA's nor C1's script is on hand, so r1-server
// had none: a trophy landed as the folded projectile and did nothing (reported on mp_boomtown 2026-11-10). This script
// deploys it and runs it the way IW5's trophy does:
//   - when the projectile comes to rest it becomes the deployed model (mp_trophy_system / mp_trophydisco_system) facing
//     the owner's throw, with the bombsquad model for players who detect explosives, and the disco start effect
//   - it shoots down enemy grenades and rockets within r1_trophyRange (default 384) that it can see, r1_trophyCharges
//     (default 2) times
//   - it can be destroyed by enemy damage; one per player (a new one replaces the old); removed when its owner leaves
//     or changes team
// r1_trophy 0 turns all of it off (the projectile just lands, as before).

#include common_scripts\utility;
#include maps\mp\_utility;

init()
{
	level.r1TrophyRange = 384;
	level.r1TrophyHealth = 100;

	level.r1TrophyModels = [];
	level.r1TrophyModels["trophy_mp"] = "mp_trophy_system";
	level.r1TrophyModels["trophydisco_mp"] = "mp_trophydisco_system";

	foreach ( model in level.r1TrophyModels )
	{
		precacheModel( model );
		precacheModel( model + "_bombsquad" );
	}

	level.r1TrophyFx = [];
	level.r1TrophyFx["explode"] = loadFx( "code/trophy_explosion" );
	level.r1TrophyFx["disco"] = loadFx( "misc/trophydisco_start" );

	level thread onPlayerConnect();
}

isTrophy( weaponName )
{
	if ( !isDefined( weaponName ) )
		return false;
	if ( isDefined( level.r1TrophyModels ) && isDefined( level.r1TrophyModels[weaponName] ) )
		return true;
	return maps\mp\gametypes\_weapons::equipmentFamily( weaponName ) == "trophy_mp";
}

trophyModel( weaponName )
{
	if ( isDefined( level.r1TrophyModels ) && isDefined( level.r1TrophyModels[weaponName] ) )
		return level.r1TrophyModels[weaponName];
	return "mp_trophy_system";
}

trophyEnabled()
{
	return getDvar( "r1_trophy" ) != "0";
}

trophyCharges()
{
	charges = getDvarInt( "r1_trophyCharges" );
	if ( charges <= 0 )
		charges = 2;
	return charges;
}

onPlayerConnect()
{
	for ( ;; )
	{
		level waittill( "connected", player );
		player thread watchProjectiles();
		player thread removeTrophyOnLeave();
	}
}

// every thrown or fired projectile learns its owner (the engine's owner is not readable from script)
watchProjectiles()
{
	self endon( "disconnect" );
	self thread watchMissiles();
	for ( ;; )
	{
		self waittill( "grenade_fire", grenade, weaponName );
		if ( !isDefined( grenade ) )
			continue;
		grenade.r1Owner = self;
		grenade.r1Weapon = weaponName;
		if ( isTrophy( weaponName ) && trophyEnabled() )
			grenade thread deployWhenStill( self, weaponName );
	}
}

watchMissiles()
{
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill( "missile_fire", missile, weaponName );
		if ( !isDefined( missile ) )
			continue;
		missile.r1Owner = self;
		missile.r1Weapon = weaponName;
	}
}

// a team change removes the trophy; a disconnect is seen by trophyIntercept (owner undefined)
removeTrophyOnLeave()
{
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill_any( "joined_team", "joined_spectators" );
		if ( isDefined( self.r1Trophy ) )
			self.r1Trophy notify( "r1_trophy_remove" );
	}
}

// the projectile: wait until it rests (at most 5 s), then put the deployed trophy in its place
deployWhenStill( owner, weaponName )
{
	yaw = owner.angles[1];
	last = self.origin;
	still = 0;
	for ( i = 0; i < 100 && still < 3; i++ )
	{
		wait 0.05;
		if ( !isDefined( self ) )
			return;
		if ( distanceSquared( last, self.origin ) < 0.25 )
			still++;
		else
			still = 0;
		last = self.origin;
	}

	trace = bulletTrace( self.origin + ( 0, 0, 8 ), self.origin - ( 0, 0, 64 ), false, self );
	origin = self.origin;
	if ( trace["fraction"] < 1 )
		origin = trace["position"];
	self delete();

	if ( !isDefined( owner ) )
		return;

	if ( isDefined( owner.r1Trophy ) )
		owner.r1Trophy notify( "r1_trophy_remove" );

	modelName = trophyModel( weaponName );
	trophy = spawn( "script_model", origin );
	trophy.angles = ( 0, yaw, 0 );
	trophy setModel( modelName );
	trophy.owner = owner;
	trophy.team = owner.team;
	trophy.weaponName = weaponName;
	trophy.charges = trophyCharges();
	owner.r1Trophy = trophy;

	if ( weaponName == "trophydisco_mp" && isDefined( level.r1TrophyFx["disco"] ) )
		playFx( level.r1TrophyFx["disco"], origin + ( 0, 0, 8 ) );

	trophy thread maps\mp\gametypes\_weapons::createBombSquadModel( modelName + "_bombsquad", "tag_origin", owner.team, owner );
	trophy thread trophyDamage();
	trophy thread trophyIntercept();
	trophy thread trophyRemoveWaiter();
	codolPrintLn( "r1 trophy: " + owner.name + " deployed " + weaponName + " at " + origin + " (" + trophy.charges + " charges)" );
}

trophyRemoveWaiter()
{
	self endon( "death" );
	owner = self.owner;
	self waittill_any( "r1_trophy_remove", "r1_trophy_destroyed" );
	if ( isDefined( owner ) && isDefined( owner.r1Trophy ) && owner.r1Trophy == self )
		owner.r1Trophy = undefined;
	self delete();
}

trophyDestroy()
{
	if ( isDefined( level.r1TrophyFx["explode"] ) )
		playFx( level.r1TrophyFx["explode"], self.origin + ( 0, 0, 12 ) );
	self notify( "r1_trophy_destroyed" );
}

trophyDamage()
{
	self endon( "death" );
	self endon( "r1_trophy_destroyed" );
	self setCanDamage( true );
	self.health = 100000;
	damageTaken = 0;
	for ( ;; )
	{
		self waittill( "damage", amount, attacker );
		self.health = 100000;
		if ( !isDefined( attacker ) || !isPlayer( attacker ) )
			continue;
		if ( !maps\mp\gametypes\_weapons::friendlyFireCheck( self.owner, attacker ) )
			continue;
		damageTaken += amount;
		if ( damageTaken >= level.r1TrophyHealth )
		{
			self trophyDestroy();
			return;
		}
	}
}

isEnemyProjectile( proj )
{
	if ( !isDefined( proj ) || isDefined( proj.r1TrophyHit ) )
		return false;
	if ( isDefined( proj.r1Weapon ) )
	{
		if ( isTrophy( proj.r1Weapon ) || proj.r1Weapon == "c4_mp" || proj.r1Weapon == "claymore_mp" )
			return false;
	}
	if ( !isDefined( proj.r1Owner ) )
		return false;
	if ( proj.r1Owner == self.owner )
		return false;
	if ( level.teamBased && isDefined( proj.r1Owner.team ) && proj.r1Owner.team == self.team )
		return false;
	return true;
}

trophyIntercept()
{
	self endon( "death" );
	self endon( "r1_trophy_destroyed" );
	range = getDvarInt( "r1_trophyRange" );
	if ( range <= 0 )
		range = level.r1TrophyRange;
	rangeSq = range * range;
	eye = self.origin + ( 0, 0, 20 );
	wait 0.5; // unfolding
	for ( ;; )
	{
		wait 0.05;
		if ( !isDefined( self.owner ) )
		{
			self notify( "r1_trophy_remove" );
			return;
		}
		projectiles = getEntArray( "grenade", "classname" );
		rockets = getEntArray( "rocket", "classname" );
		foreach ( rocket in rockets )
			projectiles[projectiles.size] = rocket;
		if ( getDvar( "r1_trophyDebug" ) == "1" && projectiles.size )
		{
			foreach ( proj in projectiles )
				codolPrintLn( "r1 trophy debug: " + proj.classname + " " + proj getEntityNumber() + " weapon " + proj.r1Weapon + " owner " + isDefined( proj.r1Owner ) + " enemy " + isEnemyProjectile( proj ) + " dist " + int( distance( proj.origin, eye ) ) + " sight " + bulletTracePassed( eye, proj.origin, false, self ) );
		}
		foreach ( proj in projectiles )
		{
			if ( !isEnemyProjectile( proj ) )
				continue;
			if ( distanceSquared( proj.origin, eye ) > rangeSq )
				continue;
			if ( !bulletTracePassed( eye, proj.origin, false, self ) )
				continue;
			proj.r1TrophyHit = true;
			where = proj.origin;
			if ( isDefined( level.r1TrophyFx["explode"] ) )
				playFx( level.r1TrophyFx["explode"], where );
			codolPrintLn( "r1 trophy: " + self.owner.name + "'s trophy stopped " + proj.r1Weapon + " of " + proj.r1Owner.name );
			proj delete();
			self.charges--;
			if ( self.charges <= 0 )
			{
				wait 0.25;
				self trophyDestroy();
				return;
			}
			break; // one per frame
		}
	}
}
