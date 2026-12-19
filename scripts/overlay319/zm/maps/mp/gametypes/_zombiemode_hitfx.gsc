// Build164 mechanical zombie damage presentation. The upper/lower replacement
// models share the original skeleton; *_spawn are detached mechanical debris.
// Source skeletons/bounds: artifacts/zm-hit-effects-20261022/common-model-bones.tsv.
#include maps\mp\gametypes\_zombiemode_utility;

init()
{
	level.zm_sever_fx = loadFx( "misc/fx_zombie_bloodspurt_codo" );
	maps\mp\gametypes\_zombiemode_weapon_killfx::init();
}

prefixes()
{
	p = [];
	p[ 0 ] = "c_zom_ger_body";
	p[ 1 ] = "c_zom_garbageman_body";
	p[ 2 ] = "c_zom_worker_body";
	p[ 3 ] = "c_zom_secunityguard_body";
	return p;
}

precache()
{
	precacheModel( "tag_origin" );
	p = prefixes();
	suffixes = [];
	suffixes[ 0 ] = "_upclean";
	suffixes[ 1 ] = "_lowclean";
	suffixes[ 2 ] = "_larmoff_1";
	suffixes[ 3 ] = "_rarmoff_1";
	suffixes[ 4 ] = "_llegoff_1";
	suffixes[ 5 ] = "_rlegoff_1";
	suffixes[ 6 ] = "_legsoff_1";
	suffixes[ 7 ] = "_behead";
	suffixes[ 8 ] = "_larmspawn";
	suffixes[ 9 ] = "_rarmspawn";
	suffixes[ 10 ] = "_llegspawn";
	suffixes[ 11 ] = "_rlegspawn";
	for ( i = 0; i < p.size; i++ )
		for ( j = 0; j < suffixes.size; j++ )
			precacheModel( p[ i ] + suffixes[ j ] );
}

is_explosive( mod )
{
	return mod == "MOD_GRENADE" || mod == "MOD_GRENADE_SPLASH" ||
		mod == "MOD_PROJECTILE" || mod == "MOD_PROJECTILE_SPLASH" || mod == "MOD_EXPLOSIVE";
}

// Called synchronously BEFORE finishActorDamage: the killing hit must update
// the model and the death-animation inputs before native death starts.
damage( amount, mod, weapon, location, direction )
{
	if ( isDefined( self.zm_special_kind ) || !isDefined( self.zm_gib_prefix ) || self.health <= 0 )
		return;
	if ( maps\mp\gametypes\_zombiemode_weap_tesla::is_tesla_damage( weapon, mod ) )
		return;
	self.damagelocation = location;
	self.damagemod = mod;
	self.zm_shotgun_death = false;
	// The shockwave uses MOD_PROJECTILE for damage, but must not enter the
	// generic explosive dismemberment path or emit its blue sever spray.
	if ( maps\mp\gametypes\_zombiemode_weap_thundergun::is_thundergun( weapon ) )
		return;
	// EMP keeps the complete-body fall; its splash MOD only delivers the pulse.
	if ( weapon == "emp_grenade_mp" || weapon == "emp_grenade_silver_mp" ||
		weapon == "emp_grenade_bluing_mp" )
		return;
	lethal = amount >= self.health;
	bullet = mod == "MOD_RIFLE_BULLET" || mod == "MOD_PISTOL_BULLET" || mod == "MOD_HEAD_SHOT";
	// Outpost hero video 10:00-10:02: a fatal shotgun hit lifts the legs and
	// flips the body down in place. Record the killing hit before native death.
	shotgun = bullet && is_true( self.has_legs ) &&
		isDefined( weapon ) && codol_getWeaponClass( weapon ) == "weapon_shotgun";
	self.zm_shotgun_death = lethal && shotgun;
	if ( shotgun && !lethal &&
		is_true( self.allowpain ) && !is_true( self.a.disablePain ) &&
		( !isDefined( self.zm_shotgun_reaction_end ) || getTime() >= self.zm_shotgun_reaction_end ) )
	{
		// The first pellet owns the reaction. A shotgun hit can interrupt an
		// arm flinch or melee swing, but cannot restart an active fall/getup.
		self.zm_shotgun_hit_pending = true;
		self.safeToChangeScript = true;
		self notify( "zm_shotgun_hit" );
	}
	explosive = is_explosive( mod );
	if ( !bullet && !explosive )
		return;
	if ( lethal && bullet && ( mod == "MOD_HEAD_SHOT" || location == "head" || location == "helmet" ) )
	{
		self sever( "head", direction, lethal );
		return;
	}
	if ( explosive && amount >= 40 )
	{
		// Splash has no reliable bone. A survivor becomes a real crawler;
		// a fatal blast also tears an arm, without adding a second damage/kill.
		self sever( "legs", direction, lethal );
		if ( lethal )
		{
			if ( randomInt( 2 ) == 0 )
				self sever( "left_arm", direction, lethal );
			else
				self sever( "right_arm", direction, lethal );
		}
		return;
	}
	limb = undefined;
	switch ( location )
	{
	case "left_arm": case "left_arm_upper": case "left_arm_lower": case "left_hand":
		limb = "left_arm"; break;
	case "right_arm": case "right_arm_upper": case "right_arm_lower": case "right_hand":
		limb = "right_arm"; break;
	case "left_leg": case "left_leg_upper": case "left_leg_lower": case "left_foot":
		limb = "left_leg"; break;
	case "right_leg": case "right_leg_upper": case "right_leg_lower": case "right_foot":
		limb = "right_leg"; break;
	case "legs":
		limb = "legs"; break;
	}
	if ( !isDefined( limb ) )
		return;
	if ( !isDefined( self.zm_limb_damage ) )
		self.zm_limb_damage = [];
	if ( !isDefined( self.zm_limb_damage[ limb ] ) )
		self.zm_limb_damage[ limb ] = 0;
	self.zm_limb_damage[ limb ] += amount;
	if ( lethal || self.zm_limb_damage[ limb ] >= 100 )
		self sever( limb, direction, lethal );
}

sever( limb, direction, lethal )
{
	if ( !isDefined( self.zm_severed ) )
		self.zm_severed = [];
	if ( is_true( self.zm_severed[ limb ] ) )
		return;
	// Build164 supplies single-arm replacement meshes. Its actor renderer does
	// not consume the generic entity hidePart mask, so keep the other arm when
	// one is already severed instead of claiming an invisible second amputation.
	if ( limb == "left_arm" && is_true( self.zm_severed[ "right_arm" ] ) )
		return;
	if ( limb == "right_arm" && is_true( self.zm_severed[ "left_arm" ] ) )
		return;
	if ( limb == "legs" && is_true( self.zm_severed[ "left_leg" ] ) && is_true( self.zm_severed[ "right_leg" ] ) )
		return;
	if ( ( limb == "left_leg" || limb == "right_leg" ) && is_true( self.zm_severed[ "legs" ] ) )
		return;
	self.zm_severed[ limb ] = true;
	tag = "j_neck";
	model = self.headModel;
	switch ( limb )
	{
	case "left_arm": tag = "j_shoulder_le"; model = self.zm_gib_prefix + "_larmspawn"; break;
	case "right_arm": tag = "j_shoulder_ri"; model = self.zm_gib_prefix + "_rarmspawn"; break;
	case "left_leg": tag = "j_hip_le"; model = self.zm_gib_prefix + "_llegspawn"; break;
	case "right_leg": tag = "j_hip_ri"; model = self.zm_gib_prefix + "_rlegspawn"; break;
	case "legs":
		tag = "j_mainroot"; model = self.zm_gib_prefix + "_llegspawn";
		self.zm_severed[ "left_leg" ] = true;
		self.zm_severed[ "right_leg" ] = true;
		break;
	}
	position = self getTagOrigin( tag );
	angles = self.angles;
	self compose();
	// Every sever emits the blue liquid spray at the cut, including headshots;
	// the decapitation carrier stream in zombie_death remains as the follow-up.
	playFx( level.zm_sever_fx, position );
	// Fragments belong to level: actor script fields are released on corpse
	// conversion. Their bounded lifetime also caps debris in a long match.
	level thread debris( model, position, angles, direction );
	if ( limb == "legs" || limb == "left_leg" || limb == "right_leg" )
		self maps\mp\gametypes\_zombiemode_spawner::make_crawler( lethal );
}

compose()
{
	upper = "_upclean";
	if ( is_true( self.zm_severed[ "left_arm" ] ) )
		upper = "_larmoff_1";
	else if ( is_true( self.zm_severed[ "right_arm" ] ) )
		upper = "_rarmoff_1";
	lower = "_lowclean";
	if ( is_true( self.zm_severed[ "left_leg" ] ) && is_true( self.zm_severed[ "right_leg" ] ) )
		lower = "_legsoff_1";
	else if ( is_true( self.zm_severed[ "left_leg" ] ) )
		lower = "_llegoff_1";
	else if ( is_true( self.zm_severed[ "right_leg" ] ) )
		lower = "_rlegoff_1";
	// Stop against the old skeleton before detachAll removes tag_eye. Limb
	// loss keeps a living head's glow; decapitation and death do not restart it.
	restore_eyes = is_true( self.eye_glow_on ) && !is_true( self.zm_severed[ "head" ] );
	self maps\mp\gametypes\_zombiemode_spawner::zombie_eye_glow_stop();
	self detachAll();
	self setModel( self.zm_gib_prefix + upper );
	self attach( self.zm_gib_prefix + lower, "", true );
	if ( !is_true( self.zm_severed[ "head" ] ) )
		self attach( self.headModel, "", true );
	else
		self attach( self.zm_gib_prefix + "_behead", "", true );
	if ( restore_eyes && isAlive( self ) )
		self maps\mp\gametypes\_zombiemode_spawner::zombie_eye_glow();
}

debris( model, position, angles, direction )
{
	if ( !isDefined( level.zm_debris_count ) )
		level.zm_debris_count = 0;
	if ( level.zm_debris_count >= 32 )
		return;
	level.zm_debris_count++;
	part = spawn( "script_model", position );
	part setModel( model );
	part.angles = angles;
	velocity = ( 0, 0, 100 );
	if ( isDefined( direction ) && lengthSquared( direction ) > 0 )
		velocity += vectorNormalize( direction ) * 120;
	// Build164 snapshots support the same gravity and spin tracks used by
	// broken barricades. Keep cosmetic debris non-solid during the short arc.
	part setContents( 0 );
	part moveGravity( velocity, 0.5 );
	part rotateVelocity( ( 80, 120, 60 ), 0.5, 0, 0 );
	wait 4;
	if ( isDefined( part ) )
		part delete();
	level.zm_debris_count--;
}
