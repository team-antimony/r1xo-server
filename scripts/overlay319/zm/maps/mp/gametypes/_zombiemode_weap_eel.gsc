// Tesla Electric Eel / Glory: PVE bullet hits can arc to nearby zombies.
// The retail description specifies a chance to chain between several enemies,
// but the mounted data does not expose its original chance or damage tuning.
// Keep the ZM tuning here until a measured retail value is available.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zombiemode_utility;

init()
{
	if ( !isDefined( level._effect ) )
		level._effect = [];
	precacheModel( "tag_origin" );
	level._effect[ "zm_eel_bolt" ] = loadfx( "maps/zombie/fx_zombie_tesla_bolt_secondary" );
}

has_pve_chain_trait( base )
{
	if ( !isDefined( level.codolPveChainTraits ) )
		level.codolPveChainTraits = [];
	if ( isDefined( level.codolPveChainTraits[ base ] ) )
		return level.codolPveChainTraits[ base ];
	matched = ( base == "famasss_mp" || base == "famassscny_mp" ||
	            base == "acrrekcol_mp" || base == "veprrekcol_mp" || base == "warhammer_mp" );
	if ( !matched )
	{
		for ( column = 58; column <= 66; column++ )
		{
			if ( tableLookup( "mp/coweapitemswea.csv", 0, base, column ) == "special_pvechain" )
			{
				matched = true;
				break;
			}
		}
	}
	level.codolPveChainTraits[ base ] = matched;
	return matched;
}

is_eel_bullet( attacker, weapon, mod )
{
	if ( !isDefined( attacker ) || !isPlayer( attacker ) ||
	     !isDefined( weapon ) || weapon == "none" )
		return false;
	base = codol_getWeaponBaseName( weapon );
	if ( !has_pve_chain_trait( base ) )
		return false;
	if ( mod == "MOD_RIFLE_BULLET" || mod == "MOD_PISTOL_BULLET" || mod == "MOD_HEAD_SHOT" )
		return true;
	if ( mod == "MOD_MELEE" && weaponType( weapon ) == "melee" )
		return true;
	return false;
}

// Called after the primary hit has been committed. The secondary MOD cannot
// re-enter this path, while the original weapon still attributes the damage.
try_chain( attacker, weapon, amount, origin, source_number )
{
	if ( !isDefined( attacker ) || !isPlayer( attacker ) ||
	     !isAlive( attacker ) || is_true( level.gameEnded ) ||
	     amount <= 0 || !isDefined( level.zombies ) )
		return;
	if ( randomInt( 100 ) >= 20 )
		return;

	damage = int( amount * 0.5 );
	if ( damage < 1 )
		damage = 1;
	if ( damage > 250 )
		damage = 250;

	used = [];
	used[ 0 ] = source_number;
	from = origin;
	for ( hop = 0; hop < 3; hop++ )
	{
		target = nearest_target( from, used );
		if ( !isDefined( target ) )
			break;
		used[ used.size ] = target getEntityNumber();
		to = target.origin + ( 0, 0, 40 );
		level thread arc_fx( from, to );
		maps\mp\gametypes\_zombiemode_weap_tesla::tesla_refresh_shock_fx( target, 3480 );
		target doDamage( damage, from, attacker, attacker, 0,
			"MOD_PROJECTILE", 0, weapon );
		from = to;
	}
}

nearest_target( origin, used )
{
	best = undefined;
	best_distance = 240 * 240;
	for ( i = 0; i < level.zombies.size; i++ )
	{
		candidate = level.zombies[ i ];
		if ( !isDefined( candidate ) || !isAlive( candidate ) )
			continue;
		number = candidate getEntityNumber();
		already_used = false;
		for ( j = 0; j < used.size; j++ )
		{
			if ( used[ j ] == number )
			{
				already_used = true;
				break;
			}
		}
		if ( already_used )
			continue;
		position = candidate.origin + ( 0, 0, 40 );
		distance = distanceSquared( origin, position );
		if ( distance > best_distance ||
		     !bulletTracePassed( origin, position, false, undefined ) )
			continue;
		best = candidate;
		best_distance = distance;
	}
	return best;
}

// The ZM Tesla bolt loops indefinitely. Give its carrier an explicit stop
// event, one network frame, and only then delete it.
arc_fx( from, to )
{
	if ( distanceSquared( from, to ) < 16 * 16 )
		return;
	carrier = spawn( "script_model", from );
	carrier setModel( "tag_origin" );
	playFxOnTag( level._effect[ "zm_eel_bolt" ], carrier, "tag_origin" );
	carrier moveTo( to, 0.2 );
	wait( 0.2 );
	stopFxOnTag( level._effect[ "zm_eel_bolt" ], carrier, "tag_origin" );
	wait_network_frame();
	carrier delete();
}
