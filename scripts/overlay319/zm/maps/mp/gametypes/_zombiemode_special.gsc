// Authenticated build164 resource contracts and reconstruction boundaries:
// docs/PVE-特殊敌种实现记录.md; artifacts/zm-special-enemies-20261021/research.
#include maps\mp\gametypes\_zombiemode_utility;

init()
{
	maps\mp\gametypes\_zombiemode_roarer_emp::init();
	// Presentation tuning for both heavy variants, not an original server constant.
	level.zm_heavy_model_scale = 1.3;
	level.zm_heavy_death_explosions = 0;
	// User timing: enter the hit reaction on death, then explode after two seconds.
	level.zm_heavy_death_delay = 2.0;
	// Monkey bomb damage with the blast radius doubled from 150 units.
	level.zm_heavy_death_radius = 300;
	level.zm_heavy_death_damage_max = 5000;
	level.zm_heavy_death_damage_min = 450;
	mapname = getDvar( "mapname" );
	level.zm_special_enabled = mapname == "zm_asylum_sh" || mapname == "zm_prototype_sh" ||
		mapname == "zm_sumpf_sh" || mapname == "zm_factory_sh";
	level.zm_special_spawners = [];
	level.zm_special_spawners[ "dog" ] = spawnActorSpawner( "actor_zombie_dog", ( 0, 0, 0 ) );
	level.zm_special_spawners[ "heavy" ] = spawnActorSpawner( "actor_zombie_juggernaut_melee", ( 0, 0, 0 ) );
	level.zm_special_spawners[ "heavy_armed" ] = spawnActorSpawner( "actor_zombie_juggernaut", ( 0, 0, 0 ) );
	level.zm_final_special_spawned = 0;
	level.zm_special_voice_until = [];
	level._effect[ "zm_dog_spawn" ] = loadfx( "maps/zombie/fx_zombie_dog_lightning_spawn" );
	level._effect[ "zm_dog_light" ] = loadfx( "maps/zombie/fx_zombie_machinedog_light" );
	level._effect[ "zm_dog_body" ] = loadfx( "maps/zombie/fx_zombie_dog_fire_trail" );
	level._effect[ "zm_dog_eyes" ] = loadfx( "maps/zombie/fx_zombie_dog_eyes" );
	// Same explosion effect as the current monkey bomb.
	level._effect[ "zm_heavy_death" ] = loadfx( "weapon/satchel/fx_explosion_satchel_generic" );
}

// The original fire_trail is blue electrical arcs (BGRA samples), distinct
// from the small machine lamp. The eye effect contains BOTH red/orange eyes:
// its two local-Z positions are five units apart, so mount it only once.
// All three effects loop; the actor's DObj carries them through animation.
dog_light()
{
	self endon( "zombie_delete" );
	level endon( "end_game" );
	playFxOnTag( level._effect[ "zm_dog_body" ], self, "tag_fire" );
	playFxOnTag( level._effect[ "zm_dog_light" ], self, "tag_light" );
	playFxOnTag( level._effect[ "zm_dog_eyes" ], self, "j_eyeball_le" );
	self waittill( "death" );
	stopFxOnTag( level._effect[ "zm_dog_body" ], self, "tag_fire" );
	stopFxOnTag( level._effect[ "zm_dog_light" ], self, "tag_light" );
	stopFxOnTag( level._effect[ "zm_dog_eyes" ], self, "j_eyeball_le" );
}

heavy_type( legacy_template )
{
	self.animTree = "generic_human.atr";
	self.team = "axis";
	self.type = "zombie_juggernaut_melee";
	if ( legacy_template )
		self.type = "zombie_juggernaut";
	self.health = 150;
	self.weapon = "";
	self.secondaryweapon = "";
	self.sidearm = "";
	self.grenadeWeapon = "";
	self.grenadeAmmo = 0;
	self.csvInclude = "";
	// Original red halo/artery/breath-light surfaces match the reference's
	// shoulder rings and chest/abdomen lamps (Asylum video, 34:06 onward).
	self setModel( "c_zom_juggernaut_body_red" );
	self attach( "c_zom_juggernaut_head_red", "", true );
	self.headModel = "c_zom_juggernaut_head_red";
	self setModelScale( level.zm_heavy_model_scale );
	self setEngagementMinDist( 0, 0 );
	// Both template identities now share melee-only behavior.
	self setEngagementMaxDist( 64, 128 );
}

// Run on the dead actor in parallel with score/drop accounting. The death
// animscript keeps the body alive until this delayed mechanical burst finishes.
heavy_death_explosion()
{
	if ( !isDefined( self.zm_special_kind ) ||
		( self.zm_special_kind != "heavy" && self.zm_special_kind != "heavy_armed" ) )
		return;
	if ( isAlive( self ) || is_true( self.zm_heavy_explosion_pending ) || is_true( self.zm_heavy_exploded ) ||
		is_true( self.zm_bookkeeping_death ) || is_true( self.no_powerup_drop ) )
		return;
	self.zm_heavy_explosion_pending = true;
	self endon( "zombie_delete" );
	level endon( "end_game" );
	wait( level.zm_heavy_death_delay );
	if ( is_true( self.zm_bookkeeping_death ) || is_true( self.no_powerup_drop ) )
		return;
	self.zm_heavy_exploded = true;
	level.zm_heavy_death_explosions++;
	self stopLoopSound();
	self playSound( "zmb_juggernaut_death" );
	// The reference burst rises from the fallen body's ground position.
	// Two-argument playFx uses the engine's upward axis; keep damage at +40.
	playFx( level._effect[ "zm_heavy_death" ], self.origin );
	// The dead axis actor remains the hostile source; never credit the killer
	// as owner (that would suppress damage to teammates). Native radius damage
	// preserves cover and falloff. Monkey grenade-splash attribution also
	// applies Zombies' existing player damage cap (75 while health > 75).
	codol_radiusdamage( self.origin + ( 0, 0, 40 ), level.zm_heavy_death_radius,
		level.zm_heavy_death_damage_max, level.zm_heavy_death_damage_min, self, "zombie_cymbal_monkey", "MOD_GRENADE_SPLASH" );
	self hide();
}

// Authored policy, not recovered original server constants. Specials replace
// ordinary budget entries; they never create a second, unaccounted wave.
round_kind( round, ordinal )
{
	if ( !level.zm_special_enabled )
		return "zombie";
	if ( round >= 4 && round % 4 == 0 && ordinal == 0 )
		return "heavy";
	if ( round >= 8 && round % 4 == 0 && ordinal == 1 )
		return "heavy_armed";
	if ( round >= 3 && ordinal % 5 == 2 )
		return "dog";
	return "zombie";
}

// Reconstructed extraction composition: one melee/armed pair, then hounds
// at the same five-slot interval. Keep the ordinal across charge -> open.
final_kind( ordinal )
{
	return round_kind( 8, ordinal );
}

health_for( kind, base )
{
	if ( kind == "dog" )
		return base;
	return base * 8;
}

// The *_spawners_dog structs are playable-side teleport positions in the
// original maps. Template actor origins are staging positions, not spawn sites.
spawn_point()
{
	points = [];
	for ( i = 0; i < level.zm_spawn_zones.size; i++ )
	{
		zone = level.zm_spawn_zones[ i ];
		if ( !zone.enabled )
			continue;
		active = false;
		for ( j = 0; j < level.enemy_spawns.size && !active; j++ )
		{
			point = level.enemy_spawns[ j ];
			active = isDefined( point.targetname ) && point.targetname == zone.spawner_target;
		}
		if ( !active )
			continue;
		group = get_struct_array( zone.spawner_target + "_dog", "targetname" );
		for ( j = 0; isDefined( group ) && j < group.size; j++ )
		{
			ground = bulletTrace( group[ j ].origin + ( 0, 0, 32 ), group[ j ].origin - ( 0, 0, 128 ), false, undefined );
			if ( ground[ "fraction" ] < 1 && ground[ "normal" ][ 2 ] >= 0.5 )
				points[ points.size ] = group[ j ];
		}
	}
	if ( points.size > 0 )
		return points[ randomInt( points.size ) ];
	return undefined;
}

spawn_special( kind )
{
	point = spawn_point();
	if ( !isDefined( point ) )
	{
		// Do not put a quadruped/heavy at a human window with a human climb.
		level.zm_spawn_fail_reason = "no active special teleport position";
		return undefined;
	}
	spawner = level.zm_special_spawners[ kind ];
	if ( !isDefined( spawner ) )
	{
		level.zm_spawn_fail_reason = "special actor spawner unavailable: " + kind;
		return undefined;
	}
	ai = spawner spawnActor();
	if ( !isDefined( ai ) )
		return undefined;
	angles = point.angles;
	if ( !isDefined( angles ) )
		angles = ( 0, randomInt( 360 ), 0 );
	ai forceTeleport( point.origin, angles );
	ai.targetname = "zombie";
	ai.is_zombie = true;
	ai.zm_special_kind = kind;
	ai.zm_special_attacks = 0;
	ai.zm_spawn_point = point;
	ai.maxhealth = health_for( kind, level.zombie_health );
	ai.health = ai.maxhealth;
	ai.aiweapon = level.zombie_melee_weapon;
	ai.ignoreSuppression = true;
	ai.suppressionThreshold = 1;
	ai.noDodgeMove = true;
	ai.disableArrivals = true;
	ai.disableExits = true;
	ai.grenadeawareness = 0;
	ai.badplaceawareness = 0;
	ai.dropweapon = false;
	ai.allowdeath = true;
	ai.ignoreall = false;
	ai.ignoreme = false;
	ai.zm_path_phase = "hunt";
	ai show();
	level.zombies[ level.zombies.size ] = ai;
	level thread maps\mp\gametypes\_zombiemode_spawner::zombie_death_event( ai );
	ai thread maps\mp\gametypes\_zombiemode_spawner::zombie_damage_watch();
	ai codol_setDamageCallback( maps\mp\gametypes\_zombiemode_spawner::zombie_hit_feedback );
	ai thread think();
	if ( kind == "dog" )
	{
		ai thread dog_light();
		playFx( level._effect[ "zm_dog_spawn" ], ai.origin );
		ai play_sound_on_ent( "zombie_spawn" );
	}
	else
		ai thread maps\mp\animscripts\zm_juggernaut::spawn_roar();
	maps\mp\gametypes\_zombiemode_audio::special_spawned( kind );
	codolPrintLn( "CoDOL zm special: spawned " + kind + " ent " + ai getEntityNumber() + " hp " + ai.health + " at " + ai.origin );
	return ai;
}

think()
{
	self endon( "death" );
	self endon( "zombie_delete" );
	level endon( "end_game" );
	for ( ;; )
	{
		if ( is_true( self.zm_smoke_suppressed ) )
		{
			wait 0.1;
			continue;
		}
		if ( !is_true( self.trap_frozen ) && !self maps\mp\gametypes\_zombiemode_poi::zombie_follow_poi() )
		{
			player = maps\mp\gametypes\_zombiemode_spawner::closest_valid_player( self.origin );
			self maps\mp\gametypes\_zombiemode_locomotion::hunt( player );
		}
		wait 0.25;
	}
}
