// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	// Backpacks can carry the multiplayer weapon variants in Zombies.
	level.zm_betty_equipment = [];
	weapons = strTok( "bouncingbetty_mp bouncingbetty_mooncake_mp bouncingbetty_pink_mp bouncingbetty_silver_mp claymore_mp", " " );
	foreach ( weapon in weapons )
	{
		if ( !codol_isWeaponMounted( weapon ) )
			continue;
		precacheItem( weapon );
		if ( weapon != "claymore_mp" )
		{
			equipment = codol_getEquipmentInfo( weapon );
			if ( !isDefined( equipment ) )
				continue;
			precacheModel( equipment[ "model" ] );
			level.zm_betty_equipment[ weapon ] = equipment;
		}
		maps\mp\gametypes\_zombiemode_equipment::register_equipment( weapon, ::on_mine_thrown );
	}
	if ( level.zm_betty_equipment.size > 0 )
		maps\mp\equipment\_bouncingbetty::precacheEffects();
}

is_mine( weapon )
{
	return isDefined( weapon ) && ( weapon == "claymore_mp" || weapon == "claymore_zm" ||
		weapon == "bouncingbetty_zm" || isDefined( level.zm_betty_equipment[ weapon ] ) );
}

on_mine_thrown( player, weapon )
{
	self endon( "death" );
	self waittill( "stationary" );
	if ( !isDefined( player ) || level.gameEnded )
	{
		self delete();
		return;
	}

	equipment = level.zm_betty_equipment[ weapon ];
	betty = isDefined( equipment );
	mine = self;
	if ( betty )
	{
		mine = self maps\mp\equipment\_bouncingbetty::spawnMine( equipment[ "model" ] );
		mine.explosionRadius = equipment[ "radius" ];
		mine.explosionInnerDamage = equipment[ "innerDamage" ];
		mine.explosionOuterDamage = equipment[ "outerDamage" ];
	}
	mine.weaponName = weapon;
	mine.owner = player;
	mine.health = 100000;
	mine setCanDamage( true );
	mine thread watch_shot();
	mine thread watch_mine( betty );
	if ( betty )
		self delete();
}

watch_shot()
{
	self endon( "death" );
	self endon( "zm_mine_triggered" );
	for ( ;; )
	{
		self waittill( "damage", amount, attacker, direction, point, mod );
		if ( !isDefined( attacker ) || !isPlayer( attacker ) )
			continue;
		if ( mod != "MOD_RIFLE_BULLET" && mod != "MOD_PISTOL_BULLET" && mod != "MOD_HEAD_SHOT" )
			continue;
		self.zm_mine_shooter = attacker;
		return;
	}
}

watch_mine( betty )
{
	self endon( "death" );
	armed_at = getTime();
	if ( betty )
		armed_at += 2000;

	while ( isDefined( self.owner ) && !level.gameEnded )
	{
		if ( isDefined( self.zm_mine_shooter ) )
		{
			self notify( "zm_mine_triggered" );
			self detonate_mine( betty, self.zm_mine_shooter );
			return;
		}
		if ( getTime() >= armed_at && self zombie_in_range( betty ) )
		{
			self notify( "zm_mine_triggered" );
			if ( betty )
			{
				self playSound( "mine_betty_click" );
				wait 0.3;
				self maps\mp\equipment\_bouncingbetty::jumpMine();
			}
			else
			{
				self playSound( "claymore_activated" );
				wait 0.75;
			}
			self detonate_mine( betty, self.owner );
			return;
		}
		wait 0.05;
	}
	level thread remove_mine( self );
}

zombie_in_range( betty )
{
	if ( !isDefined( level.zombies ) )
		return false;
	origin = self.origin;
	forward = anglesToForward( ( 0, self.angles[ 1 ], 0 ) );
	foreach ( zombie in level.zombies )
	{
		if ( !isDefined( zombie ) || !isAlive( zombie ) )
			continue;
		offset = zombie.origin - origin;
		if ( betty )
		{
			if ( abs( offset[ 2 ] ) > 20 || lengthSquared( ( offset[ 0 ], offset[ 1 ], 0 ) ) > 100 * 100 )
				continue;
		}
		else
		{
			torso = offset + ( 0, 0, 32 );
			// Same forward cone and range as the multiplayer trip sensor.
			ahead = vectorDot( torso, forward );
			if ( lengthSquared( offset ) > 192 * 192 || ahead < 20 ||
				ahead <= cos( 70 ) * length( torso ) )
				continue;
		}
		if ( zombie damageConeTrace( origin + ( 0, 0, 4 ), self ) > 0 )
			return true;
	}
	return false;
}

detonate_mine( betty, attacker )
{
	if ( level.gameEnded || !isDefined( self.owner ) )
	{
		level thread remove_mine( self );
		return;
	}
	if ( !isDefined( attacker ) )
		attacker = self.owner;
	self setCanDamage( false );
	if ( !betty )
	{
		self detonate( attacker );
		return;
	}
	self maps\mp\equipment\_bouncingbetty::blastMine( attacker );
	wait 0.2;
	level thread remove_mine( self );
}

remove_mine( mine )
{
	// Run off the mine so its death notification cannot interrupt deletion.
	mine notify( "death" );
	mine delete();
}
