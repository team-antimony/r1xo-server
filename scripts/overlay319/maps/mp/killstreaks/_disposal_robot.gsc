// Disposal Robot (3.19 catalogue row 33 "disposal_robot", weapon rcdisposalrobot_mp, icon specialty_remote_tank).
// State machine derived from IW6 _remotetank.gsc / BO2 _ai_tank.gsc (placement validation, health/damage/EMP,
// autonomous patrol, target acquisition, detonation on destruction/timeout), spawning a native 3.19
// disposal_robot_mp ET_VEHICLE (with script_model fallback if vehicle spawn is unavailable).
#include common_scripts\utility;
#include maps\mp\_utility;

init()
{
	setDvarIfUninitialized( "scr_disposalRobotSeconds", 45 );
	setDvarIfUninitialized( "scr_disposalRobotHealth", 600 );

	level.disposalRobotModel = "com_plasticcase_friendly";
	modelCandidates = strTok( "t5_veh_rcbomb_allies sentry_minigun com_plasticcase_friendly", " " );
	for ( i = 0; i < modelCandidates.size; i++ )
	{
		if ( codol_isModelMounted( modelCandidates[i] ) )
		{
			level.disposalRobotModel = modelCandidates[i];
			break;
		}
	}
	precacheModel( level.disposalRobotModel );
	level.killstreakFuncs["disposal_robot"] = ::tryUseDisposalRobot;
}

tryUseDisposalRobot( lifeId )
{
	if ( !isAlive( self ) || !self isOnGround() || level.gameEnded )
		return false;

	forward = anglesToForward( ( 0, self.angles[1], 0 ) );
	target = self.origin + forward * 50;
	path = bulletTrace( self.origin + ( 0, 0, 24 ), target + ( 0, 0, 24 ), false, self );
	if ( path["fraction"] < 1 )
	{
		self iPrintLnBold( "Cannot place Disposal Robot here" );
		return false;
	}

	ground = bulletTrace( target + ( 0, 0, 40 ), target - ( 0, 0, 80 ), false, self );
	if ( ground["fraction"] >= 1 || ground["normal"][2] < 0.7 )
	{
		self iPrintLnBold( "Cannot place Disposal Robot here" );
		return false;
	}

	if ( isDefined( self.r1DisposalRobot ) )
		self.r1DisposalRobot disposalRobotDestroy( undefined );

	spawnPos = ground["position"] + ( 0, 0, 4 );
	spawnAngles = ( 0, self.angles[1], 0 );
	// Patrol drives the robot via moveTo/rotateTo; spawning directly as a
	// script_model avoids G_SpawnVehicle falling back to an unprecached
	// "defaultvehicle" when disposal_robot_mp has no mounted vehicle def.
	robot = spawn( "script_model", spawnPos );
	robot setModel( level.disposalRobotModel );
	robot.angles = spawnAngles;
	robot.owner = self;
	robot.team = self.pers["team"];
	robot.lifeId = lifeId;
	robot.health = 99999;
	robot.maxHealth = getDvarInt( "scr_disposalRobotHealth" );
	if ( robot.maxHealth <= 0 )
		robot.maxHealth = 600;
	robot.damageTaken = 0;
	robot.r1Destroyed = false;
	robot setCanDamage( true );
	self.r1DisposalRobot = robot;

	robot thread disposalRobotDamage();
	robot thread disposalRobotPatrol();
	robot thread disposalRobotLifetime( getDvarInt( "scr_disposalRobotSeconds" ) );
	robot thread disposalRobotGameEnd();
	self thread disposalRobotWatchOwner( robot );
	return true;
}

disposalRobotDamage()
{
	self endon( "death" );
	level endon( "game_ended" );

	for ( ;; )
	{
		self waittill( "damage", damage, attacker, direction, point, type, modelName, tagName, partName, iDFlags, weapon );
		if ( !isDefined( self ) || self.r1Destroyed )
			return;
		if ( isDefined( attacker ) && isPlayer( attacker ) )
		{
			if ( level.teamBased && attacker != self.owner && attacker.pers["team"] == self.team )
				continue;
			attacker maps\mp\gametypes\_damagefeedback::updateDamageFeedback( "standard" );
		}
		if ( isDefined( weapon ) && isSubStr( weapon, "emp" ) )
			damage = self.maxHealth;
		self.damageTaken += damage;
		if ( self.damageTaken >= self.maxHealth )
		{
			self disposalRobotDestroy( attacker );
			return;
		}
	}
}

disposalRobotPatrol()
{
	self endon( "death" );
	level endon( "game_ended" );

	for ( ;; )
	{
		wait 0.35;
		if ( !isDefined( self ) || self.r1Destroyed || !isDefined( self.owner ) )
			return;

		bestTarget = undefined;
		bestDistSq = 900 * 900;
		foreach ( player in level.players )
		{
			if ( !isReallyAlive( player ) || player.sessionstate != "playing" || player == self.owner )
				continue;
			if ( level.teamBased && player.pers["team"] == self.team )
				continue;
			if ( player HasAbilityModifier( "modNoHelicopter" ) || player _hasPerk( "specialty_coldblooded" ) || player _hasPerk( "specialty_nottargetedbyairsupport" ) )
				continue;
			dSq = distanceSquared( self.origin, player.origin );
			if ( dSq < bestDistSq )
			{
				if ( sightTracePassed( self.origin + ( 0, 0, 24 ), player.origin + ( 0, 0, 36 ), false, self ) )
				{
					bestDistSq = dSq;
					bestTarget = player;
				}
			}
		}

		if ( !isDefined( bestTarget ) )
			continue;

		dir = bestTarget.origin - self.origin;
		flatDir = ( dir[0], dir[1], 0 );
		if ( lengthSquared( flatDir ) > 1 )
		{
			yaw = vectorToAngles( flatDir )[1];
			self rotateTo( ( 0, yaw, 0 ), 0.25 );
		}

		// Move toward target along ground; detonate if within 96 units
		if ( bestDistSq <= 96 * 96 )
		{
			self disposalRobotDestroy( self.owner );
			return;
		}

		stepDir = vectorNormalize( flatDir );
		nextPos = self.origin + stepDir * 48;
		stepTrace = bulletTrace( self.origin + ( 0, 0, 24 ), nextPos + ( 0, 0, 24 ), false, self );
		if ( stepTrace["fraction"] >= 0.9 )
		{
			gTrace = bulletTrace( nextPos + ( 0, 0, 32 ), nextPos - ( 0, 0, 64 ), false, self );
			if ( gTrace["fraction"] < 1 && gTrace["normal"][2] >= 0.65 )
				self moveTo( gTrace["position"] + ( 0, 0, 4 ), 0.35 );
		}
	}
}

disposalRobotLifetime( seconds )
{
	self endon( "death" );
	level endon( "game_ended" );
	if ( seconds <= 0 )
		seconds = 45;
	wait seconds;
	self disposalRobotDestroy( self.owner );
}

disposalRobotGameEnd()
{
	self endon( "death" );
	level waittill( "game_ended" );
	self disposalRobotDestroy( undefined );
}

disposalRobotWatchOwner( robot )
{
	robot endon( "death" );
	self waittill_any( "disconnect", "joined_team", "joined_spectators" );
	if ( isDefined( robot ) )
		robot disposalRobotDestroy( undefined );
}

disposalRobotDestroy( attacker )
{
	if ( !isDefined( self ) || self.r1Destroyed )
		return;
	self.r1Destroyed = true;

	pos = self.origin;
	owner = self.owner;
	if ( isDefined( owner ) && isDefined( owner.r1DisposalRobot ) && owner.r1DisposalRobot == self )
		owner.r1DisposalRobot = undefined;

	if ( isDefined( attacker ) && isPlayer( attacker ) )
	{
		if ( !isDefined( owner ) || attacker != owner )
		{
			attacker thread maps\mp\gametypes\_rank::giveRankXP( "kill", 100 );
			attacker notify( "destroyed_killstreak" );
		}
		damageWeapon = "frag_grenade_mp";
		if ( codol_isWeaponMounted( "rcdisposalrobot_mp" ) )
			damageWeapon = "rcdisposalrobot_mp";
		playSoundAtPosition( "exp_suitcase_bomb_main", pos );
		if ( isDefined( level.c4Death ) )
			playFX( level.c4Death, pos );
		earthquake( 0.4, 0.5, pos, 512 );
		self radiusDamage( pos + ( 0, 0, 16 ), 220, 180, 40, attacker, "MOD_EXPLOSIVE", damageWeapon );
	}
	self delete();
}
