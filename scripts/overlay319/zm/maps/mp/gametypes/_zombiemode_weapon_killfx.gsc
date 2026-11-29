// Retail coweapitemswea special death effects; presentation only.
#include maps\mp\gametypes\_zombiemode_utility;

init()
{
	// Retail poison death: yellow-green burst, bright particles and the
	// irradiated goo model. The Sliquifier's bubble/decal effect is different.
	level.zm_poison_death_fx = common_scripts\_codol_weapon_killfx::precache_poison();
}

is_poison_bullet( weapon, mod )
{
	return common_scripts\_codol_weapon_killfx::is_poison_bullet( weapon, mod );
}

// Called by the committed native actor-killed callback. Keep the entity alive
// for the existing kill accounting, drops, special-enemy logic and retirement.
killed( weapon, mod, hit_point )
{
	style = common_scripts\_codol_weapon_killfx::style_for( weapon, mod );
	if ( isDefined( self.zm_weapon_death_style ) || style == "" )
		return;
	self.zm_weapon_death_style = style;
	if ( style == "special_deatheffectgoo" || style == "special_deatheffectgoo_blue" )
		self.zm_poison_death = true;
	definition = level.codol_weapon_death_effects[ style ];
	if ( definition.replaces ) self maps\mp\gametypes\_zombiemode_spawner::zombie_eye_glow_stop();
	origin = common_scripts\_codol_weapon_killfx::death_origin( style, self, hit_point );
	common_scripts\_codol_weapon_killfx::play( style, self, origin );
	if ( definition.replaces && definition.delay == 0 ) self hide();
}
