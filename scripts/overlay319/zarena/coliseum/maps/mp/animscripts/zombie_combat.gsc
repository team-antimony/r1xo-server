// za_coliseum zombie_combat animscript (island wraith/crab hooks omitted).
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zombiemode_utility;
#include maps\mp\animscripts\zombie_shared;

#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );

	for ( ;; )
	{
		self orientmode( "face enemy" );
		self animmode( "zonly_physics" );
		MeleeCombat();

		self.safeToChangeScript = true;
		self animmode( "normal" );
		wait( 0.05 );
	}
}

MeleeCombat()
{
	self endon( "killanimscript" );
	self endon( "death" );

	self resetGiveUpTime();

	for ( ;; )
	{
		if ( !can_swing_at_enemy() )
			return;

		angles = vectorToAngles( self.enemy.origin - self.origin );
		self orientmode( "face angle", angles[ 1 ] );

		self play_sound_on_ent( "zombie_attack" );

		zombie_attack = pick_zombie_melee_anim();
		if ( !isDefined( zombie_attack ) )
			return;

		self.safeToChangeScript = false;

		self setFlaggedAnimKnobAllRestart( "meleeanim", zombie_attack, %body, 1, 0.2, self.animplaybackrate );

		swing_notetracks();

		self.safeToChangeScript = true;
		self orientmode( "face enemy" );

		if ( getTime() > self.giveUpOnMeleeTime )
			return;

		if ( !CanContinueToMelee() )
			return;
	}
}

swing_notetracks()
{
	landed = false;
	for ( ;; )
	{
		self waittill( "meleeanim", note );

		if ( !isDefined( note ) )
			note = "undefined";

		if ( note == "end" || note == "finish" || note == "undefined" )
			return;

		if ( note == "fire" )
		{
			if ( !can_swing_at_enemy() )
				return;
			if ( landed )
				continue;

			landed = isDefined( self land_melee_hit() );
			if ( landed )
				self resetGiveUpTime();
			else if ( isDefined( level.melee_miss_func ) )
				self [[ level.melee_miss_func ]]();

			continue;
		}

		if ( note == "stop" )
		{
			if ( !CanContinueToMelee() )
				return;
			continue;
		}

		self HandleNoteTrack( note, "meleeanim" );
	}
}

land_melee_hit()
{
	if ( !isDefined( self.aiweapon ) || self.aiweapon == "" )
	{
		if ( !isDefined( self.melee_weapon_warned ) )
		{
			self.melee_weapon_warned = true;
			println( "CoDOL zarena coliseum: a zombie has no aiweapon; its melee notetrack cannot damage anyone" );
		}
		return undefined;
	}

	return self melee();
}

resetGiveUpTime()
{
	give_up = level.zombie_melee_give_up_time * 1000;

	if ( !isDefined( self.enemy ) )
	{
		self.giveUpOnMeleeTime = getTime() + give_up;
		return;
	}

	reach = self.meleeAttackDist * self.meleeAttackDist;

	if ( distanceSquared( self.origin, self.enemy.origin ) > reach )
		self.giveUpOnMeleeTime = getTime() + randomIntRange( 2700, 3300 );
	else
		self.giveUpOnMeleeTime = getTime() + randomIntRange( 1700, 2300 );
}

can_swing_at_enemy()
{
	return !level.gameEnded && isAlive( self ) && !is_true( self.trap_frozen ) &&
		!is_true( self.zm_smoke_suppressed ) && !is_true( self.zm_bookkeeping_death ) &&
		isDefined( self.enemy ) && isAlive( self.enemy );
}

CanContinueToMelee()
{
	if ( !can_swing_at_enemy() )
		return false;

	reach = ( self.meleeAttackDist + 24 ) * ( self.meleeAttackDist + 24 );

	return distanceSquared( self.origin, self.enemy.origin ) <= reach;
}

pick_zombie_melee_anim()
{
	if ( is_true( self.has_legs ) )
	{
		speed = self.zombie_move_speed;
		if ( !isDefined( speed ) )
			speed = "walk";

		if ( isDefined( self.animname ) && isDefined( level._zombie_melee ) )
		{
			basePool = level._zombie_melee[ self.animname ];
			speedPool = undefined;
			if ( speed == "walk" && isDefined( level._zombie_walk_melee ) )
				speedPool = level._zombie_walk_melee[ self.animname ];
			else if ( speed != "walk" && isDefined( level._zombie_run_melee ) )
				speedPool = level._zombie_run_melee[ self.animname ];
			chosen = pick_from( pick_pool( basePool, speedPool ) );
			if ( isDefined( chosen ) )
				return chosen;
		}

		// Fall back to _zombie_anims::zombie_anims_init() tables populated by zombie_init.gsc.
		group = "attack_walk";
		if ( speed != "walk" )
			group = "attack_run";
		chosen = maps\mp\gametypes\_zombie_anims::zombie_random_anim( group );
		if ( !isDefined( chosen ) )
			chosen = maps\mp\gametypes\_zombie_anims::zombie_random_anim( "attack_stand" );
		return chosen;
	}

	if ( isDefined( self.animname ) && isDefined( self.a.gib_ref ) && self.a.gib_ref == "no_legs" && isDefined( level._zombie_stumpy_melee ) )
	{
		chosen = pick_from( level._zombie_stumpy_melee[ self.animname ] );
		if ( isDefined( chosen ) )
			return chosen;
	}

	if ( isDefined( self.animname ) && isDefined( level._zombie_melee_crawl ) && isDefined( level._zombie_melee_crawl[ self.animname ] ) )
		return pick_from( level._zombie_melee_crawl[ self.animname ] );

	if ( randomInt( 2 ) == 0 )
		return %ai_zombie_attack_crawl;
	return %ai_zombie_attack_crawl_lunge;
}

pick_pool( a, b )
{
	if ( !isDefined( b ) || b.size < 1 )
		return a;
	if ( !isDefined( a ) || a.size < 1 )
		return b;

	total = a.size + b.size;
	if ( randomInt( total ) < a.size )
		return a;
	return b;
}

pick_from( pool )
{
	if ( !isDefined( pool ) || pool.size < 1 )
		return undefined;
	return pool[ randomInt( pool.size ) ];
}
