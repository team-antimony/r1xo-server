// Zarena zombie animation tables.
//
// The zm animscripts that the native actor path binds for every
// actor_enemy_zombie_zm spawn (maps/mp/animscripts/zombie_move, zombie_stop,
// zombie_combat, zombie_death) read their clips out of
// level.scr_anim[ "zombie" ] and the level._zombie_* pools. Those tables are
// built by _zombiemode::init_standard_zombie_anims in a zm match; a zarena
// match never runs that init, so the tables were empty and every zombie held
// its init pose forever (MEASURED, worker log 4c4954eb: 830+ actor physics
// samples read "anim none (tree ... has no infos) moved 0/s").
//
// The clip assignments below are the zm table verbatim (zm
// maps/mp/gametypes/_zombiemode.gsc init_standard_zombie_anims), NOT
// re-derived: the same %anim names, the same pools, the same keys. Only the
// traverse/tesla/ground-rise groups are left out, because nothing in the
// zarena path consumes them.
//
// This module also owns the per-actor run-cycle pick. zm does it in
// _zombiemode_spawner::set_zombie_run_cycle, which needs the round's
// zombie_move_speed dial and the zm spawner's own level state; the arena
// picks a bucket per wave instead, so the helper here is a straight copy of
// the assignment tail (set_run_anim + the deathanim pick) without the dial.

// Every %anim reference in this file resolves against the generic_human tree,
// the same declaration the zm sources these tables from carry
// (_zombiemode.gsc:54, _zombiemode_spawner.gsc:57). Without it the compiler
// refuses the %tokens.
#using_animtree ("generic_human");

/* --------------------------------------------------------------- tables */

init()
{
	init_standard_zombie_anims();

	// Zombie combat reads the melee pools by self.animname; every zarena
	// zombie carries the plain "zombie" animname (see spawn_enemy).
	// Nothing here touches the crawl pools: zarena zombies always spawn with
	// legs, and set_zombie_run_cycle walks the has_legs branch only.
}

init_standard_zombie_anims()
{
	level.scr_anim = [];
	level.scr_anim[ "zombie" ] = [];

	// Deaths.  T5 :1059.
	level.scr_anim[ "zombie" ][ "death1" ] = %ai_zombie_death_v1;
	level.scr_anim[ "zombie" ][ "death2" ] = %ai_zombie_death_v2;
	level.scr_anim[ "zombie" ][ "death3" ] = %ai_zombie_crawl_death_v1;
	level.scr_anim[ "zombie" ][ "death4" ] = %ai_zombie_crawl_death_v2;

	// Walk cycles.  T5 :1066.
	level.scr_anim[ "zombie" ][ "walk1" ] = %ai_zombie_walk_v2_t5;
	level.scr_anim[ "zombie" ][ "walk2" ] = %ai_zombie_walk_v2;
	level.scr_anim[ "zombie" ][ "walk3" ] = %ai_zombie_walk_v3;
	level.scr_anim[ "zombie" ][ "walk4" ] = %ai_zombie_walk_v4;
	level.scr_anim[ "zombie" ][ "walk5" ] = %ai_zombie_walk_v6;
	level.scr_anim[ "zombie" ][ "walk6" ] = %ai_zombie_walk_v7;
	level.scr_anim[ "zombie" ][ "walk7" ] = %ai_zombie_walk_v9;
	level.scr_anim[ "zombie" ][ "walk8" ] = %ai_zombie_walk_v9;

	// Run cycles.  T5 :1075; run5 is T5's %ai_zombie_run_v4, replaced by
	// %ai_zombie_run_v1 which the CoDOL zone set actually mounts.
	level.scr_anim[ "zombie" ][ "run1" ] = %ai_zombie_walk_fast_v1;
	level.scr_anim[ "zombie" ][ "run2" ] = %ai_zombie_walk_fast_v2;
	level.scr_anim[ "zombie" ][ "run3" ] = %ai_zombie_walk_fast_v3;
	level.scr_anim[ "zombie" ][ "run4" ] = %ai_zombie_run_v2;
	level.scr_anim[ "zombie" ][ "run5" ] = %ai_zombie_run_v1;
	level.scr_anim[ "zombie" ][ "run6" ] = %ai_zombie_run_v3;
	level.scr_anim[ "zombie" ][ "run7" ] = %ai_zombie_walk_v2_t5;

	// Sprint cycles.  T5 :1084, including its own two-clip repeat.
	level.scr_anim[ "zombie" ][ "sprint1" ] = %ai_zombie_sprint_v1;
	level.scr_anim[ "zombie" ][ "sprint2" ] = %ai_zombie_sprint_v2;
	level.scr_anim[ "zombie" ][ "sprint3" ] = %ai_zombie_sprint_v1;
	level.scr_anim[ "zombie" ][ "sprint4" ] = %ai_zombie_sprint_v2;

	// Crawl cycles.  T5 :1093.  Kept for table parity; has_legs is always
	// true in the arena so nothing reads them.
	level.scr_anim[ "zombie" ][ "crawl1" ] = %ai_zombie_crawl;
	level.scr_anim[ "zombie" ][ "crawl2" ] = %ai_zombie_crawl_v1;
	level.scr_anim[ "zombie" ][ "crawl3" ] = %ai_zombie_crawl_v2;
	level.scr_anim[ "zombie" ][ "crawl4" ] = %ai_zombie_crawl_v3;
	level.scr_anim[ "zombie" ][ "crawl5" ] = %ai_zombie_crawl_v4;
	level.scr_anim[ "zombie" ][ "crawl6" ] = %ai_zombie_crawl_v5;

	// Idles.  zombie_stop plays these between goals.
	level.scr_anim[ "zombie" ][ "idle" ] = %ai_zombie_idle_v1;
	level.scr_anim[ "zombie" ][ "idle_crawl" ] = %ai_zombie_idle_crawl;

	// Melee.  T5 :1117; zombie_combat picks from the pool matching the
	// actor's current movement bucket.
	level._zombie_melee = [];
	level._zombie_melee[ "zombie" ] = [];
	level._zombie_melee[ "zombie" ][ 0 ] = %ai_zombie_attack_v2;
	level._zombie_melee[ "zombie" ][ 1 ] = %ai_zombie_attack_v4;
	level._zombie_melee[ "zombie" ][ 2 ] = %ai_zombie_attack_v6;
	level._zombie_melee[ "zombie" ][ 3 ] = %ai_zombie_attack_v1;
	level._zombie_melee[ "zombie" ][ 4 ] = %ai_zombie_attack_forward_v1;
	level._zombie_melee[ "zombie" ][ 5 ] = %ai_zombie_attack_forward_v2;

	level._zombie_run_melee = [];
	level._zombie_run_melee[ "zombie" ] = [];
	level._zombie_run_melee[ "zombie" ][ 0 ] = %ai_zombie_run_attack_v1;
	level._zombie_run_melee[ "zombie" ][ 1 ] = %ai_zombie_run_attack_v2;
	level._zombie_run_melee[ "zombie" ][ 2 ] = %ai_zombie_run_attack_v3;

	level._zombie_walk_melee = [];
	level._zombie_walk_melee[ "zombie" ] = [];
	level._zombie_walk_melee[ "zombie" ][ 0 ] = %ai_zombie_walk_attack_v1;
	level._zombie_walk_melee[ "zombie" ][ 1 ] = %ai_zombie_walk_attack_v2;
	level._zombie_walk_melee[ "zombie" ][ 2 ] = %ai_zombie_walk_attack_v3;
	level._zombie_walk_melee[ "zombie" ][ 3 ] = %ai_zombie_walk_attack_v4;

	// The self.deathanim pool zombie_death plays.  T5 :1270.
	level._zombie_deaths = [];
	level._zombie_deaths[ "zombie" ] = [];
	level._zombie_deaths[ "zombie" ][ 0 ] = %ch_dazed_a_death;
	level._zombie_deaths[ "zombie" ][ 1 ] = %ch_dazed_b_death;
	level._zombie_deaths[ "zombie" ][ 2 ] = %ch_dazed_c_death;
	level._zombie_deaths[ "zombie" ][ 3 ] = %ch_dazed_d_death;

	codolprintln( "CoDOL zarena anims: zombie run/walk/melee/death tables built" );
}

/* ------------------------------------------------- per-actor run cycle */

/* The wave's bucket. The earlier build walked the first two waves, which the
   user read as "僵尸移动速度太慢" -- every wave now runs. The actor's actual
   pace is the run clip's root motion, so this is the fast cycle for all. */
zombie_speed_for_wave( wave )
{
	return "run";
}

/* Copy of _zombiemode_spawner::set_zombie_run_cycle's assignment tail,
   reduced to what the arena actually drives: an explicit bucket (no round
   dial), no crawl arm, no enrage. Must run on the ACTOR (thread it with
   `ai thread ...` from spawn_enemy) because it reads self fields and the
   animscript state block zombie_init already created. */
set_zombie_run_cycle( speed )
{
	if ( !isDefined( speed ) )
		speed = "run";
	self.zombie_move_speed = speed;

	if ( isDefined( level._zombie_deaths ) && isDefined( level._zombie_deaths[ self.animname ] ) )
	{
		deaths = level._zombie_deaths[ self.animname ];
		if ( isDefined( deaths ) && deaths.size > 0 )
			self.deathanim = deaths[ randomInt( deaths.size ) ];
	}

	// The same range calls zm's own switch uses, so the coverage of the
	// table keys matches whatever randomIntRange's bound semantics are.
	if ( speed == "walk" )
		self set_run_anim( "walk" + ( randomIntRange( 1, 8 ) ) );
	else if ( speed == "sprint" )
		self set_run_anim( "sprint" + ( randomIntRange( 1, 5 ) ) );
	else if ( speed == "inland_run" )
	{
		self.zombie_move_speed = "run";
		self set_run_anim( "run" + ( 4 + randomInt( 3 ) ) );
	}
	else
		self set_run_anim( "run" + ( randomIntRange( 1, 8 ) ) );

	self.needs_run_update = false;
}

/* T5 maps/_utility.gsc:7551 set_run_anim.  Fills both combat and non-combat
   slots so current_run_anim() always has an answer, whatever the zombie's
   enemy state is. */
set_run_anim( anime )
{
	if ( !isDefined( self.animname ) || !isDefined( level.scr_anim ) ||
	     !isDefined( level.scr_anim[ self.animname ] ) || !isDefined( self.a ) )
		return;
	animRef = level.scr_anim[ self.animname ][ anime ];
	if ( !isDefined( animRef ) )
		return;
	self.a.combatrunanim = animRef;
	self.run_combatanim = animRef;
	self.run_noncombatanim = animRef;
	self.walk_combatanim = animRef;
	self.walk_noncombatanim = animRef;
}
