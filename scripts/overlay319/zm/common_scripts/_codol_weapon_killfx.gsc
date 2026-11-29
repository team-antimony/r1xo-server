// Retail coweapitemswea cosmetic declarations; no gametype dependencies.
// Resource graph evidence: artifacts/weapon-killfx-audit-20261103/.
precache()
{
	if ( isDefined( level.codol_weapon_death_effects ) ) return;
	level.codol_weapon_death_effects = [];
	register( "space", "weapon/fx_space_death", true, 1.8, true );
	register( "smoke", "env/smoke/fx_smoke_player_torso", false, 4.615, true );
	register( "coin", "misc/fx_coinkill01", true, 0, false );
	register( "pixels", "misc/fx_death01", true, 0, false );
	register( "campaigner", "misc/fx_death04_campaigner", true, 0, false );
	// The black-hole kill uses the swirl/distortion core, not the death-engine smoke burst.
	register( "blhole", "weapon/csg12/fx_csg12_singularity", true, 0, false );
	register( "fish", "misc/fx_fish01", true, 0, false );
	// The short ice hold is an authored adaptation, not a recovered retail timer.
	register( "ice", "weapon/freeze_gun/fx_freezegun_crumple_ice", true, 0.65, true );
	register( "goo", "weapon/irradiated/irradiated_death_exp", true, 0, false );
	register( "goo_blue", "weapon/irradiated/irradiated_death_blue_exp", true, 0, false );
	register( "explode", "weapon/fx_hit_ronin01", true, 0, false );
	register( "halloween", "weapon/fx_hit_halloween_night01", false, 0, false );
	register( "feather", "misc/fx_death02", true, 0, false );
	register( "sakura", "misc/fx_death03_cherryblossom", true, 0, false );
	level.codol_weapon_ice_shell = loadFx( "weapon/freeze_gun/fx_freezegun_shard_linked_torso" );
}

register( suffix, name, replaces, delay, attached )
{
	definition = spawnStruct();
	definition.name = name;
	definition.fx = loadFx( name );
	definition.replaces = replaces;
	definition.delay = delay;
	definition.attached = attached;
	level.codol_weapon_death_effects[ "special_deatheffect" + suffix ] = definition;
}

precache_poison()
{
	precache();
	return level.codol_weapon_death_effects[ "special_deatheffectgoo" ].fx;
}

declared_style( weapon )
{
	if ( !isDefined( weapon ) || weapon == "none" ) return "";
	base = codol_getWeaponBaseName( weapon );
	for ( column = 59; column <= 64; column++ )
	{
		trait = tableLookup( "mp/coweapitemswea.csv", 0, base, column );
		if ( isSubStr( trait, "special_deatheffect" ) ) return trait;
	}
	return "";
}

style_for( weapon, mod )
{
	style = declared_style( weapon );
	if ( style == "" ) return "";
	bullet = mod == "MOD_RIFLE_BULLET" || mod == "MOD_PISTOL_BULLET" ||
		mod == "MOD_HEAD_SHOT" || mod == "MOD_EXPLOSIVE_BULLET";
	if ( !bullet )
	{
		base = codol_getWeaponBaseName( weapon );
		item = tableLookup( "mp/coweapitemswea.csv", 0, base, 57 ) == "item";
		bow = tableLookup( "mp/coweapitemswea.csv", 0, base, 58 ) == "bow_mp";
		projectile = mod == "MOD_PROJECTILE" || mod == "MOD_PROJECTILE_SPLASH" ||
			mod == "MOD_IMPACT" || mod == "MOD_GRENADE" || mod == "MOD_GRENADE_SPLASH";
		if ( !( mod == "MOD_MELEE" && item ) && !( projectile && ( item || bow ) ) ) return "";
	}
	if ( style == "special_deatheffectgoo" && isSubStr( codol_getWeaponBaseName( weapon ), "irradiatedblue" ) )
		style += "_blue";
	if ( !isDefined( level.codol_weapon_death_effects[ style ] ) ) return "";
	return style;
}

replaces_corpse( weapon, mod )
{
	style = style_for( weapon, mod );
	return style != "" && level.codol_weapon_death_effects[ style ].replaces;
}

is_poison_bullet( weapon, mod )
{
	if ( mod != "MOD_RIFLE_BULLET" && mod != "MOD_PISTOL_BULLET" && mod != "MOD_HEAD_SHOT" ) return false;
	return declared_style( weapon ) == "special_deatheffectgoo";
}

emit( effect, origin )
{
	playFx( effect, origin );
}

emit_tagged( effect, body, tag )
{
	playFxOnTag( effect, body, tag );
}

emit_world( effect, origin )
{
	entity = spawnFx( effect, origin );
	triggerFx( entity );
	return entity;
}

death_origin( style, victim, hit_point )
{
	// Halloween lights the struck part; other death effects replace/cover the torso.
	if ( style == "special_deatheffecthalloween" && isDefined( hit_point ) )
		return hit_point;
	return victim.origin + ( 0, 0, 40 );
}

play( style, body, origin )
{
	definition = level.codol_weapon_death_effects[ style ];
	if ( definition.attached )
	{
		effect = definition.fx;
		if ( style == "special_deatheffectice" ) effect = level.codol_weapon_ice_shell;
		if ( isDefined( body ) && ( body codol_hasTag( "j_spine4" ) ) )
		{
			emit_tagged( effect, body, "j_spine4" );
			level thread finish_attached( style, body, effect, "j_spine4", origin );
		}
		else
		{
			// Player corpses use character-info models rather than script tag models.
			// Keep the same sequence and bound the looping emitter's lifetime.
			entity = emit_world( effect, origin );
			level thread finish_world( style, body, entity, origin );
		}
		return;
	}
	emit( definition.fx, origin );
}

finish_attached( style, body, effect, tag, origin )
{
	wait level.codol_weapon_death_effects[ style ].delay;
	if ( isDefined( body ) && ( body codol_hasTag( tag ) ) ) stopFxOnTag( effect, body, tag );
	if ( style == "special_deatheffectice" )
		emit( level.codol_weapon_death_effects[ style ].fx, origin );
	if ( isDefined( body ) && level.codol_weapon_death_effects[ style ].replaces ) body hide();
}

finish_world( style, body, entity, origin )
{
	wait level.codol_weapon_death_effects[ style ].delay;
	if ( isDefined( entity ) ) entity delete();
	if ( style == "special_deatheffectice" )
		emit( level.codol_weapon_death_effects[ style ].fx, origin );
	if ( isDefined( body ) && level.codol_weapon_death_effects[ style ].replaces ) body hide();
}
