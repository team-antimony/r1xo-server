// zm weapons: the box pool, the mystery box, and wall buys.
//
// codoMP_319 COPY (scripts/overlay319/zm). The 3.19 client has none of the
// 1.1.1.13 *_zm guns (its common_gametype_zm defines 19 weapons: ray gun,
// tesla, traps, perk bottles), so every roster, wall-buy, start and grenade
// name goes through zm319_weapon() into the 3.19 multiplayer gun of the same
// kind, and the Pack-a-Punch version into a gold / platinum skin of it
// (zm319_upgrade). A name with no 3.19 match is dropped by
// codol_isWeaponMounted, which in codoMP_319 zm answers 0 for any gun the
// client does not number. Keep the rest of this file in step with the
// 1.1.1.13 original in codol_rawfiles/zm.
//
// Port of the purchasable half of T5's maps\_zombiemode_weapons.gsc (3,106
// lines).
//
// TAKEN, by T5 function:
//   add_zombie_weapon              :28    -- the weapon record: upgrade name,
//                                            hint, cost, ammo cost, in_box.
//   include_zombie_weapon          :188
//   is_weapon_included             :177
//   get_weapon_hint/cost/ammo_cost :677,:684,:691
//   get_is_in_box                  :698
//   is_weapon_upgraded             :708
//   has_upgrade                    :734
//   has_weapon_or_upgrade          :755
//   treasure_chest_init            :793
//   init_starting_chest_location   :850
//   hide_rubble / show_rubble      :902,:921
//   get_chest_pieces               :945
//   show_chest / hide_chest        :984,:1005
//   treasure_chest_think           :1057  -- pay, roll, grab-or-timeout, close.
//   treasure_chest_lid_open/close  :1752,:1763
//   treasure_chest_timeout         :1742
//   treasure_chest_ChooseRandomWeapon         :1774
//   treasure_chest_ChooseWeightedRandomWeapon :1784
//   treasure_chest_weapon_spawn    :1951  -- the 40-cycle mario-kart roll,
//                                            the floating weapon model and the
//                                            teddy-bear (joker) roll :2042.
//   default_box_move_logic         :1428
//   treasure_chest_move            :1489  -- the teddy bear flies off, the
//                                            box lifts, shakes and vanishes,
//                                            and reappears at the next spot.
//   toggle_fire_sale_on / remove_temp_chest (_zombiemode_powerups :1414,:1468)
//                                          -- a fire sale opens every spot.
//   treasure_chest_give_weapon     :2365
//   weapon_spawn_think             :2649  -- the wall buy: first purchase,
//                                            then ammo at ammo_cost.
//   weapon_show                    :2798
//   init_weapon_upgrade            :356   -- wall-buy discovery.
//
// NOT TAKEN, and why:
//   The chest LID is a RotateRoll in T5, not an animation, so it ports; but
//   The T5 pandora/glow effects and box move's "poltergeist" puff do not ship
//   in CoDOL. The purchase glow uses CoDOL's own zombie/treasure_box2 from
//   common_gametype_zm's FX namespace instead. The move's zmb_whoosh / zmb_laugh_child /
//   zmb_box_poof_land sounds, which no zone carries either (ALL_sound.txt).
//   init_weapon_toggle / init_pay_turret / weapon cabinet / hacker /
//   dual-wield left-hand models / limited tesla -- separate systems.
//   useweaponhidetags() (:2026) -- MEASURED, not a registered builtin here;
//   the floating box model is a plain setModel of getWeaponModel's answer.
//   setclientflag(level._ZOMBIE_SCRIPTMOVER_FLAG_BOX_RANDOM) (:1972) -- there
//   is no CSC VM and no zm client-flag table on this server.
//
// THE BOX LOCATIONS (fixed 2026-10-01, the "cabinet on top of the box"
// report).  zm_asylum_sh authors FIVE treasure_chest_use spots, and each one
// carries a codo_zm_treasure_box_rubble script_model (script_noteworthy
// "<trigger noteworthy>_rubble") in the same place as the box: the junk pile
// T5 shows where the box is NOT.  The previous port made every spot live and
// never touched the rubble, so all five boxes rendered inside their rubble
// piles.  Now, as T5 :793-:1005: one spot (the one marked start_chest) is
// live, the rest are hidden with their rubble shown, the live spot hides its
// rubble, and the teddy bear moves the box.  The single-box maps
// (zm_prototype_sh, zm_zombie_training) author a tag_origin rubble and never
// move, exactly as in T5.
//
// THE WEAPON TABLE IS CoDOL's, NOT T5's.  T5's init_weapons (:222) names
// ak74u_zm / mp40_zm / ray_gun_zm and so on.  MEASURED 2026-09-20 from
// docs/zone_assets/ALL_weapon.txt: CoDOL's zm zones carry a DIFFERENT set --
// 163 *_zm names, in common_gametype_zm / patch_common_gametype_zm, with the
// same "<base>_zm" / "<base>_upgraded_zm" pairing convention T5 uses.  So the
// contract (add_zombie_weapon, the cost tiers by class, the upgrade suffix) is
// T5's and the names are the ones the client can actually build.  Every entry
// is then validated at init with codol_isWeaponMounted, which runs the same
// find-only zone probe precacheItem uses internally and registers nothing.
//
// It must NOT be getWeaponIndexFromName: that is the registering path
// (BG_GetWeaponIndexForName -> BG_LoadWeaponDef_FastFile, a bare
// DB_FindXAssetHeaderReal with no default-asset check), which increments
// bg_lastParsedWeaponIndex and returns NON-ZERO even for a name in no mounted
// zone, because db_load.cpp:3499 hands back the defaultweapon_mp definition.
// Gating on it therefore passed every absent weapon, burned a native weapon
// slot plus a publish/republish cycle per probe, and put an _mp definition
// body into a zm match under a zm name -- thundergun_zm sat in the mystery
// box backed by that clone on every map that does not ship it.

#include maps\mp\gametypes\_zombiemode_utility;

init()
{
	level.zombie_weapons = [];

	init_weapons();
	init_box_rewards();
	init_weapon_upgrade();
	init_ammo_boxes();
	treasure_chest_init();

	add_sound( "open_chest", "zmb_box_open" );
	add_sound( "close_chest", "zmb_box_close" );
	add_sound( "weapon_show", "zmb_cha_ching" );
	add_sound( "chest_cycle", "zmb_box_cycle" );
	add_sound( "chest_select", "zmb_box_select" );
	add_sound( "chest_music", "zmb_music_box" );
}

// T5 :28.  cost is the wall/box price, ammo_cost the refill price.
// 1.1.1.13 zm name -> 3.19 multiplayer gun (all in the 3.19 client's
// ncs_wep_common_mp list).  A name not listed passes through unchanged (the
// 3.19 zm net-consts: ray_gun_zm, tesla_gun_zm, perk bottles, traps).
zm319_weapon( name )
{
	if ( !isDefined( name ) )
		return name;
	if ( !isDefined( level.zm319_weapons ) )
	{
		m = [];
		m[ "m1911_zm" ] = "m9_mp";
		m[ "coltanaconda_zm" ] = "magnumncm_mp";
		m[ "glock_zm" ] = "g18_mp";
		m[ "mp5k_zm" ] = "mp5k_mp";
		m[ "uzi_zm" ] = "miniuzi_mp";
		m[ "p90_zm" ] = "p90_mp";
		m[ "tmp_zm" ] = "tmp_mp";
		m[ "pp2000_zm" ] = "pp2000_mp";
		m[ "spas12_zm" ] = "spas12_mp";
		m[ "striker_zm" ] = "striker_mp";
		m[ "model1887_zm" ] = "model1887_mp";
		m[ "ranger_zm" ] = "ranger_mp";
		m[ "m14ebr_zm" ] = "m14ebr_mp";
		m[ "m16_zm" ] = "m16_mp";
		m[ "famas_zm" ] = "famas_mp";
		m[ "ak104_zm" ] = "ak104_mp";
		m[ "aug_eotech_zm" ] = "aug_mp";
		m[ "tavor_zm" ] = "tar21_mp";
		m[ "m4a1tech_zm" ] = "m4a1tech_mp";
		m[ "scar_h_eotech_zm" ] = "scar_mp";
		m[ "cheytac_zm" ] = "cheytac_mp";
		m[ "as50_zm" ] = "as50_mp";
		m[ "wa2000_zm" ] = "wa2000_mp";
		m[ "l86_zm" ] = "l86_mp";
		m[ "m79_zm" ] = "m79_mp";
		m[ "at4_zm" ] = "at4_mp";
		m[ "knife_ballistic_zm" ] = "knifeballistic_mp";
		m[ "knife_ballistic_bowie_zm" ] = "knifeballisticblade_mp";
		m[ "crossbow_explosive_zm" ] = "crossbow_mp";
		m[ "frag_grenade_zm" ] = "frag_grenade_mp";
		m[ "semtex_grenade_zm" ] = "semtex_mp";
		m[ "claymore_zm" ] = "claymore_mp";
		m[ "bouncingbetty_zm" ] = "bouncingbetty_mp";
		m[ "c4_zm" ] = "c4_mp";
		level.zm319_weapons = m;
	}
	if ( isDefined( level.zm319_weapons[ name ] ) )
		return level.zm319_weapons[ name ];
	return name;
}

// The Pack-a-Punch version of a 3.19 gun: a gold / platinum skin of it.
// undefined when it has none (the machine then refuses the gun).
zm319_upgrade( name )
{
	if ( !isDefined( level.zm319_upgrades ) )
	{
		u = [];
		u[ "m9_mp" ] = "m9gold_mp";
		u[ "magnumncm_mp" ] = "magnumgold_mp";
		u[ "g18_mp" ] = "g18gld_mp";
		u[ "mp5k_mp" ] = "mp5kwgplatinum_mp";
		u[ "miniuzi_mp" ] = "miniuzigold_mp";
		u[ "p90_mp" ] = "p90ornate_mp";
		u[ "tmp_mp" ] = "tmpgold_mp";
		u[ "pp2000_mp" ] = "pp2000bluing_mp";
		u[ "spas12_mp" ] = "spas12platinum_mp";
		u[ "striker_mp" ] = "strikerchrome_mp";
		u[ "model1887_mp" ] = "model1887tungsten_mp";
		u[ "ranger_mp" ] = "rangerrusty_mp";
		u[ "m14ebr_mp" ] = "m14ebrplatinum_mp";
		u[ "m16_mp" ] = "m16se_mp";
		u[ "famas_mp" ] = "famasss_mp";
		u[ "ak104_mp" ] = "ak104gld_mp";
		u[ "aug_mp" ] = "augprestige_mp";
		u[ "tar21_mp" ] = "tar21tech_mp";
		u[ "m4a1tech_mp" ] = "m4a1techgld_mp";
		u[ "scar_mp" ] = "scarss_mp";
		u[ "cheytac_mp" ] = "cheytacplatinum_mp";
		u[ "as50_mp" ] = "as50gold_mp";
		u[ "wa2000_mp" ] = "wa2000neon_mp";
		u[ "l86_mp" ] = "l86coral_mp";
		u[ "m79_mp" ] = "m79se_mp";
		u[ "at4_mp" ] = "at4ancient_mp";
		u[ "knifeballistic_mp" ] = "knifeballisticgold_mp";
		u[ "knifeballisticblade_mp" ] = "knifeballisticbladegold_mp";
		u[ "crossbow_mp" ] = "crossbowrare_mp";
		level.zm319_upgrades = u;
	}
	if ( isDefined( name ) && isDefined( level.zm319_upgrades[ name ] ) )
		return level.zm319_upgrades[ name ];
	return undefined;
}

add_zombie_weapon( weapon_name, upgrade_name, hint, cost, ammo_cost, in_box )
{
	if ( !isDefined( in_box ) )
		in_box = true;

	// codoMP_319: 3.19 names (see the header)
	mapped = zm319_weapon( weapon_name );
	if ( mapped != weapon_name )
		upgrade_name = zm319_upgrade( mapped );
	weapon_name = mapped;

	precacheItem( weapon_name );
	if ( !codol_isWeaponMounted( weapon_name ) )
		return;

	if ( isDefined( upgrade_name ) )
	{
		precacheItem( upgrade_name );
		if ( !codol_isWeaponMounted( upgrade_name ) )
			upgrade_name = undefined;
	}

	store_zombie_weapon( weapon_name, upgrade_name, hint, cost, ammo_cost, in_box );
}

store_zombie_weapon( weapon_name, upgrade_name, hint, cost, ammo_cost, in_box )
{
	s = spawnStruct();
	s.weapon_name = weapon_name;
	s.upgrade_name = upgrade_name;
	s.hint = hint;
	s.cost = cost;
	s.ammo_cost = ammo_cost;
	s.is_in_box = in_box;
	s.weighting_func = ::default_weighting_func;

	level.zombie_weapons[ weapon_name ] = s;
}

// T5 :78.
default_weighting_func()
{
	return 1;
}

// T5 :222 init_weapons, with CoDOL's weapon names (see the header) and T5's
// cost tiers: pistol 50-2200, smg 1000-1200, shotgun 500-2000, rifle 500-1200,
// assault 100-1200, sniper 50-2500, mg 50-4000, launcher 2000, wonder 10000.
init_weapons()
{
	// Pistols
	add_zombie_weapon( "m1911_zm",					"m1911_upgraded_zm",				"M1911",			50,		250 );
	add_zombie_weapon( "coltanaconda_zm",			"coltanaconda_upgraded_zm",			"Anaconda",			2200,	1000 );
	if ( codol_weaponRecipeVersion() == 2 )
		add_zombie_weapon( level.zombie_start_weapon, undefined, "USP", 50, 250, false );
	add_zombie_weapon( "glock_zm",					"glock_upgraded_zm",				"Glock",			50,		250 );
	add_zombie_weapon( "glockdw_zm",				"glockdw_upgraded_zm",				"Dual Glock",		50,		250 );

	// SMGs
	add_zombie_weapon( "mp5k_zm",					"mp5k_upgraded_zm",					"MP5K",				1000,	500 );
	add_zombie_weapon( "uzi_zm",					"uzi_upgraded_zm",					"Uzi",				1200,	600 );
	add_zombie_weapon( "p90_zm",					"p90_upgraded_zm",					"P90",				1200,	600 );
	add_zombie_weapon( "tmp_zm",					"tmp_upgraded_zm",					"TMP",				1000,	500 );
	add_zombie_weapon( "pp2000_zm",					"pp2000_upgraded_zm",				"PP2000",			1000,	500 );

	// Shotguns
	add_zombie_weapon( "spas12_zm",					"spas12_upgraded_zm",				"SPAS-12",			2000,	1000 );
	add_zombie_weapon( "striker_zm",				"striker_upgraded_zm",				"Striker",			1500,	750 );
	add_zombie_weapon( "model1887_zm",				"model1887_upgraded_zm",			"Model 1887",		500,	250 );
	add_zombie_weapon( "ranger_zm",					"ranger_upgraded_zm",				"Ranger",			500,	250 );

	// Rifles
	add_zombie_weapon( "m14ebr_zm",					"m14ebr_upgraded_zm",				"M14 EBR",			500,	250 );
	add_zombie_weapon( "m16_zm",					"gl_m16_upgraded_zm",				"M16",				1200,	600 );
	add_zombie_weapon( "famas_zm",					"famas_upgraded_zm",				"FAMAS",			1200,	600 );
	add_zombie_weapon( "fal_zm",					"fal_upgraded_zm",					"FAL",				1200,	600 );
	add_zombie_weapon( "ak104_zm",					"ak104_upgraded_zm",				"AK-104",			1200,	600 );
	add_zombie_weapon( "aug_eotech_zm",				"aug_eotech_upgraded_zm",			"AUG",				1200,	600 );
	add_zombie_weapon( "tavor_zm",					"tavor_upgraded_zm",				"Tavor",			1200,	600 );
	add_zombie_weapon( "m4a1tech_zm",				"m4a1tech_upgraded_zm",				"M4A1",				1200,	600 );
	add_zombie_weapon( "scar_h_eotech_zm",			"mk_scar_h_upgraded_zm",			"SCAR-H",			1200,	600 );

	// Sniper rifles
	add_zombie_weapon( "cheytac_zm",				"cheytac_upgraded_zm",				"CheyTac",			2500,	1250 );
	add_zombie_weapon( "as50_zm",					"as50_upgraded_zm",					"AS50",				2500,	1250 );
	add_zombie_weapon( "wa2000_zm",					"wa2000_upgraded_zm",				"WA2000",			2500,	1250 );
	add_zombie_weapon( "sniper_explosive_zm",		"sniper_explosive_upgraded_zm",		"Explosive Sniper",	2500,	1250 );

	// Machineguns
	add_zombie_weapon( "l86_zm",					"l86_upgraded_zm",					"L86 LSW",			4000,	2000 );

	// Launchers
	add_zombie_weapon( "m79_zm",					"m79_upgraded_zm",					"M79",				2000,	1000 );
	add_zombie_weapon( "at4_zm",					"at4_upgraded_zm",					"AT4",				2000,	1000 );

	// Melee / special
	add_zombie_weapon( "knife_ballistic_zm",		"knife_ballistic_upgraded_zm",			"Ballistic Knife",		3000,	1500 );
	add_zombie_weapon( "knife_ballistic_bowie_zm",	"knife_ballistic_bowie_upgraded_zm",	"Bowie Ballistic Knife",3000,	1500 );
	add_zombie_weapon( "crossbow_explosive_zm",		"crossbow_explosive_upgraded_zm",		"Explosive Crossbow",	1200,	600 );

	// Wonder weapons
	add_zombie_weapon( "ray_gun_zm",				"ray_gun_upgraded_zm",				"Ray Gun",			10000,	4500 );
	add_zombie_weapon( "tesla_gun_zm",				"tesla_gun_upgraded_zm",			"Wunderwaffe",		10000,	4500 );
	add_zombie_weapon( "thundergun_zm",				"thundergun_upgraded_zm",			"Thundergun",		10000,	4500 );

	// Ordinary wall-buy equipment is not part of the box reward pool below.
	add_zombie_weapon( "frag_grenade_zm",			undefined,	"Frag Grenade",		250,	250,	false );
	add_zombie_weapon( "semtex_grenade_zm",			undefined,	"Semtex",			250,	250,	false );
	add_zombie_weapon( "claymore_zm",				undefined,	"Claymore",			1000,	1000,	false );
	add_zombie_weapon( "bouncingbetty_zm",			undefined,	"Bouncing Betty",	1000,	1000,	false );
	add_zombie_weapon( "c4_zm",						undefined,	"C4",				1000,	1000,	false );

	keys = getArrayKeys( level.zombie_weapons );
	codolprintln( "CoDOL zm: " + keys.size + " zombie weapons resolved out of the mounted zones\n" );
}

// The box also gives consumable equipment and max ammo. Keep their reward
// identity separate from the weapon/upgrade table used by wall and ammo buys.
init_box_rewards()
{
	level.zombie_box_rewards = [];
	keys = getArrayKeys( level.zombie_weapons );
	for ( i = 0; i < keys.size; i++ )
	{
		if ( get_is_in_box( keys[ i ] ) )
			add_box_reward( keys[ i ], "weapon" );
	}
	add_box_reward( "zombie_cymbal_monkey", "special" );
	add_box_reward( "zombie_black_hole_bomb", "special" );
	add_box_reward( "trap_freeze_zm", "trap" );
	add_box_reward( "trap_fire_zm", "trap" );
	add_box_reward( "trap_shock_zm", "trap" );
	add_box_reward( "trap_shrink_zm", "trap" );
	add_box_reward( "zknife_bowie", "melee" );
	add_box_reward( "full_ammo", "full_ammo" );
	keys = getArrayKeys( level.zombie_box_rewards );
	codolPrintLn( "CoDOL zm box: " + keys.size + " rewards registered" );
}

add_box_reward( name, kind )
{
	if ( kind == "full_ammo" )
		model = "zombie_ammocan";
	else if ( kind == "melee" )
		model = tableLookup( "mp/coKnifeStatsTable.csv", 0, name, 16 );
	else
	{
		if ( !codol_isWeaponMounted( name ) )
			return;
		if ( kind != "weapon" && !isDefined( level.zombie_equipment_callbacks[ name ] ) )
			return;
		precacheItem( name );
		model = getWeaponModel( name );
	}
	if ( !isDefined( model ) || model == "" || !codol_isModelMounted( model ) )
		return;
	precacheModel( model );
	reward = spawnStruct();
	reward.kind = kind;
	reward.model = model;
	level.zombie_box_rewards[ name ] = reward;
}

treasure_chest_reward_model( name )
{
	if ( !isDefined( name ) || !isDefined( level.zombie_box_rewards[ name ] ) )
		return undefined;
	return level.zombie_box_rewards[ name ].model;
}

treasure_chest_reward_owned( player, name )
{
	kind = level.zombie_box_rewards[ name ].kind;
	if ( kind == "full_ammo" )
		return false;
	if ( kind == "melee" )
		return is_true( player.zm_bowie_knife );
	if ( kind == "weapon" )
		return player has_weapon_or_upgrade( name );
	// A depleted consumable is eligible again even if its empty weapon slot
	// remains in the inventory. Receiving it never consumes a primary slot.
	return player hasWeapon( name ) &&
		( player getWeaponAmmoClip( name ) > 0 || player getWeaponAmmoStock( name ) > 0 );
}

// T5 :177,:188,:677-:708.
is_weapon_included( weapon_name )
{
	return isDefined( level.zombie_weapons[ weapon_name ] );
}

get_weapon_hint( weapon_name )
{
	if ( !is_weapon_included( weapon_name ) )
		return weapon_name;
	return level.zombie_weapons[ weapon_name ].hint;
}

get_weapon_cost( weapon_name )
{
	if ( !is_weapon_included( weapon_name ) )
		return 1000;
	return level.zombie_weapons[ weapon_name ].cost;
}

get_ammo_cost( weapon_name )
{
	if ( !is_weapon_included( weapon_name ) )
		return 500;
	return level.zombie_weapons[ weapon_name ].ammo_cost;
}

get_is_in_box( weapon_name )
{
	if ( !is_weapon_included( weapon_name ) )
		return false;
	return level.zombie_weapons[ weapon_name ].is_in_box;
}

get_upgrade_name( weapon_name )
{
	if ( !is_weapon_included( weapon_name ) )
		return undefined;
	return level.zombie_weapons[ weapon_name ].upgrade_name;
}

// T5 :708.  An upgraded weapon is the one named as some base weapon's upgrade.
is_weapon_upgraded( weapon_name )
{
	keys = getArrayKeys( level.zombie_weapons );
	for ( i = 0; i < keys.size; i++ )
	{
		up = level.zombie_weapons[ keys[ i ] ].upgrade_name;
		if ( isDefined( up ) && up == weapon_name )
			return true;
	}
	return false;
}

// T5 :734,:755.  self is a player.
has_upgrade( weapon_name )
{
	up = get_upgrade_name( weapon_name );
	if ( !isDefined( up ) )
		return false;
	return self hasWeapon( up );
}

has_weapon_or_upgrade( weapon_name )
{
	if ( self hasWeapon( weapon_name ) )
		return true;
	return self has_upgrade( weapon_name );
}

// T5 :2370-2385.  THE WEAPON LIMIT.
//
// The base limit is two primaries; Mule Kick
// ("specialty_additionalprimaryweapon") raises it to three.  T5 applies this
// in weapon_give() itself, so every purchase path -- wall buy, ammo top-up and
// the mystery box alike -- goes through it.
//
// BUG FIXED 2026-09-20: this server's weapon_give() had NO limit at all, so
// wall buys stacked without bound.  That is the reported "3 guns without Mule
// Kick": the box path swapped correctly but the wall path never took anything
// away, so start pistol + wall buy + box pull = three.
//
// Mule Kick in CoDOL: the localized name DOES ship
// (&"ZOMBIE_PERK_ADDITIONALPRIMARYWEAPON", MEASURED in
// docs/zone_assets/ALL_localize.txt), and this tree already sells the machine
// through _zombiemode_perks::perk_cost/perk_bottle.  The specialty STRING
// "specialty_additionalprimaryweapon" appears nowhere in src/** or in the
// shipped mp rawfiles (MEASURED), so if this server's setPerk does not know
// it, hasPerk returns false and the limit stays at the base two -- which is
// the correct conservative behaviour and still fixes the reported bug.
player_weapon_limit()
{
	if ( self hasPerk( "specialty_additionalprimaryweapon" ) )
		return 3;

	// The additional-primary perk pop (modAdditionalPrimary).
	if ( is_true( self.perkpop_extra_primary ) )
		return 3;

	return 2;
}

// T5 :2389-2412.  Returns after making room, if room was needed.
//
// getWeaponsListPrimaries() covers only the primary slots, so placeable mines,
// grenades and other offhands are excluded by the engine rather than by the
// is_placeable_mine()/is_equipment()/is_offhand_weapon() guards T5 needs --
// none of which exist in this tree (MEASURED).
enforce_weapon_limit( new_weapon, from_box )
{
	// The carried knife is selectable, but never consumes a gun purchase slot.
	owned = self getWeaponsListPrimaries();
	primaries = [];
	foreach ( weapon in owned )
	{
		if ( WeaponType( weapon ) != "melee" )
			primaries[ primaries.size ] = weapon;
	}

	if ( !isDefined( primaries ) )
		return;

	// Buying a weapon already held is a re-buy, not a new slot.
	for ( i = 0; i < primaries.size; i++ )
	{
		if ( primaries[ i ] == new_weapon )
		{
			if ( is_true( from_box ) )
				self maps\mp\gametypes\_zombiemode_box_return::remember_weapon( new_weapon, new_weapon );
			return;
		}
	}

	if ( primaries.size < self player_weapon_limit() )
	{
		if ( is_true( from_box ) )
			self maps\mp\gametypes\_zombiemode_box_return::remember_weapon( new_weapon, undefined );
		return;
	}

	// T5 drops whatever is in hand.  It does NOT spare the starting pistol:
	// T5 :2404 records last_pistol_swap for m1911_zm and takes it anyway, and
	// sparing it unconditionally would reintroduce the stacking bug whenever
	// the pistol is the held weapon.
	current = self getCurrentWeapon();

	if ( isDefined( current ) && ( current == "none" || current == new_weapon ) )
		current = undefined;

	// The held weapon can be an offhand mid-throw, in which case it is not in
	// the primaries list and taking it would free no slot.  Fall back to the
	// first primary that is not the weapon being bought.
	if ( isDefined( current ) )
	{
		held_is_primary = false;
		for ( i = 0; i < primaries.size; i++ )
		{
			if ( primaries[ i ] == current )
				held_is_primary = true;
		}

		if ( !held_is_primary )
			current = undefined;
	}

	if ( !isDefined( current ) )
	{
		for ( i = 0; i < primaries.size; i++ )
		{
			if ( primaries[ i ] == new_weapon )
				continue;

			current = primaries[ i ];
			break;
		}
	}

	if ( isDefined( current ) )
	{
		if ( is_true( from_box ) )
			self maps\mp\gametypes\_zombiemode_box_return::remember_weapon( new_weapon, current );
		self takeWeapon( current );
	}
}

// T5 :2365, plus the ammo top-up branch of :2649.
weapon_give( weapon_name, from_box )
{
	new_box_draw = is_true( from_box );
	if ( !isDefined( from_box ) )
		from_box = self hasWeapon( weapon_name ) && self is_box_ammo_restricted( weapon_name );
	// A box draw is a new acquisition, including a previously exhausted item.
	// Protect other carried box items without restoring this draw's old zero.
	protected_ammo = self capture_box_ammo( weapon_name );
	if ( !new_box_draw )
		protected_ammo = self capture_box_ammo();
	self enforce_weapon_limit( weapon_name, from_box );

	self giveWeapon( weapon_name );
	self giveMaxAmmo( weapon_name );
	self restore_box_ammo( protected_ammo );
	self set_box_ammo_source( weapon_name, from_box );
	self switchToWeapon( weapon_name );
}

// Source belongs to the acquired item, not to every recipe in the box pool.
// Alternate modes share the same purchase and must keep the same restriction.
set_box_ammo_source( weapon, from_box )
{
	if ( !isDefined( self.zm_box_ammo_weapons ) )
		self.zm_box_ammo_weapons = [];
	self.zm_box_ammo_weapons[ weapon ] = is_true( from_box );
	alternate = weaponAltWeaponName( weapon );
	if ( isDefined( alternate ) && alternate != "none" )
		self.zm_box_ammo_weapons[ alternate ] = is_true( from_box );
}

is_box_ammo_restricted( weapon )
{
	return isDefined( self.zm_box_ammo_weapons ) &&
		is_true( self.zm_box_ammo_weapons[ weapon ] );
}

// Native definitions can share clip/reserve pools with an eligible gun.
// Snapshot before a refill and restore after all eligible grants so
// neither that alias nor an alternate mode can refill a box-acquired item.
capture_box_ammo( acquired_weapon )
{
	snapshot = [];
	if ( !isDefined( self.zm_box_ammo_weapons ) )
		return snapshot;
	keys = getArrayKeys( self.zm_box_ammo_weapons );
	acquired_alt = "none";
	if ( isDefined( acquired_weapon ) )
		acquired_alt = weaponAltWeaponName( acquired_weapon );
	foreach ( weapon in keys )
	{
		if ( isDefined( acquired_weapon ) && ( weapon == acquired_weapon || weapon == acquired_alt ) )
			continue;
		if ( !self is_box_ammo_restricted( weapon ) || !self hasWeapon( weapon ) )
			continue;
		ammo = spawnStruct();
		ammo.clip = self getWeaponAmmoClip( weapon );
		ammo.left = self getWeaponAmmoClip( weapon, "left" );
		ammo.stock = self getWeaponAmmoStock( weapon );
		snapshot[ weapon ] = ammo;
	}
	return snapshot;
}

restore_box_ammo( snapshot )
{
	keys = getArrayKeys( snapshot );
	foreach ( weapon in keys )
	{
		if ( !self hasWeapon( weapon ) )
			continue;
		ammo = snapshot[ weapon ];
		self setWeaponAmmoClip( weapon, ammo.clip );
		self setWeaponAmmoClip( weapon, ammo.left, "left" );
		self setWeaponAmmoStock( weapon, ammo.stock );
	}
}

// Pandora can change a weapon's recipe. A box item keeps its remaining
// ammunition and source rather than receiving the replacement's full load.
replace_weapon( weapon, replacement )
{
	from_box = self is_box_ammo_restricted( weapon );
	ammo = self maps\mp\gametypes\_zombiemode_upgrade::capture_ammo( weapon );
	alternate = weaponAltWeaponName( weapon );
	alt_ammo = undefined;
	if ( alternate != "none" )
		alt_ammo = self maps\mp\gametypes\_zombiemode_upgrade::capture_ammo( alternate );
	self takeWeapon( weapon );
	self weapon_give( replacement, from_box );
	if ( !from_box )
		return;
	self maps\mp\gametypes\_zombiemode_upgrade::restore_ammo( replacement, ammo );
	replacement_alt = weaponAltWeaponName( replacement );
	if ( alternate != "none" && replacement_alt != "none" )
		self maps\mp\gametypes\_zombiemode_upgrade::restore_ammo( replacement_alt, alt_ammo );
	self maps\mp\gametypes\_zombiemode_box_return::move_weapon( weapon, replacement );
}

ammo_give( weapon_name )
{
	if ( !self hasWeapon( weapon_name ) )
		return false;
	if ( self is_box_ammo_restricted( weapon_name ) )
		return false;

	if ( self getFractionMaxAmmo( weapon_name ) >= 1 )
		return false;

	stock = self getWeaponAmmoStock( weapon_name );
	protected_ammo = self capture_box_ammo();
	self giveMaxAmmo( weapon_name );
	self restore_box_ammo( protected_ammo );
	return self getWeaponAmmoStock( weapon_name ) > stock;
}

// The four retail maps author these use volumes separately from wall buys.
init_ammo_boxes()
{
	precacheString( &"MP_RELOADING" );
	precacheString( &"ZOMBIE_CRATE_AMMO_SHORT" );
	precacheString( &"ZOMBIE_CRATE_AMMO_FULL" );
	// Build164's mounted GBK prefix has two two-byte characters (press/hold).
	// Keep only "press" for the requested prompt; the timed hold is unchanged.
	// Resolve &&1 as the use binding and retain ##1 as the one-battery icon.
	hint = codol_localizedText( "ZOMBIE_CRATE_AMMO_REFILL" );
	if ( isDefined( hint ) && hint != "" && hint != "ZOMBIE_CRATE_AMMO_REFILL" )
	{
		// the retail string: drop its two leading two-byte characters and the spaces around them
		hint = getSubStr( hint, 0, 2 ) + getSubStr( hint, 4 );
		hint = strRepl( hint, " ", "" );
	}
	else
		hint = "Hold &&1 to refill ammo [Cost: ##1]";  // plain English keeps its spaces
	level.zm_ammo_box_hint = strRepl( hint, "&&1", "[{+activate}]" );
	level.zm_ammo_boxes = [];
	triggers = getEntArray( "trigger_use", "classname" );
	for ( i = 0; i < triggers.size; i++ )
		if ( isDefined( triggers[ i ].script_noteworthy ) &&
		     triggers[ i ].script_noteworthy == "ammobox_trigger" )
			level.zm_ammo_boxes[ level.zm_ammo_boxes.size ] = triggers[ i ];
	for ( i = 0; i < level.zm_ammo_boxes.size; i++ )
	{
		box = level.zm_ammo_boxes[ i ];
		box setCursorHint( "HINT_NOICON" );
		box setHintString( level.zm_ammo_box_hint );
		box thread ammo_box_think();
	}
	codolprintln( "CoDOL zm: ammo boxes ready " + level.zm_ammo_boxes.size );
}

register_backpack_weapon( weapon )
{
	if ( !codol_isWeaponPublished( weapon ) )
		return;
	register_backpack_ammo_weapon( weapon );
	// giveWeapon also grants the native alternate, but the profile contains
	// only the primary recipe. Register that exact published alternate too,
	// retaining its composed attachments and native ammo pools.
	alternate = weaponAltWeaponName( weapon );
	if ( alternate != "none" && alternate != weapon && codol_isWeaponPublished( alternate ) )
		register_backpack_ammo_weapon( alternate );
}

register_backpack_ammo_weapon( weapon )
{
	if ( is_weapon_included( weapon ) )
		return;
	// Use the existing generic refill tier, or the existing starter-pistol
	// tier. Backpack recipes never enter the mystery-box purchase pool.
	cost = 500;
	if ( weaponClass( weapon ) == "pistol" )
		cost = 250;
	// The profile getter already builds/publishes all native dependencies.
	// precacheItem is illegal after level initialization.
	store_zombie_weapon( weapon, undefined, codol_getWeaponBaseName( weapon ), 1000, cost, false );
}

ammo_box_cost()
{
	// One battery buys the entire carried inventory, regardless of the held gun.
	return int( 1000 * level.zombie_vars[ "battery_multiplier" ] );
}

try_ammo_box_refill( player )
{
	if ( level.gameEnded || !is_player_valid( player ) || player in_revive_trigger() )
		return false;
	cost = ammo_box_cost();
	if ( !isDefined( cost ) || cost <= 0 || !isDefined( player.zombieenergy ) || player.zombieenergy < cost )
		return false;
	if ( !player ammo_box_inventory_needs_refill() )
		return false;
	weapon_count = player refill_inventory_ammo();
	if ( weapon_count <= 0 )
		return false;
	player.zombieenergy -= cost;
	codolprintln( "CoDOL zm: ammo box refill inventory " + weapon_count + " energy " + cost );
	return true;
}

// Shared ammunition effect for paid boxes and the free team max-ammo pickup.
// Box-acquired items are finite across paid boxes, rewards and revives.
// Callers own eligibility, timing and payment.
refill_inventory_ammo()
{
	weapons = self getWeaponsListAll();
	if ( !isDefined( weapons ) )
		return 0;
	protected_ammo = self capture_box_ammo();
	before = [];
	for ( i = 0; i < weapons.size; i++ )
	{
		weapon = weapons[ i ];
		if ( self is_box_ammo_restricted( weapon ) )
			continue;
		before[ weapon ] = self maps\mp\gametypes\_zombiemode_upgrade::capture_ammo( weapon );
		clip_target = ammo_box_clip_target( weapon );
		if ( clip_target > 0 && self getWeaponAmmoClip( weapon ) < clip_target )
			self setWeaponAmmoClip( weapon, clip_target );
		if ( clip_target > 0 && self getWeaponAmmoClip( weapon, "left" ) < clip_target )
			self setWeaponAmmoClip( weapon, clip_target, "left" );
		self giveMaxAmmo( weapon );
	}
	self restore_box_ammo( protected_ammo );
	filled = 0;
	foreach ( weapon in getArrayKeys( before ) )
	{
		ammo = before[ weapon ];
		if ( self getWeaponAmmoClip( weapon ) > ammo.clip ||
		     self getWeaponAmmoClip( weapon, "left" ) > ammo.left ||
		     self getWeaponAmmoStock( weapon ) > ammo.stock )
			filled++;
	}
	return filled;
}

ammo_box_clip_target( weapon )
{
	// Published definitions include attachments, alternate modes and offhands.
	return weaponClipSize( weapon );
}

ammo_box_inventory_needs_refill()
{
	weapons = self getWeaponsListAll();
	for ( i = 0; i < weapons.size; i++ )
		if ( self ammo_box_needs_refill( weapons[ i ] ) )
			return true;
	return false;
}

ammo_box_needs_refill( weapon )
{
	if ( !self hasWeapon( weapon ) )
		return false;
	if ( self is_box_ammo_restricted( weapon ) )
		return false;
	if ( self getWeaponAmmoClip( weapon ) < ammo_box_clip_target( weapon ) ||
	     self getWeaponAmmoClip( weapon, "left" ) < ammo_box_clip_target( weapon ) )
		return true;
	// Clip-only offhands have no reserve pool. getFractionMaxAmmo reads that
	// unused pool and can report zero even when the throwable count is full.
	return !isWeaponClipOnly( weapon ) && self getFractionMaxAmmo( weapon ) < 1;
}

ammo_box_think()
{
	level endon( "end_game" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !is_player_valid( player ) || !player useButtonPressed() ||
		     is_true( player.zm_ammo_refilling ) )
			continue;
		cost = ammo_box_cost();
		if ( !isDefined( cost ) || cost <= 0 )
			continue;
		if ( !player ammo_box_inventory_needs_refill() )
		{
			player iPrintLn( &"ZOMBIE_CRATE_AMMO_FULL" );
			continue;
		}
		if ( !isDefined( player.zombieenergy ) || player.zombieenergy < cost )
		{
			player iPrintLn( &"ZOMBIE_CRATE_AMMO_SHORT" );
			player play_sound_on_ent( "no_purchase" );
			continue;
		}
		player thread ammo_box_hold( self );
	}
}

ammo_box_can_hold( box, weapon )
{
	if ( level.gameEnded || !is_player_valid( self ) || !isDefined( box ) )
		return false;
	if ( !self useButtonPressed() || !self isTouching( box ) ||
	     self in_revive_trigger() || self getCurrentWeapon() != weapon )
		return false;
	cost = ammo_box_cost();
	return isDefined( cost ) && cost > 0 && isDefined( self.zombieenergy ) && self.zombieenergy >= cost &&
	       self ammo_box_inventory_needs_refill();
}

ammo_box_hold( box )
{
	self endon( "disconnect" );
	weapon = self getCurrentWeapon();
	if ( is_true( self.zm_ammo_refilling ) || !self ammo_box_can_hold( box, weapon ) )
		return;
	self.zm_ammo_refilling = true;
	// Keep the ammo hold HUD centered below the crosshair (480-unit HUD space).
	self.zm_ammo_bar = self maps\mp\gametypes\_zombiemode_laststand::revive_bar_create( 94 );
	self.zm_ammo_text = self maps\mp\gametypes\_zombiemode_laststand::revive_text_create( 80, &"MP_RELOADING" );
	self.zm_ammo_bar maps\mp\gametypes\_zombiemode_laststand::revive_bar_fill( 0, 1, 2 );

	// Use elapsed engine time so a slow frame cannot shorten the hold.
	start = getTime();
	completed = false;
	while ( self ammo_box_can_hold( box, weapon ) )
	{
		if ( getTime() - start >= 2000 )
		{
			completed = true;
			break;
		}
		wait( 0.05 );
	}
	self.zm_ammo_bar maps\mp\gametypes\_zombiemode_laststand::revive_bar_destroy();
	if ( isDefined( self.zm_ammo_text ) )
		self.zm_ammo_text destroy();
	self.zm_ammo_bar = undefined;
	self.zm_ammo_text = undefined;
	self.zm_ammo_refilling = false;
	if ( completed && box try_ammo_box_refill( self ) )
		self play_sound_on_ent( "purchase" );
}

// ==========================================================================
// WALL BUYS -- T5 :356 init_weapon_upgrade, :2649 weapon_spawn_think.
// ==========================================================================

init_weapon_upgrade()
{
	weapon_spawns = getEntArray( "weapon_upgrade", "targetname" );

	for ( i = 0; i < weapon_spawns.size; i++ )
	{
		trig = weapon_spawns[ i ];

		if ( !isDefined( trig.zombie_weapon_upgrade ) )
			continue;

		// codoMP_319: the map names 1.1.1.13 / T5 guns
		trig.zombie_weapon_upgrade = zm319_weapon( trig.zombie_weapon_upgrade );

		if ( !is_weapon_included( trig.zombie_weapon_upgrade ) )
		{
			// The wall names a weapon that is in no mounted zone.  T5 would
			// AssertEx; here the wall is left inert rather than ending the
			// match, and it is reported by name.
			codolprintln( "CoDOL zm: wall buy names unknown weapon " + trig.zombie_weapon_upgrade + "\n" );
			continue;
		}

		trig thread weapon_spawn_think();
	}

	codolprintln( "CoDOL zm: " + weapon_spawns.size + " wall buys\n" );
}

// T5 :2649, solo purse, minus the hacker/fire-sale/collector branches.
weapon_spawn_think()
{
	weapon_name = self.zombie_weapon_upgrade;
	cost = get_weapon_cost( weapon_name );
	ammo_cost = get_ammo_cost( weapon_name );

	self setCursorHint( "HINT_NOICON" );
	self setHintString( &"ZOMBIE_WEAPONCOSTAMMO", cost, get_ammo_cost( weapon_name ) );

	self.first_time_triggered = false;

	for ( ;; )
	{
		self waittill( "trigger", player );

		if ( !isDefined( player ) || !isPlayer( player ) )
			continue;

		if ( !is_player_valid( player ) )
		{
			wait( 0.1 );
			continue;
		}

		if ( !player useButtonPressed() )
			continue;

		if ( player in_revive_trigger() )
			continue;

		if ( !player has_weapon_or_upgrade( weapon_name ) )
		{
			if ( player.score < cost )
			{
				self play_sound_on_ent( "no_purchase" );
				wait( 0.5 );
				continue;
			}

			if ( self.first_time_triggered == false )
			{
				model = getEnt( self.target, "targetname" );
				if ( isDefined( model ) )
					model thread weapon_show();
				self.first_time_triggered = true;
				self setHintString( &"ZOMBIE_WEAPONCOSTAMMO", cost, ammo_cost );
			}

			player maps\mp\gametypes\_zombiemode_score::minus_to_player_score( cost );
			player weapon_give( weapon_name );
			// CHALLENGE_ZM_WALLWEAPONS "buy &&1 wall weapons"; ammo is not one.
			player maps\mp\gametypes\_zombiemode_challenges::zm_challenge_inc( "zm_wallweapons" );
			player play_sound_on_ent( "purchase" );
			wait( 0.5 );
			continue;
		}

		// Owns it: sell ammo.  T5's rule -- an upgraded weapon's refill is
		// 4500, the base weapon's is its own ammo_cost.
		refill_cost = ammo_cost;
		refill_name = weapon_name;
		if ( player has_upgrade( weapon_name ) )
		{
			refill_cost = 4500;
			refill_name = get_upgrade_name( weapon_name );
		}

		if ( player.score < refill_cost )
		{
			self play_sound_on_ent( "no_purchase" );
			wait( 0.5 );
			continue;
		}

		if ( player ammo_give( refill_name ) )
		{
			player maps\mp\gametypes\_zombiemode_score::minus_to_player_score( refill_cost );
			player play_sound_on_ent( "purchase" );
		}

		wait( 0.5 );
	}
}

// T5 :2798.  The wall weapon model appears once, the first time the wall is
// bought.  T5 also rotates it to face the buyer; the map already authored the
// angles, so only the reveal is kept.
weapon_show()
{
	self show();
	self play_sound_on_ent( "weapon_show" );
}

// ==========================================================================
// MYSTERY BOX -- T5 :793, :945, :1057, :1742-:1784, :1951, :2365.
// ==========================================================================

// The server-side localized lookup hands back the bare key when it cannot find the
// entry (seen live as ZOMBIE_RANDOM_WEAPON_950 on the box), so fall back to the English text.
zm_localized( key, fallback )
{
	text = codol_localizedText( key );
	if ( !isDefined( text ) || text == "" || text == key )
		return fallback;
	return text;
}

// T5 :793.
treasure_chest_init()
{
	flag_init( "chest_has_been_used" );
	level._effect[ "treasure_box" ] = loadfx( "zombie/treasure_box2" );
	// Keep the original one-battery icon markup and resolve the use-key bind.
	level.chest_buy_hint = strRepl( zm_localized( "ZOMBIE_RANDOM_WEAPON_950", "Press &&1 to buy a random weapon [Cost: 950]" ), "&&1", "[{+activate}]" );
	level.chest_grab_hint = strRepl( zm_localized( "ZOMBIE_TRADE_WEAPON", "Press [{+activate}] to pick up &&1" ), "&&1", "" );

	level.chests = getEntArray( "treasure_chest_use", "targetname" );

	if ( level.chests.size < 1 )
	{
		codolprintln( "CoDOL zm: no treasure_chest_use on this map; no mystery box\n" );
		return;
	}

	for ( i = 0; i < level.chests.size; i++ )
	{
		level.chests[ i ] get_chest_pieces();

		level.chests[ i ].zombie_cost = 1;
	}

	flag_init( "moving_chest_enabled" );
	flag_init( "moving_chest_now" );

	level.chest_moves = 0;
	level.chest_index = 0;
	level.chest_accessed = 0;

	// T5 :829.  More than one spot: one is live and the teddy bear moves it.
	if ( level.chests.size > 1 )
	{
		precacheModel( "zombie_teddybear" );
		flag_set( "moving_chest_enabled" );
		level.chests = array_randomize( level.chests );
		init_starting_chest_location();
	}
	else
	{
		// T5 leaves a single box alone; its rubble (a tag_origin on the
		// shipped single-box maps) belongs hidden while the box is there.
		level.chests[ 0 ] hide_rubble();
		level.chests[ 0 ].hidden = false;
	}

	array_thread_1( level.chests, ::treasure_chest_think );
	level thread treasure_chest_end();
	level thread maps\mp\gametypes\_zombiemode_boxtest::init();

	codolprintln( "CoDOL zm: " + level.chests.size + " mystery box location(s)\n" );
}

// T5 :850, the semi-random branch: the list is already shuffled, the first
// spot marked start_chest is live and every other spot is hidden.
init_starting_chest_location()
{
	level.chest_index = -1;

	for ( i = 0; i < level.chests.size; i++ )
	{
		chest = level.chests[ i ];
		if ( level.chest_index < 0 && isDefined( chest.script_noteworthy ) && isSubStr( chest.script_noteworthy, "start_chest" ) )
		{
			level.chest_index = i;
			continue;
		}
		chest hide_chest();
		chest show_rubble();
	}

	// A map with no start_chest spot: T5 would leave every spot hidden.  Keep
	// the box usable by opening the first (already shuffled) spot instead.
	if ( level.chest_index < 0 )
	{
		level.chest_index = 0;
		level.chests[ 0 ] show_chest();
	}

	level.chests[ level.chest_index ] hide_rubble();
	level.chests[ level.chest_index ].hidden = false;
}

// T5 :902,:921.  Rubble is what is visible where the box is not.
hide_rubble()
{
	if ( !isDefined( self.chest_rubble ) )
		return;
	for ( i = 0; i < self.chest_rubble.size; i++ )
		self.chest_rubble[ i ] hide();
}

show_rubble()
{
	if ( !isDefined( self.chest_rubble ) )
		return;
	for ( i = 0; i < self.chest_rubble.size; i++ )
		self.chest_rubble[ i ] show();
}

// T5 :984,:1005.  self is the use trigger.
show_chest()
{
	if ( !is_true( self.hidden ) )
		return;

	self enable_trigger();
	if ( isDefined( self.chest_lid ) )
		self.chest_lid show();
	if ( isDefined( self.chest_box ) )
		self.chest_box show();

	if ( isDefined( self.chest_lid ) )
		playSoundAtPosition( "zmb_couch_slam", self.chest_lid.origin );

	self.hidden = false;
}

hide_chest()
{
	self treasure_chest_stop_fx();
	self disable_trigger();
	if ( isDefined( self.chest_lid ) )
		self.chest_lid hide();
	if ( isDefined( self.chest_box ) )
		self.chest_box hide();

	self.hidden = true;
}

// The spot a player may use right now: the live one, or one a fire sale
// opened (T5 :1291 tests the same two cases before re-enabling).
is_live_chest()
{
	if ( level.chests[ level.chest_index ] == self )
		return true;
	return is_true( self.fire_sale_temp );
}

// T5 :945.  use trigger -> chest_lid -> chest_origin -> chest_box.
get_chest_pieces()
{
	if ( isDefined( self.target ) )
		self.chest_lid = getEnt( self.target, "targetname" );

	if ( isDefined( self.chest_lid ) && isDefined( self.chest_lid.target ) )
		self.chest_origin = getEnt( self.chest_lid.target, "targetname" );

	if ( isDefined( self.chest_origin ) && isDefined( self.chest_origin.target ) )
		self.chest_box = getEnt( self.chest_origin.target, "targetname" );

	// T5 :955.  This VM's filtered getEntArray takes native ent fields only
	// (script_noteworthy is a dynamic key), so walk the entities once.  The
	// 100-unit radius is T5's "temp hax to separate multiple instances": two
	// spots can share one noteworthy.
	self.chest_rubble = [];
	if ( !isDefined( self.script_noteworthy ) )
		return;
	rubble_name = self.script_noteworthy + "_rubble";
	ents = getEntArray();
	for ( i = 0; i < ents.size; i++ )
	{
		if ( !isDefined( ents[ i ].script_noteworthy ) || ents[ i ].script_noteworthy != rubble_name )
			continue;
		if ( distanceSquared( self.origin, ents[ i ].origin ) < 10000 )
			self.chest_rubble[ self.chest_rubble.size ] = ents[ i ];
	}
}

// T5 :1752,:1763.  RotateRoll, not an animation.
treasure_chest_lid_open()
{
	self rotateRoll( 105, 0.5, 0.25 );
	play_sound_at_pos( "open_chest", self.origin );
}

treasure_chest_lid_close()
{
	self rotateRoll( -105, 0.5, 0.25 );
	play_sound_at_pos( "close_chest", self.origin );
}

// T5 :1742.
treasure_chest_timeout()
{
	self endon( "user_grabbed_weapon" );
	self endon( "kill_chest_think" );
	wait( 10 );
	self notify( "stop_chest_hover" );
	if ( isDefined( self.weapon_model ) && isDefined( self.chest_origin ) )
		self.weapon_model moveTo( self.chest_origin.origin, 2 );
	wait( 2 );
	self notify( "trigger", level );
}

// T5 :1774,:1784.
treasure_chest_ChooseRandomWeapon()
{
	keys = getArrayKeys( level.zombie_box_rewards );
	if ( keys.size == 0 )
		return undefined;
	return keys[ randomInt( keys.size ) ];
}

treasure_chest_ChooseWeightedRandomWeapon( player )
{
	keys = getArrayKeys( level.zombie_box_rewards );

	filtered = [];
	pool_size = 0;
	owned_names = "";
	for ( i = 0; i < keys.size; i++ )
	{
		pool_size++;
		if ( isDefined( player ) && is_player_valid( player ) && treasure_chest_reward_owned( player, keys[ i ] ) )
		{
			owned_names += keys[ i ] + " ";
			continue;
		}

		filtered[ filtered.size ] = keys[ i ];
	}

	// T5 falls back to the unfiltered set when the player owns everything the
	// box can give.
	if ( filtered.size < 1 )
	{
		for ( i = 0; i < keys.size; i++ )
		{
			filtered[ filtered.size ] = keys[ i ];
		}
	}

	if ( filtered.size < 1 )
	{
		codolprintln( "CoDOL zm box draw: pool=0 eligible=0; refund required" );
		return undefined;
	}

	choice = randomInt( filtered.size );
	codolprintln( "CoDOL zm box draw: pool=" + pool_size + " eligible=" + filtered.size +
		" owned=[" + owned_names + "] index=" + choice + " weapon=" + filtered[ choice ] );
	return filtered[ choice ];
}

// CoDOL charges one battery, including temporary fire-sale boxes. One visible
// battery is int(1000 * battery_multiplier) units of the native energy field.
treasure_chest_cost()
{
	return self.zombie_cost;
}

treasure_chest_energy_cost()
{
	return self treasure_chest_cost() * int( 1000 * level.zombie_vars[ "battery_multiplier" ] );
}

treasure_chest_refund_energy( amount )
{
	capacity = maps\mp\gametypes\_zombiemode_rules::battery_energy_capacity();
	energy = self.zombieenergy + amount;
	if ( energy > capacity )
		energy = capacity;
	self.zombieenergy = energy;
}

treasure_chest_set_cost_hint()
{
	cost = self treasure_chest_cost();
	self setHintString( level.chest_buy_hint );
	self.chest_hint_cost = cost;
}

treasure_chest_start_fx()
{
	self treasure_chest_stop_fx();
	if ( !isDefined( self.chest_origin ) )
		return;

	// A visible model carries the loop in snapshots; a use trigger does not.
	if ( isDefined( self.chest_box ) )
	{
		self.chest_box playLoopSound( "zmb_box_lp" );
		// The streamed machinery loop does not contain the music-box roll.
		self.chest_box playSound( level.zombie_sounds[ "chest_music" ] );
	}
	// treasure_box2 emits along local +X; its long edge is local Z.
	// Mount the default upward FX frame on the visible box: emit through
	// the lid and keep the long edge along the box, including pitch/roll.
	angles = self.chest_origin.angles;
	origin = self.chest_origin.origin;
	if ( isDefined( self.chest_box ) )
	{
		angles = self.chest_box.angles;
		// The weapon helper can sit above/off-center from the cavity. The FX
		// already emits 5..20 units above the model's bottom-center origin.
		origin = self.chest_box.origin;
	}
	self.chest_fx = spawnFx( level._effect[ "treasure_box" ], origin,
		anglesToUp( angles ), anglesToForward( angles ) * -1 );
	triggerFx( self.chest_fx );
}

treasure_chest_stop_fx()
{
	self notify( "stop_chest_hover" );
	self treasure_chest_stop_roll_sound();
	if ( isDefined( self.chest_fx ) )
		self.chest_fx delete();
	self.chest_fx = undefined;
}

treasure_chest_stop_roll_sound()
{
	if ( isDefined( self.chest_box ) )
		self.chest_box stopLoopSound();
	// zmb_music_box is a one-shot. Let its tail finish through selection and
	// pickup instead of sending stopSounds with the machinery-loop stop.
}

treasure_chest_weapon_hover()
{
	self endon( "stop_chest_hover" );
	self endon( "kill_chest_think" );
	origin = self.chest_origin.origin + ( 0, 0, 40 );
	for ( ;; )
	{
		self.weapon_model moveTo( origin + ( 0, 0, 4 ), 0.75, 0.25, 0.25 );
		wait( 0.75 );
		self.weapon_model moveTo( origin, 0.75, 0.25, 0.25 );
		wait( 0.75 );
	}
}

treasure_chest_end()
{
	level waittill( "end_game" );
	for ( i = 0; i < level.chests.size; i++ )
	{
		level.chests[ i ] notify( "kill_chest_think" );
		level.chests[ i ] treasure_chest_stop_fx();
		if ( isDefined( level.chests[ i ].chest_box ) )
			level.chests[ i ].chest_box stopSounds();
		if ( isDefined( level.chests[ i ].weapon_model ) )
		{
			level.chests[ i ].weapon_model delete();
			level.chests[ i ].weapon_model = undefined;
		}
	}
}

// Keep the purchase label separate from the offered weapon's pickup label.
treasure_chest_cost_hint()
{
	self endon( "kill_chest_think" );

	for ( ;; )
	{
		cost = self treasure_chest_cost();
		if ( !is_true( self._box_open ) &&
			( !isDefined( self.chest_hint_cost ) || cost != self.chest_hint_cost ) )
			self treasure_chest_set_cost_hint();

		wait( 0.5 );
	}
}

treasure_chest_think()
{
	self endon( "kill_chest_think" );

	self setCursorHint( "HINT_NOICON" );
	self thread treasure_chest_cost_hint();

	for ( ;; )
	{
		user = undefined;
		user_energy_cost = 0;
		paid_by_fire_sale = false;

		for ( ;; )
		{
			self waittill( "trigger", who );

			if ( !isDefined( who ) || !isPlayer( who ) )
				continue;

			if ( !is_player_valid( who ) )
			{
				wait( 0.1 );
				continue;
			}

			if ( !who useButtonPressed() )
				continue;

			if ( who in_revive_trigger() )
			{
				wait( 0.1 );
				continue;
			}

			// codol_boxtest: a developer test client (_zombiemode_boxtest.gsc)
			// carries no weapon in hand.
			if ( who getCurrentWeapon() == "none" && !is_true( who.codol_boxtest ) )
			{
				wait( 0.1 );
				continue;
			}

			energy_cost = self treasure_chest_energy_cost();

			if ( !isDefined( who.zombieenergy ) || who.zombieenergy < energy_cost )
			{
				who play_sound_on_ent( "no_purchase" );
				wait( 0.5 );
				continue;
			}

			who.zombieenergy -= energy_cost;
			user = who;
			user_energy_cost = energy_cost;
			paid_by_fire_sale = is_true( level.zombie_vars[ "zombie_powerup_fire_sale_on" ] );
			break;
		}

		flag_set( "chest_has_been_used" );
		self._box_open = true;
		user play_sound_on_ent( "purchase" );

		if ( isDefined( self.chest_lid ) )
			self.chest_lid thread treasure_chest_lid_open();

		self disable_trigger();
		self treasure_chest_start_fx();

		weapon = self treasure_chest_weapon_spawn( user );
		self treasure_chest_stop_roll_sound();

		if ( is_true( self.chest_moving ) )
		{
			// Refund the battery before moving. This spot remains disabled
			// until a later move or a fire sale shows it again.
			if ( isDefined( user ) )
				user treasure_chest_refund_energy( user_energy_cost );
			self treasure_chest_move();
			self._box_open = false;
			continue;
		}

		if ( !isDefined( weapon ) )
		{
			self treasure_chest_stop_fx();
			if ( isDefined( self.weapon_model ) )
			{
				self.weapon_model delete();
				self.weapon_model = undefined;
			}
			// Return only the charged energy; purchase points are untouched.
			if ( isDefined( user ) )
				user treasure_chest_refund_energy( user_energy_cost );
			if ( isDefined( self.chest_lid ) )
				self.chest_lid thread treasure_chest_lid_close();
			self._box_open = false;
			if ( self is_live_chest() )
				self enable_trigger();
			continue;
		}

		self.grabbed_weapon = weapon;
		if ( isDefined( self.weapon_model ) )
		{
			play_sound_at_pos( "chest_select", self.weapon_model.origin );
			self thread treasure_chest_weapon_hover();
		}
		self setHintString( level.chest_grab_hint );
		self enable_trigger();
		self thread treasure_chest_timeout();

		for ( ;; )
		{
			self waittill( "trigger", grabber );

			if ( grabber == level )
			{
				// timed out
				break;
			}

			if ( !isDefined( grabber ) || grabber != user )
				continue;

			if ( !is_player_valid( user ) )
				break;

			if ( !user useButtonPressed() )
				continue;

			self notify( "user_grabbed_weapon" );
			user treasure_chest_give_weapon( weapon );
			user play_sound_on_ent( "weapon_show" );
			// CHALLENGE_ZM_CRATEWEAPONS "buy &&1 items from the mystery box":
			// counted when the bought item is taken.
			user maps\mp\gametypes\_zombiemode_challenges::zm_challenge_inc( "zm_crateweapons" );
			break;
		}

		// T5 :1252: every finished pull counts toward the teddy bear, taken
		// or timed out, except one a fire sale paid for.
		if ( !is_true( paid_by_fire_sale ) )
			level.chest_accessed++;

		self disable_trigger();
		self treasure_chest_stop_fx();

		if ( isDefined( self.weapon_model ) )
		{
			self.weapon_model delete();
			self.weapon_model = undefined;
		}

		if ( isDefined( self.chest_lid ) )
			self.chest_lid thread treasure_chest_lid_close();

		self treasure_chest_set_cost_hint();

		// T5 :1291: only the live spot (or one a fire sale opened) comes back.
		wait( 3 );
		if ( self is_live_chest() )
			self enable_trigger();
		self._box_open = false;
	}
}

// T5 :1951.  The 40-cycle roll, slowing down as it goes, then the weapon
// floating above the box.  Returns the weapon it landed on.
treasure_chest_weapon_spawn( player )
{
	if ( !isDefined( self.chest_origin ) )
		return treasure_chest_ChooseWeightedRandomWeapon( player );

	origin = self.chest_origin.origin;
	angles = self.chest_origin.angles;
	if ( !isDefined( angles ) )
		angles = ( 0, 0, 0 );

	if ( !isDefined( self.weapon_model ) )
	{
		self.weapon_model = spawn( "script_model", origin );
		self.weapon_model.angles = angles + ( 0, 90, 0 );
	}
	self.weapon_model moveTo( origin + ( 0, 0, 40 ), 4 );

	rand = undefined;
	number_cycles = 40;

	for ( i = 0; i < number_cycles; i++ )
	{
		if ( i < 20 )
			wait( 0.05 );
		else if ( i < 30 )
			wait( 0.1 );
		else if ( i < 35 )
			wait( 0.2 );
		else if ( i < 38 )
			wait( 0.3 );
		else
			wait( 0.05 );

		if ( i + 1 < number_cycles )
			rand = treasure_chest_ChooseRandomWeapon();
		else
			rand = treasure_chest_ChooseWeightedRandomWeapon( player );

		if ( !isDefined( rand ) )
			continue;

		modelname = treasure_chest_reward_model( rand );
		if ( isDefined( modelname ) && modelname != "" )
		{
			self.weapon_model setModel( modelname );
			play_sound_at_pos( "chest_cycle", self.weapon_model.origin );
		}

		if ( i + 1 == number_cycles )
		{
			modeltext = "<none>";
			if ( isDefined( modelname ) && modelname != "" )
				modeltext = modelname;
			codolprintln( "CoDOL zm box final weapon=" + rand + " model=" + modeltext );
		}
	}

	if ( self treasure_chest_joker_roll() )
	{
		// T5 :2132.  The teddy bear replaces the weapon, facing the box.
		self.weapon_model setModel( "zombie_teddybear" );
		self.weapon_model.angles = angles;
		self.chest_moving = true;
		flag_set( "moving_chest_now" );
		level.chest_accessed = 0;
		level.chest_moves++;
		codolprintln( "CoDOL zm box: teddy bear, the box moves (move " + level.chest_moves + ")" );
		return undefined;
	}

	return rand;
}

// T5 :2042-:2128, the chance of the joker, on the box that was just rolled.
// Never on a single-box map (T5: magic_chest_movable is not set there and
// moving_chest_enabled is not set either), never during a fire sale.
treasure_chest_joker_roll()
{
	if ( !flag( "moving_chest_enabled" ) || level.chests.size < 2 )
		return false;

	if ( is_true( level.zombie_vars[ "zombie_powerup_fire_sale_on" ] ) || is_true( self.fire_sale_temp ) )
		return false;

	random = randomInt( 100 );

	if ( !isDefined( level.chest_min_move_usage ) )
		level.chest_min_move_usage = 4;

	if ( level.chest_accessed < level.chest_min_move_usage )
		return false;

	chance_of_joker = level.chest_accessed + 20;

	// The 8th pull moves a box that has never moved.
	if ( level.chest_moves == 0 && level.chest_accessed >= 8 )
		chance_of_joker = 100;

	// Pulls 4 through 7: 15%.
	if ( level.chest_accessed >= 4 && level.chest_accessed < 8 )
	{
		if ( random < 15 )
			chance_of_joker = 100;
		else
			chance_of_joker = -1;
	}

	// After the first move: 30% for pulls 8 through 12, then 50%.
	if ( level.chest_moves > 0 )
	{
		if ( level.chest_accessed >= 8 && level.chest_accessed < 13 )
		{
			if ( random < 30 )
				chance_of_joker = 100;
			else
				chance_of_joker = -1;
		}

		if ( level.chest_accessed >= 13 )
		{
			if ( random < 50 )
				chance_of_joker = 100;
			else
				chance_of_joker = -1;
		}
	}

	return chance_of_joker > random;
}

// T5 :1428.  A spot whose noteworthy names this move ("move<n>...") wins;
// otherwise the next spot in the shuffled list, reshuffling at the end
// without landing on the spot the box just left.
default_box_move_logic()
{
	index = -1;
	for ( i = 0; i < level.chests.size; i++ )
	{
		if ( isDefined( level.chests[ i ].script_noteworthy ) &&
			isSubStr( level.chests[ i ].script_noteworthy, "move" + ( level.chest_moves + 1 ) ) &&
			i != level.chest_index )
		{
			index = i;
			break;
		}
	}

	if ( index != -1 )
		level.chest_index = index;
	else
		level.chest_index++;

	if ( level.chest_index >= level.chests.size )
	{
		left = level.chests[ level.chest_index - 1 ];
		level.chest_index = 0;
		level.chests = array_randomize( level.chests );
		if ( level.chests[ level.chest_index ] == left )
			level.chest_index++;
	}
}

// T5 :1489 treasure_chest_move, plus the fly-away half of :2140.  self is
// the use trigger of the box that rolled the teddy bear.  Returns once the
// box is live at its next spot.
treasure_chest_move()
{
	// The bear rises out of the box and leaves (T5 :2143-:2150).
	wait( 0.5 );
	if ( isDefined( self.chest_origin ) )
		playSoundAtPosition( "zmb_vox_ann_magicbox", self.chest_origin.origin );
	wait( 2 );

	if ( isDefined( self.weapon_model ) )
	{
		self.weapon_model moveZ( 500, 4, 3 );
		self.weapon_model waittill( "movedone" );
		self.weapon_model delete();
		self.weapon_model = undefined;
	}

	if ( isDefined( self.chest_lid ) )
		self.chest_lid thread treasure_chest_lid_close();

	self hide_chest();

	// The box itself lifts, shakes and vanishes: stand-in copies of the lid
	// and the base, linked to one mover, exactly as T5 does it.
	fake_pieces = [];
	if ( isDefined( self.chest_lid ) && isDefined( self.chest_lid.model ) && self.chest_lid.model != "" )
	{
		piece = spawn( "script_model", self.chest_lid.origin );
		piece.angles = self.chest_lid.angles;
		piece setModel( self.chest_lid.model );
		fake_pieces[ fake_pieces.size ] = piece;
	}
	if ( isDefined( self.chest_box ) && isDefined( self.chest_box.model ) && self.chest_box.model != "" )
	{
		piece = spawn( "script_model", self.chest_box.origin );
		piece.angles = self.chest_box.angles;
		piece setModel( self.chest_box.model );
		fake_pieces[ fake_pieces.size ] = piece;
	}

	if ( fake_pieces.size > 0 )
	{
		anchor = spawn( "script_origin", fake_pieces[ 0 ].origin );
		anchor playSound( "zmb_box_move" );
		for ( i = 0; i < fake_pieces.size; i++ )
			fake_pieces[ i ] linkTo( anchor );

		anchor moveTo( anchor.origin + ( 0, 0, 50 ), 5 );

		// T5 :1528: shake across the box, perpendicular to lid -> base.
		direction = ( 0, 1, 0 );
		if ( isDefined( self.chest_box ) && isDefined( self.chest_lid ) )
		{
			direction = self.chest_box.origin - self.chest_lid.origin;
			direction = ( direction[ 1 ], direction[ 0 ], 0 );
			if ( direction[ 1 ] < 0 || ( direction[ 0 ] > 0 && direction[ 1 ] > 0 ) )
				direction = ( direction[ 0 ], direction[ 1 ] * -1, 0 );
			else if ( direction[ 0 ] < 0 )
				direction = ( direction[ 0 ] * -1, direction[ 1 ], 0 );
			if ( lengthSquared( direction ) < 0.0001 )
				direction = ( 0, 1, 0 );
		}
		anchor vibrate( direction, 10, 0.5, 5 );

		anchor waittill( "movedone" );

		playSoundAtPosition( "zmb_box_poof", anchor.origin );
		for ( i = 0; i < fake_pieces.size; i++ )
			fake_pieces[ i ] delete();
		anchor delete();
	}

	self show_rubble();
	self.chest_moving = undefined;

	// T5 :1585: 7 seconds, plus 5 more when no fire sale is running.
	post_selection_wait_duration = 7;
	if ( !is_true( level.zombie_vars[ "zombie_powerup_fire_sale_on" ] ) )
		post_selection_wait_duration += 5;

	default_box_move_logic();

	wait( post_selection_wait_duration );

	next = level.chests[ level.chest_index ];
	next.fire_sale_temp = undefined;
	next show_chest();
	next hide_rubble();
	flag_clear( "moving_chest_now" );
	codolprintln( "CoDOL zm box: the box is now at " + next.chest_lid.origin );
}

// _zombiemode_powerups (T5 :1414 toggle_fire_sale_on, :1468
// remove_temp_chest).  Every hidden spot opens at the sale price for the
// sale's duration; when it ends, each one closes (after its user is done)
// and its rubble comes back.  A spot that became the live one while the sale
// ran stays.
treasure_chest_fire_sale()
{
	if ( !isDefined( level.chests ) || level.chests.size < 2 )
		return;

	for ( i = 0; i < level.chests.size; i++ )
	{
		chest = level.chests[ i ];
		if ( i == level.chest_index || !is_true( chest.hidden ) || is_true( chest.chest_moving ) )
			continue;
		chest.fire_sale_temp = true;
		chest show_chest();
		chest hide_rubble();
	}

	level waittill( "fire_sale_off" );

	for ( i = 0; i < level.chests.size; i++ )
	{
		chest = level.chests[ i ];
		if ( !is_true( chest.fire_sale_temp ) )
			continue;
		chest thread treasure_chest_remove_temp();
	}
}

treasure_chest_remove_temp()
{
	while ( is_true( self._box_open ) )
		wait( 0.1 );

	self.fire_sale_temp = undefined;
	if ( level.chests[ level.chest_index ] == self )
		return;

	if ( isDefined( self.chest_lid ) )
		playSoundAtPosition( "zmb_couch_slam", self.chest_lid.origin );
	self hide_chest();
	self show_rubble();
}

// T5 :2365.  The box goes through the SAME limit rule as a wall buy -- in T5
// both call weapon_give().  The previous version open-coded a different rule
// here (always swap the held weapon, but never the starting pistol), which is
// why the two paths disagreed; with the wall path unbounded, that disagreement
// is what let three primaries accumulate.
treasure_chest_give_weapon( weapon_name )
{
	kind = level.zombie_box_rewards[ weapon_name ].kind;
	if ( kind == "melee" )
	{
		self maps\mp\gametypes\_zombiemode_melee::give_box_bowie();
		return;
	}
	if ( kind == "special" || kind == "trap" )
	{
		self maps\mp\gametypes\_zombiemode_equipment::give_box_equipment( weapon_name, kind );
		return;
	}
	if ( kind == "full_ammo" )
	{
		level maps\mp\gametypes\_zombiemode_powerups::full_ammo_powerup();
		self maps\mp\gametypes\_zombiemode_powerups::powerup_vo( "full_ammo" );
		return;
	}
	self weapon_give( weapon_name, true );
}
