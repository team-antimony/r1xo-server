// zarena core: callbacks, player spawn, and THE WAVE LOOP.
//
// The client contract this file serves (all offsets C1, image base 0x400000):
//
//   * g_gametype "zarena" sets the client's zarena boolean (case-insensitive
//     fixed-length compare, mutually exclusive with "zsurv").
//   * 0x315890 turns dvar 3440 (next-wave start, server absolute milliseconds
//     in level.time's domain) into the ZARENA_NEXT_WAVE_IN countdown.
//   * 0x315910 reads 3441 (current wave, 0 until the first one), 3442 (total
//     campaign waves), 3443 (wave-clear skill hint, 0/1) and 3444 (enemies
//     left in the wave, expected minus spawned plus alive).
//   * 0x317960 rebuilds the HudZombieArena frame only when the seven-slot
//     state block changed; each slot is {int16 entry; uint32 flags&0x0FFFFFFF}
//     fed from playerState+0x38E0, whose first uint16 is the player's first
//     skill id (1-bit delta + 16-bit value, read side caps at 32767).
//   * ui_zarena_skill_list_1..4 are the per-slot skill-selection config
//     strings this server publishes; byte[0] is the client number, byte[1] a
//     mode flag, then two-character pairs (tens digit 0, units 1..9) whose
//     value is a zarena_skills row id, at most seven pairs.
//
// SCOPE. Boot chain plus the wave/skill data contract: the dvars above are
// driven from the extracted wave tables, the four skill slots publish their
// empty state, and players spawn into the island. Zombie actor spawning, the
// five skill ladders, boss specials and random events are the follow-on
// workstream; until it lands the active wave holds its expected spawn count
// for the documented cadence duration and the HUD shows the real loop.

// Client-consumed wave dvars, named inline below (GSC has no preprocessor).
// Numeric names by design: the client registers them under their decimal
// string names and reads the synced integers:
//   3440 next-wave start, server absolute ms
//   3441 current wave (0 until the first one)
//   3442 total campaign waves
//   3443 wave-clear skill hint, 0/1
//   3444 enemies left in the wave

init()
{
	precacheShader( "black" );
	level.zarena_difficulty = 0;
	/* How many revive coins a player may SPEND per match. zm keeps the same
	 * cap in zombie_vars[ "zombie_token_limit" ] (99 in practice) and the panel
	 * reads it as the fourth ui_tok_info value; this tree has no
	 * zombie_vars container, so the number lives here. It is the spend cap, not
	 * an inventory: ownership comes from the player's own wallet. */
	level.zarena_revive_token_limit = 99;
	difficulty = getDvarInt( "g_difficulty" );
	if ( difficulty == 2 )
		level.zarena_difficulty = 2;

	level.zarena_waves = maps\mp\gametypes\_zarena_waves::table( level.zarena_difficulty );
	level.zarena_total_waves = maps\mp\gametypes\_zarena_waves::total_waves( level.zarena_difficulty );
	if ( level.zarena_total_waves < 1 )
	{
		// No table for this tier: publish an idle HUD rather than loop forever.
		codolprintln( "CoDOL zarena: no wave table for g_difficulty " + level.zarena_difficulty );
		level.zarena_waves = [];
		level.zarena_total_waves = 0;
	}

	level.zarena_current_wave = 0;
	level.zarena_wave_remaining = 0;
	level.zarena_skill_hint = 0;

	// 3440 and 3454 join the init registration: the connect-time push
	// (player_connect below) publishes GetDvar for all six names, and an
	// unset 3440/3454 would push empty strings, leaving the client's
	// HudZombieArena dvar registry without a real entry for the
	// between-waves window flag it gates the B-key page on.
	maps\mp\gametypes\_zarena_waves::set_dvar( "3440", 0 );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3441", 0 );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3442", level.zarena_total_waves );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3443", 0 );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3444", 0 );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3454", 0 );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3445", 0 );

	// The four skill config strings must exist from the first gamestate on;
	// empty means the slot has no picks yet.
	for ( slot = 1; slot <= 4; slot++ )
		SetDvar( "ui_zarena_skill_list_" + slot, "" );

	// Backpack perks are granted natively (setPerk), not by HUD text. This is
	// the same module contract the zm backpack uses; see _zarena_perks.gsc.
	maps\mp\gametypes\_zarena_perks::init();
}

/* The island spawn carries the player's own backpack: the loadout class the
   profile selected, exactly like the zm insertion. Build164's bare pistol has
   only tag_origin models -- a composed loadout weapon is what renders. */
/* Self-contained backpack selection: the zarena category compiles only its
   own script root, so the zm backpack module is not reachable from here.
   The Scaleform page is the same one ("changeclass_marines"); the response
   format is logged verbatim until the bag mapping is confirmed. */
za_backpack_menu_init()
{
	self.zarena_backpack_bag = 0;
	self thread za_menu_responses();
}

za_open_menu()
{
	self endon( "disconnect" );
	self endon( "zarena_backpack_selected" );
	level endon( "zarena_end_game" );
	waittillframeend;
	for ( ;; )
	{
		if ( isDefined( self.zarena_skill_menu_wave ) )
			return;
		result = self openpopupMenu( "changeclass_marines" );
		if ( result == 1 )
			return;
		if ( result < 0 )
		{
			codolprintln( "CoDOL zarena: native menu publication failed" );
			return;
		}
		wait 0.05;
	}
}

za_open_skill_menu( wave )
{
	if ( !isAlive( self ) || isDefined( self.zarena_skill_menu_wave ) )
		return;
	if ( self openpopupMenu( "zombiearena_levelup" ) != 1 )
		return;
	self.zarena_skill_menu_wave = wave;
	codolprintln( "CoDOL zarena skill menu opened: wave " + wave + " player " + self getEntityNumber() );
}

za_close_skill_menu()
{
	if ( !isDefined( self.zarena_skill_menu_wave ) )
		return;
	self.zarena_skill_menu_wave = undefined;
	self closepopupMenu( "zombiearena_levelup" );
}

za_close_skill_menus()
{
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
		players[ i ] za_close_skill_menu();
}

za_watch_skill_menu_end()
{
	level waittill( "zarena_end_game" );
	za_close_skill_menus();
	foreach ( player in getPlayers() )
	{
		if ( isDefined( player ) )
			player zarena_close_revive_panel();
	}
}

za_menu_responses()
{
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill( "menuresponse", menu, response );
		codolprintln( "CoDOL zarena menu [" + menu + "] response [" + response + "]" );
		if ( self zarena_coin_menu_response( menu, response ) )
			continue;
		/* The Build 1649370 arena bank places levelup in slot 35. The
		 * retained response handler leaves indices >= 32 as raw strings. */
		if ( menu == "zombiearena_levelup" || ( menu == "35" && getDvar( "g_gametype" ) == "zarena" ) )
		{
				if ( isDefined( self.zarena_skill_menu_wave ) )
				{
					codolprintln( "CoDOL zarena skill response: wave " + self.zarena_skill_menu_wave + " player " + self getEntityNumber() + " raw [" + response + "]" );
					if ( !za_accept_skill( response ) )
						continue;
					id = int( response );
					if ( !self maps\mp\gametypes\_zarena_skills::can_pick( id, self.zarena_skill_menu_wave ) )
					{
						codolprintln( "CoDOL zarena skill rejected: " + id + " wave=" + self.zarena_skill_menu_wave );
						continue;
					}
					if ( self za_append_skill( id ) )
					{
						if ( !isDefined( self.zarena_talent_bag ) )
							self.zarena_talent_bag = int( id / 100 );
						self za_close_skill_menu();
					}
				}
			continue;
		}
		if ( isDefined( self.zarena_skill_menu_wave ) )
			continue;
		if ( response == "changeclass" || response == "changeclass_marines" || response == "changeclass_opfor" )
		{
			/* THE B KEY IS BETWEEN-WAVES ONLY. Mid-wave the request is ignored:
			 * the auto-pop at the skill waves opens the page, and a mid-wave
			 * swap here handed the default pistol (the "鍙樻垚USP" report). */
			if ( !isDefined( level.zarena_wave_active ) || !level.zarena_wave_active )
				self thread za_open_menu();
			continue;
		}
		if ( menu != "changeclass" && menu != "class" && menu != "changeclass_marines" && menu != "changeclass_opfor" )
			continue;
		parts = strTok( response, "," );
		if ( parts.size < 1 )
			continue;
		bag = za_class_index( parts[ 0 ] );
		if ( bag < 0 || bag >= 5 )
			continue;
		self.zarena_backpack_bag = bag;
		self.zarena_backpack_selected = true;
		self.pers[ "class" ] = parts[ 0 ];
		self.class = parts[ 0 ];
		self closepopupMenu();
		self closeInGameMenu();

			/* Backpack perks are independent of the arena skill page. */
			if ( !isDefined( level.zarena_wave_active ) || !level.zarena_wave_active )
				apply_bag_skills( self, bag );


		/* THE BETWEEN-WAVES SWITCH. Retail swaps the whole loadout the moment
		   the bag is picked (the perk grant above only rebalances the native
		   perks -- the weapon stayed the old bag's, which is the "鍒囪儗鍖呮棤
		   鏁? report). The spawn's own grant path re-runs here: take all,
		   give the new bag's primary/secondary with start ammo, rebind the
		   profile character and equip. Weapon swaps match retail's rule and
		   only apply between waves; during an active wave the perks update
		   but the loadout waits for the next respawn. */
		if ( isDefined( level.zarena_insertion_done ) && level.zarena_insertion_done && isAlive( self ) )
		{
			/* The swap runs between waves only; during one, the pick waits for
			 * the next respawn instead of falling back to the default pistol
			 * (the "鍙樻垚USP" report). */
			weapon = undefined;
		if ( !isDefined( level.zarena_wave_active ) || !level.zarena_wave_active )
		{
				self maps\mp\gametypes\_zarena_team_skills::on_life_end();
				self maps\mp\gametypes\_zarena_gambler::on_life_end();
				weapon = self give_loadout();
				if ( isDefined( weapon ) )
				{
					self setSpawnWeapon( weapon );
					self switchToWeapon( weapon );
				}
			}
			message = "CoDOL zarena: bag " + bag + " switch weapon ";
			if ( isDefined( weapon ) )
				message += weapon;
			else
				message += "none";
			codolprintln( message );
		}

		self notify( "zarena_backpack_selected" );
	}
}

/* "CLASS_CUSTOM<n>" maps to bag n-1 (the PVE backpack page order). Custom
   names that do not carry the stock prefix are refused until the response
   format is confirmed from the verbatim log. */
za_class_index( className )
{
	/* The PVE backpack page answers "custom1".."custom5" (bag = digit-1).
	   The stock CLASS_CUSTOM<n> form is accepted too. */
	if ( isSubStr( className, "custom" ) || isSubStr( className, "CUSTOM" ) )
	{
		digit = GetSubStr( className, className.size - 1, className.size );
		bag = int( digit ) - 1;
		if ( bag < 0 || bag >= 5 )
			return -1;
		return bag;
	}
	return -1;
}

/* precacheItem is illegal after the first wait in a gametype script, so the
   composed loadout weapons are prepared on connect: walk the whole class
   table (12 characters x 5 bags) and cache every resolved weapon. The
   per-player give path then never precaches. */
precache_all_loadouts()
{
	if ( codol_weaponRecipeVersion() != 2 )
		return;
	for ( character = 0; character < 12; character++ )
	{
		for ( bag = 0; bag < 5; bag++ )
		{
			index = character * 5 + bag;
			primary = self codol_getLoadoutWeapon( index, 0 );
			secondary = self codol_getLoadoutWeapon( index, 1 );
			if ( isDefined( primary ) && primary != "none" )
				precacheItem( primary );
			if ( isDefined( secondary ) && secondary != "none" )
				precacheItem( secondary );
			sword = self codol_getLoadoutSwordWeapon( index );
			if ( isDefined( sword ) && sword != "none" )
				precacheItem( sword );
			self maps\mp\gametypes\_zarena_events::precache_equipment( index );
		}
	}
	codolprintln( "CoDOL zarena: loadout weapons precached" );
}

/* The island loadout is the player's own backpack, exactly like the zm
   insertion: primary/secondary from the selected loadout class, and the
   character model composed for that weapon through the profile system. */
give_loadout()
{
	// The bag is the one the player picked in the insertion menu (the same
	// Scaleform backpack page the zm insertion uses, handled by that
	// module's menu_responses thread).
	bag = 0;
	if ( isDefined( self.zarena_backpack_bag ) )
		bag = self.zarena_backpack_bag;
	character = self getPlayerData( "currentCharacterIndex" );
	if ( !isDefined( character ) )
		return undefined;
	index = character * 5 + bag;
	if ( index < 0 || index >= 60 )
		return undefined;

	primary = self codol_getLoadoutWeapon( index, 0 );
	secondary = self codol_getLoadoutWeapon( index, 1 );
	if ( !isDefined( primary ) || !isDefined( secondary ) )
		return undefined;
	if ( primary == "none" && secondary == "none" )
	{
		codolprintln( "CoDOL zarena: empty loadout class " + index );
		return undefined;
	}

	// The profile data may still be syncing on the first frames after
	// connect; the caller retries, so weapons are only taken once the
	// composed loadout is actually in hand.
	self maps\mp\gametypes\_zarena_cutlass::remove_cutlass( false );
	self maps\mp\gametypes\_zarena_events::clear_fire_reward();
	self takeAllWeapons();
	weapons = [];
	weapons[ 0 ] = secondary;
	weapons[ 1 ] = primary;
	for ( i = 0; i < weapons.size; i++ )
	{
		weapon = weapons[ i ];
		if ( weapon == "none" )
			continue;
		self giveWeapon( weapon );
		self giveStartAmmo( weapon );
	}
	equipment = self maps\mp\gametypes\_class::codol_readEquipment( index );
	self maps\mp\gametypes\_class::codol_giveEquipment( equipment );
	codolprintln( "CoDOL zarena: offhands class " + index + " lethal [" + self getOffhandEquipment( 0 ) +
	    "] special [" + self getOffhandEquipment( 1 ) + "] tactical [" + self getOffhandEquipment( 2 ) + "]" );
	melee = self codol_getLoadoutItem( index, "meleeWpn" );
	self maps\mp\gametypes\_zarena_melee::give( melee, index );
	self thread maps\mp\gametypes\_zarena_melee::watch_hold();

	selected = primary;
	if ( selected == "none" )
		selected = secondary;

	// Compose and publish the player's character for this weapon: the model
	// the island renders is the profile character, not a bare entity.
	self codol_applyProfileCharacter( "zm", selected );

	self.zarena_loadout_class = index;
	/* The carried set, for the ammo replenish thread (the island's
	   "姘歌繙涓嶄細缂哄皯寮硅嵂" contract). */
	self.zarena_loadout_weapons = [];
	for ( i = 0; i < weapons.size; i++ )
		if ( weapons[ i ] != "none" )
			self.zarena_loadout_weapons[ self.zarena_loadout_weapons.size ] = weapons[ i ];
	codolprintln( "CoDOL zarena: loadout " + index + " primary [" + primary + "] secondary [" + secondary + "]" );
	return selected;
}

/* Keep the equipped secondary when it is a sidearm. Overkill places a
   second primary in that field; laststand uses the original M9 instead. */
zarena_bag_pistol()
{
	bag = 0;
	if ( isDefined( self.zarena_backpack_bag ) )
		bag = self.zarena_backpack_bag;
	character = self getPlayerData( "currentCharacterIndex" );
	if ( !isDefined( character ) )
		return undefined;
	index = character * 5 + bag;
	if ( index < 0 || index >= 60 )
		return undefined;

	secondary = self codol_getLoadoutWeapon( index, 1 );
	if ( !isDefined( secondary ) || secondary == "none" )
		return undefined;
	// Marketplace role is independent of the WeaponDef firing class:
	// machine pistols and the laser pistol still occupy the sidearm bay.
	group = self codol_getLoadoutWeaponGroup( index, 1 );
	if ( !isDefined( group ) || ( group != "pst" && group != "mps" ) )
		return undefined;
	return secondary;
}

/* Fallback for profiles without a loadout recipe: the composed default
   pistol (never the bare usp_mp, whose parts alone do not render). */
give_default_pistol()
{
	name = codol_getDefaultWeapon( "usp_mp" );
	if ( !isDefined( name ) || name == "none" || name == "usp_mp" )
		name = "m9_mp";
	if ( isDefined( name ) && name != "none" && codol_isWeaponMounted( name ) )
	{
		self takeAllWeapons();
		self giveWeapon( name );
		self giveMaxAmmo( name );
		self maps\mp\gametypes\_zarena_melee::give( "none" );
		self thread maps\mp\gametypes\_zarena_melee::watch_hold();
		self codol_applyProfileCharacter( "zm", name );
		codolprintln( "CoDOL zarena: default pistol " + name );
		return name;
	}
	codolprintln( "CoDOL zarena: no starting weapon resolved" );
	return undefined;
}

/* The 3.19 snapshot writer encodes every origin around the map centre
 * (configstring 16); without setMapCenter no entity reaches the client.
 * Mirror the zm helper, with the island's region starts as a fallback for
 * maps that carry no multiplayer spawn classnames. */
zarena_set_map_center()
{
	names = [];
	names[ 0 ] = "mp_tdm_spawn_allies_start";
	names[ 1 ] = "mp_tdm_spawn_axis_start";
	names[ 2 ] = "mp_dm_spawn";
	names[ 3 ] = "mp_tdm_spawn";
	names[ 4 ] = "mp_global_intermission";
	names[ 5 ] = "info_player_start";
	mins = undefined;
	maxs = undefined;
	for ( i = 0; i < names.size; i++ )
	{
		points = getEntArray( names[ i ], "classname" );
		for ( j = 0; j < points.size; j++ )
		{
			o = points[ j ].origin;
			if ( !isDefined( mins ) )
			{
				mins = o;
				maxs = o;
			}
			mins = ( min( mins[ 0 ], o[ 0 ] ), min( mins[ 1 ], o[ 1 ] ), min( mins[ 2 ], o[ 2 ] ) );
			maxs = ( max( maxs[ 0 ], o[ 0 ] ), max( maxs[ 1 ], o[ 1 ] ), max( maxs[ 2 ], o[ 2 ] ) );
		}
	}
	if ( !isDefined( mins ) && getDvar( "mapname" ) == "za_island" )
	{
		regions = [];
		regions[ 0 ] = "beach";
		regions[ 1 ] = "jungle";
		regions[ 2 ] = "cavern";
		regions[ 3 ] = "fortress";
		for ( i = 0; i < regions.size; i++ )
		{
			points = maps\mp\gametypes\_zarena_host::region_starts( regions[ i ] );
			for ( j = 0; j < points.size; j++ )
			{
				o = points[ j ];
				if ( !isDefined( mins ) )
				{
					mins = o;
					maxs = o;
				}
				mins = ( min( mins[ 0 ], o[ 0 ] ), min( mins[ 1 ], o[ 1 ] ), min( mins[ 2 ], o[ 2 ] ) );
				maxs = ( max( maxs[ 0 ], o[ 0 ] ), max( maxs[ 1 ], o[ 1 ] ), max( maxs[ 2 ], o[ 2 ] ) );
			}
		}
	}
	if ( !isDefined( mins ) )
		level.mapCenter = ( 0, 0, 0 );
	else
		level.mapCenter = ( ( mins[ 0 ] + maxs[ 0 ] ) / 2, ( mins[ 1 ] + maxs[ 1 ] ) / 2, ( mins[ 2 ] + maxs[ 2 ] ) / 2 );
	setMapCenter( level.mapCenter );
	codolprintln( "CoDOL zarena: map centre " + level.mapCenter );
}

Callback_StartGameType()
{
	zarena_set_map_center();
	setDvar( "codol_zarenaSplash", 0 );
	maps\mp\gametypes\_zarena_chest::precache();
	precacheMenu( "changeclass_marines" );
	precacheMenu( "changeclass" );
	precacheMenu( "zombiearena_levelup" );
	precacheMenu( "respawnpopupmenurevive" );
	if ( codol_isWeaponMounted( "m9_mp" ) )
		precacheItem( "m9_mp" );
	maps\mp\gametypes\_zarena_skill_fx::init();
	maps\mp\gametypes\_zarena_team_skills::init();
	maps\mp\gametypes\_zarena_gambler::init();
	level thread za_watch_skill_menu_end();
	maps\mp\gametypes\_zarena_present::init();
	maps\mp\gametypes\_zarena_pve::init();
	maps\mp\gametypes\_zarena_laststand::init();
	maps\mp\gametypes\_zarena_bounds::init();

	/* THE HOST LAYER. The TESTOL package ships gametypes/ol_island_waves.gsc
	 * (campaignwaves / validationroster / beachwave / beachspecial) and
	 * gametypes/ol_island_bosses.gsc (playbossidle). Those are host entry
	 * points rather than schema, so _zarena_host.gsc provides them and lets
	 * the package's own numbers drive this server. The boss idles have to be
	 * precached here: precachempanim is only legal before the first wait. */
	maps\mp\gametypes\_zarena_host::precache();
	maps\mp\gametypes\_zarena_host::load_package_config();
	/* PRECACHE THE INSERTION HUD MATERIALS. The white surface-blast and the
	 * cabin blackout are client HUD elements drawn with setShader, and
	 * setShader on a material the server never precached throws
	 * "material X not precached" (MEASURED, worker log 4c4954eb: the throw
	 * fired at the surface flash on every insertion). precacheShader is the
	 * same call the shared _class.gsc uses for its perk icons. "black" is
	 * already carried by the common chain, but precaching it again is a no-op
	 * and keeps this module self-contained. */
	precacheShader( "white" );
	precacheShader( "black" );

	/* THE ZOMBIE ANIMATION TABLES. The zm animscripts (_zombiemode_spawner's
	 * set_zombie_run_cycle, zombie_move's current_run_anim, zombie_combat's
	 * melee swings) all read level.scr_anim[ "zombie" ][ ... ] and the
	 * level._zombie_* pools, which _zombiemode::init_standard_zombie_anims
	 * builds at zm gametype init. This category never runs that init, so every
	 * zarena zombie spawned with an EMPTY table: current_run_anim() answered
	 * undefined forever, zombie_move held its init pose, and the actor physics
	 * log read "anim none (tree ... has no infos) moved 0/s" for the whole
	 * match -- the "涓у案鍙�細绔欏湪鍘熷湴" report. Build the same tables here. */
	maps\mp\gametypes\_zarena_anims::init();

	/* The wave loop must not start until a player has actually arrived on the
	 * surface. Starting it at level start meant wave 1's countdown and spawn
	 * ran while the player was still in the insertion tube, so the first
	 * zombies were already standing on the island the moment the pod opened --
	 * reported as "鍒板湴琛ㄥ�娲诲氨鑳界湅瑙佷抚灏?. The loop waits for the first
	 * insertion to complete instead. */
	if ( level.zarena_total_waves > 0 )
		level thread zarena_wait_for_first_player();
}

/* Blocks the wave loop until one player has finished the insertion ride. */
zarena_wait_for_first_player()
{
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		if ( isDefined( level.zarena_insertion_done ) && level.zarena_insertion_done )
			break;
		wait( 0.5 );
	}
	level thread zarena_watch_team_wipe();
	level thread zarena_wave_loop();
}

/* Called once from maps/mp/za_island::main() before the callbacks run. The
   island ships its own sun/vision rawfiles inside the zone; the client applies
   them at map load, so no VisionSetNaked call belongs here. */
levelMain()
{
	level.isSP = false;
	level.gameEnded = false;
	hide_boss_placeholders();
	// The four advertising towers: kill total + wave on the digit planes, and
	// the ring spin. Owns its own file so this stays a one-line hook.
	level thread maps\mp\gametypes\_zarena_scoreboard::main();
}

/* The island ships boss-phase placeholder volumes as boss_hitzone_hint
   brushmodels (model "*1", the slam/attack range hints). Keep those hidden
   until the boss phase lights them up; zarena_pillar remains visible because
   it is part of the insertion elevator geometry. */
hide_boss_placeholders()
{
	names = [];
	names[ 0 ] = "boss_hitzone_hint";

	for ( i = 0; i < names.size; i++ )
	{
		ents = getEntArray( names[ i ], "targetname" );
		for ( j = 0; j < ents.size; j++ )
			ents[ j ] hide();
	}
}

Callback_PlayerConnect()
{
	self endon( "disconnect" );

	precache_all_loadouts();

	// The HUD chain reads every wave dvar on join; publish the live state so
	// a mid-run joiner sees the same frame the seated players see.
	self setClientDvar( "3440", GetDvar( "3440" ) );
	self setClientDvar( "3441", GetDvar( "3441" ) );
	self setClientDvar( "3442", GetDvar( "3442" ) );
	self setClientDvar( "3443", GetDvar( "3443" ) );
	self setClientDvar( "3444", GetDvar( "3444" ) );
	/* THE THIRD HUD GATE. The client's HudZombieArena update (the wave HUD,
	 * the myIntro start/end banners and the between-waves interactions) looks
	 * dvar "3454" up BY NAME and returns without touching anything when the
	 * registry has no such entry -- it is not one of the wave five
	 * (3440-3444), so nothing else creates it. Publish the entry, and carry
	 * the between-waves window on it: 1 while the next-wave countdown runs
	 * (loadout change allowed), 0 while the wave is live. */
	self setClientDvar( "3454", GetDvar( "3454" ) );
	self setClientDvar( "3445", "0" );
	/* THE BOSS BAR ON JOIN. The arena bar reads 3448/3449 by name, so a player
	 * who connects mid-fight needs the live frame and percent instead of the
	 * zeros a fresh client starts with. */
	maps\mp\gametypes\_zarena_boss_hud::player_connect( self );

	for ( slot = 1; slot <= 4; slot++ )
		self setClientDvar( "ui_zarena_skill_list_" + slot, "" );

	// Arm the backpack menu response thread before the insertion flow, so
	// the player's bag pick is received.
	self thread za_backpack_menu_init();
	self thread maps\mp\gametypes\_zarena_team_skills::player_watch();
	self thread maps\mp\gametypes\_zarena_bounds::player_watch();
	self thread maps\mp\gametypes\_zarena_gambler::player_watch();
	self thread za_watch_hold_input( "+help", "-help", "zarena_help_pressed", "zarena_help_released", true );
	self thread za_watch_hold_input( "+scores", "-scores", "zarena_scores_pressed", "zarena_scores_released", false );
	self thread za_watch_gambler_input();
	self thread za_watch_ultimate_input();
	self thread maps\mp\gametypes\_zarena_present::ultimate_hud();
	self thread maps\mp\gametypes\_zarena_chest::watch_use();
	self thread zarena_stats_sync();

	/* This category intentionally does not compile the shared _playerlogic
	 * chain, so its spawned_player notify is not a synchronization primitive.
	 * ClientBegin/CS_CONNECTED follows this callback asynchronously; an
	 * immediate ClientSpawn races that transition and is overwritten by the
	 * engine's later spectator/default spawn. Let the client finish its native
	 * admission window, then let zarena own the first spawn exactly once. */
	self thread delayed_initial_spawn();
}

/* Publish the zarena scoreboard counters into the C scoreboard rows the same
 * way the zm mode does: the legacy scripts own deaths/downs/revives as GSC
 * fields, while the client HUD reads the C session/stat tables. */
zarena_stats_sync()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		deaths = 0;
		if ( isDefined( self.deaths ) )
			deaths = int( self.deaths );
		downs = 0;
		if ( isDefined( self.downs ) )
			downs = int( self.downs );
		revives = 0;
		if ( isDefined( self.revives ) )
			revives = int( self.revives );
		if ( !isDefined( self.zarena_deaths_sent ) || self.zarena_deaths_sent != deaths )
		{
			self.zarena_deaths_sent = deaths;
			self codol_setzmdeaths( deaths );
		}
		if ( !isDefined( self.zarena_downs_sent ) || self.zarena_downs_sent != downs )
		{
			self.zarena_downs_sent = downs;
			self codol_setzmscorestat( 0, downs );
		}
		if ( !isDefined( self.zarena_revives_sent ) || self.zarena_revives_sent != revives )
		{
			self.zarena_revives_sent = revives;
			self codol_setzmscorestat( 1, revives );
		}
		wait( 0.1 );
	}
}

/* Records the engine's admission notify. Runs beside the waiter below so a
 * notify that arrived before this thread started cannot be missed, and so a
 * notify that never arrives cannot hang the initial spawn forever. */
zarena_begin_flag()
{
	self endon( "disconnect" );
	self waittill( "begin" );
	level.zarena_begin_seen = true;
	codolprintln( "CoDOL zarena: begin notify received" );
}

delayed_initial_spawn()
{
	self endon( "disconnect" );
	/* Wait for the engine's own admission notify, then take the spawn.
	 *
	 * "begin" is what the engine sends from ClientBegin
	 * (asmsource/_g_client_mp.asm:87-115: it writes sessionState 2 and state
	 * 5 on the client, then Scr_Notify(ent, scr_const.begin)). It is the
	 * signal the zm category uses for exactly this purpose
	 * (_zombiemode.gsc:519 `self waittill( "begin" )`), and it is the first
	 * moment the client is really connected.
	 *
	 * MEASURED (worker log f80d18c9): polling `sessionstate == "playing"`
	 * never became true -- the wait ran its full 20 s bound and the player
	 * sat in the spectator camera the whole time, which is exactly the
	 * "瑙傛垬瑙嗚�" report. The session-state field is not the admission signal
	 * in this category; the notify is.
	 *
	 * MEASURED (worker logs 4809fc18 / f80d18c9): the engine emits NO
	 * automatic ClientSpawn here. Every spawnTime line in a run is one this
	 * script issued, so there is no engine spawn to race and no reason to
	 * delay past the notify.
	 *
	 * The flag is polled rather than waited on directly so that a notify
	 * delivered before this thread existed still releases the spawn, and so
	 * a missing notify degrades to the bounded wait instead of a hang. */
	level.zarena_begin_seen = false;
	self thread zarena_begin_flag();
	waited = 0;
	while ( waited < 20 )
	{
		if ( isDefined( level.zarena_begin_seen ) && level.zarena_begin_seen )
			break;
		wait( 0.25 );
		waited = waited + 0.25;
	}
	if ( isDefined( level.zarena_begin_seen ) && level.zarena_begin_seen )
		codolprintln( "CoDOL zarena: initial spawn after begin notify (" + waited + "s)" );
	else
		codolprintln( "CoDOL zarena: begin notify never arrived; spawning after " + waited + "s bound" );
	if ( isDefined( self.zarena_spawn_in_progress ) && self.zarena_spawn_in_progress )
		return;

	/* BACKPACK FIRST, then the pod. Retail order is: pick the backpack, then
	 * appear in the cabin already holding the chosen weapon, then ride up.
	 *
	 * The menu needs a live client to receive menuresponse, and the client is
	 * live as soon as `begin` arrives, so this runs before the spawn. The
	 * selection thread (za_menu_responses) is already armed from
	 * Callback_PlayerConnect.
	 *
	 * NOTE: the perk grant that apply_bag_skills performs here does NOT
	 * survive. spawn() goes through ClientSpawn, which memsets the gclient and
	 * calls CODOL_PlayerStateExtClearClientPerks, so every perk granted before
	 * the spawn is wiped. The bag is recorded here; the grant is re-applied
	 * after the cabin spawn (see spawn_zarena_player) and again after the ride.
	 * That is the "鑳屽寘鎶€鑳藉張涓嶇敓鏁? report. */
	if ( !isDefined( self.zarena_backpack_selected ) )
	{
		self thread za_open_menu();
		waittill_or_timeout( "zarena_backpack_selected", 20 );
	}
	codolprintln( "CoDOL zarena: backpack settled before insertion" );

	self cameraUnlink();
	self unlink();
	self.sessionteam = "allies";
	self.sessionstate = "playing";
	self.statusicon = "";
	self.laststand = false;
	self.maxhealth = 100;
	self.health = self.maxhealth;
	codolprintln( "CoDOL zarena: initial spawn state=" + self.sessionstate + " alive=" + isAlive( self ) + " origin=" + self.origin );
	self thread spawn_zarena_player();
}

/* Wait for one notify on this player with a bounded fallback. GSC has no timed
 * waittill, so this arms a helper that fires the same notify on the SAME
 * entity after `seconds`. The caller still sees exactly one notify either way.
 *
 * The helper must notify `player`, not `level`: za_menu_responses sends
 * "zarena_backpack_selected" with `self notify`, and a level notify would
 * never reach this waiter. */
waittill_or_timeout( message, seconds )
{
	player = self;
	thread zarena_timeout_notify( player, message, seconds );
	self waittill( message );
}

zarena_timeout_notify( player, message, seconds )
{
	wait( seconds );
	if ( isDefined( player ) && isDefined( player.zarena_backpack_selected ) && player.zarena_backpack_selected )
		return;
	if ( isDefined( player ) )
	{
		codolprintln( "CoDOL zarena: " + message + " not received within " + seconds + "s; continuing" );
		player notify( message );
	}
}

Callback_PlayerDisconnect()
{
	self maps\mp\gametypes\_zarena_events::clear_fire_reward();
	self maps\mp\gametypes\_zarena_team_skills::on_life_end();
	self maps\mp\gametypes\_zarena_gambler::on_life_end();
}

Callback_PlayerDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( ( sMeansOfDeath == "MOD_TRIGGER_HURT" || sMeansOfDeath == "MOD_FALLING" ) &&
	     self maps\mp\gametypes\_zarena_bounds::enforce() )
		return;
	/* REVIVE-COIN PROTECTION, copied from Zombie Siege
	 * (_zombiemode.gsc:621): while the token window runs, the hit is dropped
	 * here and never reaches finishPlayerDamage. zm has run exactly this for the
	 * whole life of the feature without a hitch, so the arena uses the same
	 * shape rather than inventing a confirmed-zero-damage variant. */
	if ( isDefined( self.zarena_token_protect_until ) && getTime() < self.zarena_token_protect_until )
		return;

	/* Only ordinary actor bites use the species settings. Match the selected
	 * aiweapon (including the zm fallbacks) and exclude elite attacks: the
	 * pirate's radius strike can also report MOD_MELEE/zombie_melee. Keep
	 * the existing 50 cap for cannon splash, heavy stomps and boss attacks.
	 * Dvars are read on each bite, before talents and armor are applied. */
	if ( isDefined( eAttacker ) && zarena_is_zombie( eAttacker ) )
	{
		bite_cap = 50;
		if ( sMeansOfDeath == "MOD_MELEE" && isDefined( level.zarena_melee_weapon ) &&
		     sWeapon == level.zarena_melee_weapon &&
		     ( !isDefined( eAttacker.zarena_is_elite ) || !eAttacker.zarena_is_elite ) )
		{
			bite_cap = getDvarInt( "zarena_zombie_bite_damage", 25 );
			if ( isDefined( eAttacker.zarena_species ) && eAttacker.zarena_species == "crab" )
				bite_cap = getDvarInt( "zarena_crab_bite_damage", 40 );
			if ( bite_cap < 1 )
				bite_cap = 1;
		}
		if ( iDamage > bite_cap )
			iDamage = bite_cap;
	}

	/* Defensive talents modify the incoming hit before any armor is spent. */
	iDamage = self maps\mp\gametypes\_zarena_team_skills::incoming_damage( eAttacker, iDamage, sMeansOfDeath );
	iDamage = self maps\mp\gametypes\_zarena_gambler::damage_override( iDamage, sMeansOfDeath, eAttacker );
	if ( iDamage <= 0 )
		return;
	/* The bleedout timer owns the fate of an already downed player. */
	if ( self maps\mp\gametypes\_zarena_laststand::player_is_in_laststand() )
		return;

	recipient = self;
	if ( isDefined( eAttacker ) && zarena_is_zombie( eAttacker ) )
	{
		absorber = self maps\mp\gametypes\_zarena_team_skills::absorber();
		if ( isDefined( absorber ) )
			recipient = absorber;
	}
	iDamage = recipient maps\mp\gametypes\_zarena_perks::damage_override( iDamage, sMeansOfDeath );
	if ( iDamage <= 0 )
		return;

	if ( recipient != self )
	{
		vPoint = recipient.origin + ( 0, 0, 36 );
		recipient maps\mp\gametypes\_zarena_skill_fx::proc( 7, recipient.origin );
	}
	if ( !( iDFlags & level.iDFLAGS_NO_ARMOR ) )
	{
		iDamage = recipient codol_absorbarmor( iDamage );
		if ( iDamage <= 0 )
			return;
	}
	if ( isDefined( eAttacker ) && zarena_is_zombie( eAttacker ) &&
	     recipient maps\mp\gametypes\_zarena_skills::has( 408 ) )
	{
		iDFlags = iDFlags | 4; // DAMAGE_NO_KNOCKBACK: suppress hit movement interruption.
		recipient maps\mp\gametypes\_zarena_skill_fx::proc( 408, recipient.origin );
	}
	recipient.zarenaLastDamageTime = getTime();
	recipient maps\mp\gametypes\_zarena_gambler::on_damaged( eAttacker );
	recipient finishPlayerDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
}

/* zm's is_true over its own is_zombie flag. This root does not include the zm
   utility chain (the compile error that aborted the last map load proves the
   point), and reading a script field in boolean context throws on undefined,
   so the guard needs the isDefined-first form. */
CodeCallback_ActorDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset )
{
	if ( !isAlive( self ) || self.health <= 0 || iDamage <= 0 )
		return;
	if ( isDefined( self.zarena_is_crab ) && self.zarena_is_crab &&
	     !self maps\mp\animscripts\zarena_crab::allow_damage( eInflictor, eAttacker, sMeansOfDeath ) )
		return;
	player_hit = isDefined( eAttacker ) && isPlayer( eAttacker ) && isDefined( self.is_zombie ) && self.is_zombie;
	before = self.health;
	if ( player_hit )
	{
		if ( sMeansOfDeath != "MOD_UNKNOWN" )
			iDamage = eAttacker maps\mp\gametypes\_zarena_team_skills::outgoing_damage( self, iDamage, sMeansOfDeath );
		iDamage = self maps\mp\animscripts\zarena_crab::exposed_melee_damage( eInflictor, eAttacker, iDamage, sMeansOfDeath );
		self.zarena_last_derived_hit = sMeansOfDeath == "MOD_UNKNOWN";
		eAttacker maps\mp\gametypes\_zarena_team_skills::record_enemy_hit( self, iDamage );
	}
	self finishActorDamage( eInflictor, eAttacker, iDamage, iDFlags, sMeansOfDeath, sWeapon, vPoint, vDir, sHitLoc, timeOffset );
	if ( player_hit && isDefined( self ) && isDefined( self.health ) && self.health < before )
	{
		lost = before - max( 0, self.health );
		hit_loc = 0;
		if ( sHitLoc == "helmet" )
			hit_loc = 1;
		else if ( sHitLoc == "head" )
			hit_loc = 2;
		else if ( sHitLoc == "neck" )
			hit_loc = 3;
		headshot = ( sMeansOfDeath == "MOD_HEAD_SHOT" || sHitLoc == "head" || sHitLoc == "helmet" );
		eAttacker thread maps\mp\gametypes\_zarena_host::on_actor_hit( self, hit_loc, self.health <= 0 );
		eAttacker thread maps\mp\gametypes\_zarena_host::on_actor_damage_committed(
			lost, self.origin + ( 0, 0, 48 ), headshot );
		eAttacker maps\mp\gametypes\_zarena_skill_fx::bullet_hit( self, sMeansOfDeath, sHitLoc );
		if ( sMeansOfDeath == "MOD_MELEE" && eAttacker maps\mp\gametypes\_zarena_skills::has( 2 ) )
			eAttacker maps\mp\gametypes\_zarena_skill_fx::proc( 2, self.origin );
		eAttacker maps\mp\gametypes\_zarena_area_skills::primary_hit( self, lost, sMeansOfDeath );
		if ( self.health > 0 )
			eAttacker maps\mp\gametypes\_zarena_events::fire_hit( self, sWeapon, sMeansOfDeath );
	}
}

CodeCallback_ActorKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset )
{
	// _zarena_pve owns the single counted death reward path.
}

zarena_is_zombie( attacker )
{
	if ( !isDefined( attacker ) || !isDefined( attacker.is_zombie ) )
		return false;
	if ( attacker.is_zombie )
		return true;
	return false;
}

Callback_PlayerKilled( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	if ( isDefined( self.zarena_respawn_requested ) && self.zarena_respawn_requested )
		return;
	self.sessionstate = "dead";
	self laststandrevive();
	self.laststand = false;
	self.zarena_respawn_requested = true;
	self.deaths++;
	if ( !isDefined( self.zarena_death_number ) )
		self.zarena_death_number = 0;
	self.zarena_death_number++;
	self.zarena_coin_menu_requested = 0;
	codolprintln( "CoDOL zarena: death " + self.zarena_death_number + " player " + self getEntityNumber() );
	if ( !isDefined( self.zarena_boundary_recovery ) || !self.zarena_boundary_recovery )
		self thread zarena_offer_revive_coin( self.zarena_death_number );
	self maps\mp\gametypes\_zarena_events::clear_fire_reward();
	self maps\mp\gametypes\_zarena_team_skills::on_life_end();
	self maps\mp\gametypes\_zarena_gambler::on_life_end();
	self codol_zarenaQuad( false );
	self maps\mp\gametypes\_zarena_cutlass::remove_cutlass( false );
	self za_close_skill_menu();
	if ( isDefined( self.zarena_boundary_recovery ) && self.zarena_boundary_recovery )
		self thread maps\mp\gametypes\_zarena_bounds::recover();
}

Callback_PlayerLastStand( eInflictor, eAttacker, iDamage, sMeansOfDeath, sWeapon, vDir, sHitLoc, timeOffset, deathAnimDuration )
{
	// The engine decided this hit is a down (ability bit 23, pm_type 7):
	// route into the Zombie-Siege mechanism ported from zm.
	self maps\mp\gametypes\_zarena_events::clear_fire_reward();
	self maps\mp\gametypes\_zarena_team_skills::on_life_end();
	self maps\mp\gametypes\_zarena_gambler::on_life_end();
	self codol_zarenaQuad( false );
	self za_close_skill_menu();
	self maps\mp\gametypes\_zarena_laststand::player_laststand();
}

Callback_CodeEndGame()
{
	level.gameEnded = true;
	level notify( "zarena_end_game" );
}

zarena_waiting_for_revive()
{
	/* A DOWNED player may spend a coin too: the panel is the same one, and the
	 * in-place stand-up (revive_success) is the payoff. Requiring
	 * sessionstate=="dead" (and the death-time respawn flag) was why the panel's
	 * own click only worked after the bleed-out ("不是倒地就能用的而是倒地结束
	 * 了才能用"). */
	if ( self.sessionteam != "allies" )
		return false;
	if ( self maps\mp\gametypes\_zarena_laststand::player_is_in_laststand() )
		return true;
	return isDefined( self.zarena_respawn_requested ) && self.zarena_respawn_requested &&
	       ( self.sessionstate == "dead" || self.sessionstate == "spectator" );
}

/* THE RAMPAGE KEY, AS THE PANEL ADVERTISES IT.
 *
 * The revive panel's own text tells the player to hold "2" or the middle mouse
 * button for the rampage coin, but the offer loops only sampled
 * fragButtonPressed() -- the frag-grenade key, which is neither of those. The
 * account owns 993 rampage coins and the platform query returns them, yet the
 * hold never registered, which is the "狂暴复活币用不了" report.
 *
 * +actionslot 2 is free in this mode (zarena binds slot 1 for the ultimate and
 * slot 5 for the gold chest), so it is the panel's "2". The middle mouse button
 * is the secondary offhand. All three are OR-ed: whichever key the player was
 * told to press works, and the frag key keeps working for anyone used to it. */
// Called after the native player_die tail. Dead-body movement uses a different
// collision mask; keep the coin window on the cooperative spectator camera.
// It follows a living teammate or holds the death location above the floor.
zarena_death_spectator( death )
{
	if ( level.gameEnded || !self zarena_waiting_for_revive() || self.zarena_death_number != death )
		return false;
	origin = self.origin + ( 0, 0, 60 );
	angles = self getPlayerAngles();
	self cameraUnlink();
	self unlink();
	self.forcespectatorclient = -1;
	self.killcamentity = -1;
	self.archivetime = 0;
	self.psoffsettime = 0;
	self allowSpectateTeam( "allies", true );
	self allowSpectateTeam( "axis", false );
	self allowSpectateTeam( "none", false );
	self allowSpectateTeam( "freelook", false );
	self.sessionstate = "spectator";
	self SetSpectateDefaults( origin, angles );
	self spawn( origin, angles );
	// ClientSpawn restores health, including for spectators. Wipe detection
	// and the native revive authority must still see a dead participant.
	self.health = 0;
	codolprintln( "CoDOL zarena: death spectator " + death + " time " + getTime() + " origin " + self.origin );
	return true;
}

zarena_rampage_key_held()
{
	if ( self fragButtonPressed() )
		return true;
	if ( self actionSlotTwoButtonPressed() )
		return true;
	if ( self secondaryOffhandButtonPressed() )
		return true;
	return false;
}

/* THE REVIVE PANEL, BOTH COINS.
 *
 * MEASURED 2026-11-24 against the working Zombie-Siege implementation
 * (zm/maps/mp/gametypes/_zombiemode_laststand.gsc:262-283): the build164 menu
 * reads SEVEN values from ui_tok_info --
 *   spent, ordinary owned, rampage owned, limit, ordinary buy, rampage buy, flag
 * This panel used to publish "spent,count,0,15,0,0,0": the rampage slot was a
 * hardcoded 0, so the client drew only one usable coin even when the player
 * owned rampage tokens. Read the rampage count through the same native op the
 * zm path uses (operation 3) and publish both, exactly as zm does, so the
 * panel offers the two coins the original game offers.
 *
 * The two buy flags are 1 when a purchase is still possible (under the limit),
 * which is what enables the "buy more" arm of the panel; zm passes can_buy in
 * both slots and 1 as the trailing flag for the same reason.
 *
 * BOTH COUNTS ARE ASYNC. codol_zmReviveToken(0/3, ...) starts a worker query and
 * returns client->quantity[kind], which is -1 until the reply lands
 * (codol_worker_control.c:468-498). The previous body coerced a -1 rampage
 * answer to 0 and opened the panel on it, so the rampage slot stayed empty even
 * for a player who owned rampage tokens, and the panel then cached that 0 as
 * "already drawn". zm (revive_token_refresh_panel:262-267) returns early until
 * BOTH answers are real; the caller loops, so the panel opens one frame later
 * with both coins populated. */
zarena_refresh_revive_panel( count, down )
{
	// Do not replace the parent menu while its checkout owns the UI.
	if ( isDefined( self.zarena_coin_checkout ) || isDefined( self.zarena_purchase_pending ) )
		return;
	/* `down` must be passed in: the downed panel runs before Callback_PlayerKilled
	 * has ever assigned zarena_death_number, and reading that field raised
	 * "type undefined is not an int" here, killing the panel thread. */
	rampage_count = self codol_zmReviveToken( 3, down );
	/* BOTH COUNTS MUST BE REAL BEFORE THE PANEL OPENS. The menu reads
	 * ui_tok_info once, when it is opened, so publishing a pending answer as 0
	 * left the rampage slot empty for the whole down even though the account
	 * owned coins ("第一次有复活币，狂暴不显示"). Wait for both answers; the
	 * caller forces zeros after its fallback window so a missing answer can
	 * still raise the panel. */
	/* ONLY THE ORDINARY ANSWER GATES THE PANEL. The worker publishes a query
	 * result only when the platform answers REVIVE_OK; an account without a
	 * rampage SKU is answered DECLINED, so quantity[1] stays -1 for the whole
	 * down and the panel sat waiting for the 2.5 s fallback ("倒地后约 3 秒才弹").
	 * A rampage answer that is not real yet is published as 0; the close/reopen
	 * below still swaps in a real one if it ever lands. */
	force = isDefined( self.zarena_coin_force ) && self.zarena_coin_force;
	/* Publish the rampage answer as soon as it is real, even while the ordinary
	 * answer is still pending: the down loop reads this field to decide whether a
	 * rampage pick is affordable, and the old order could hand it the previous
	 * down's value. */
	if ( rampage_count >= 0 )
		self.zarena_rampage_coin_count = rampage_count;
	if ( count < 0 )
	{
		if ( !force )
			return;
		count = 0;
	}
	if ( rampage_count < 0 )
		rampage_count = 0;
	if ( isDefined( self.zarena_coin_panel_open ) && self.zarena_coin_panel_open &&
	     isDefined( self.zarena_coin_panel_count ) && self.zarena_coin_panel_count == count &&
	     isDefined( self.zarena_coin_panel_rampage_count ) && self.zarena_coin_panel_rampage_count == rampage_count )
		return;
	/* THE MENU READS ui_tok_info ONCE, WHEN IT OPENS. A panel raised by the
	 * fallback (or with one answer still pending) kept its old numbers forever,
	 * which is the "狂暴复活币显示为0" report. Close and reopen it whenever the
	 * published pair changes so the re-read picks up the real stock. */
	if ( isDefined( self.zarena_coin_panel_open ) && self.zarena_coin_panel_open )
	{
		self closeMenu( "respawnpopupmenurevive" );
		self.zarena_coin_panel_open = false;
	}
	self.zarena_coin_panel_count = count;
	self.zarena_coin_panel_rampage_count = rampage_count;
	self.zarena_rampage_coin_count = rampage_count;
	spent = 0;
	if ( isDefined( self.zarena_coins_spent ) )
		spent = self.zarena_coins_spent;
	limit = level.zarena_revive_token_limit;
	can_buy = int( spent < limit );
	self setClientDvar( "ui_tok_info", spent + "," + count + "," + rampage_count + "," +
		limit + "," + can_buy + "," + can_buy + ",1" );
	self setClientDvar( "ui_allow_ingamepurchase", "1" );
	if ( !isDefined( self.zarena_coin_panel_open ) || !self.zarena_coin_panel_open )
	{
		if ( self openMenuNoMouse( "respawnpopupmenurevive" ) != 1 )
			return;
		self.zarena_coin_panel_open = true;
		codolprintln( "CoDOL zarena: revive panel opened, coins=" + count + " rampage=" + rampage_count );
	}
}


/* One identity per offer, shared by query, purchase and redemption. Down and
 * death counters are independent, so neither can safely key native requests. */
zarena_begin_coin_panel()
{
	self zarena_close_revive_panel();
	if ( !isDefined( self.zarena_coin_generation ) )
		self.zarena_coin_generation = 0;
	self.zarena_coin_generation++;
	self.zarena_coin_pending = undefined;
	self.zarena_purchase_pending = undefined;
	self.zarena_purchase_deadline = undefined;
	self.zarena_coin_panel_count = undefined;
	self.zarena_coin_panel_rampage_count = undefined;
	self.zarena_rampage_coin_count = undefined;
	return self.zarena_coin_generation;
}

zarena_coin_offer_current( coin )
{
	return !level.gameEnded && self zarena_waiting_for_revive() &&
	       isDefined( self.zarena_coin_generation ) && self.zarena_coin_generation == coin &&
	       isDefined( self.zarena_coin_panel_open ) && self.zarena_coin_panel_open;
}

zarena_coin_selection_allowed()
{
	return !isDefined( self.zarena_coin_checkout ) && !isDefined( self.zarena_purchase_pending ) &&
	       !isDefined( self.zarena_coin_pending ) &&
	       ( !isDefined( self.zarena_coins_spent ) || self.zarena_coins_spent < level.zarena_revive_token_limit ) &&
	       ( !isDefined( level.zarena_wipe_deadline ) || getTime() < level.zarena_wipe_deadline );
}

zarena_coin_open_checkout( selected, coin )
{
	if ( !self zarena_coin_offer_current( coin ) || !self zarena_coin_selection_allowed() )
		return;
	self.zarena_coin_checkout = selected;
	ui = self reviveTokenUi( 2 + int( selected == 2 ) );
	if ( !isDefined( ui ) || !ui )
	{
		self.zarena_coin_checkout = undefined;
		self iPrintLnBold( "Revive coin shop is unavailable. Please try again." );
	}
}

zarena_coin_purchase_sku( response )
{
	if ( response.size < 13 || response.size > 21 ||
	     getSubStr( response, 0, 12 ) != "purchaseSku_" || getSubStr( response, 12, 13 ) == "0" )
		return 0;
	for ( i = 12; i < response.size; i++ )
	{
		if ( !isSubStr( "0123456789", getSubStr( response, i, i + 1 ) ) )
			return 0;
	}
	sku = int( getSubStr( response, 12, response.size ) );
	if ( sku >= 65535 )
		return 0;
	return sku;
}

zarena_coin_menu_response( menu, response )
{
	if ( !isDefined( self.zarena_coin_panel_open ) || !self.zarena_coin_panel_open )
		return false;
	coin = self.zarena_coin_generation;
	if ( !self zarena_coin_offer_current( coin ) )
		return false;
	// Some menu banks report a numeric menu index. Accept only the known
	// checkout responses while this player's own offer is open.
	purchase = response.size >= 12 && getSubStr( response, 0, 12 ) == "purchaseSku_";
	if ( isDefined( self.zarena_coin_checkout ) )
	{
		if ( response == "cancelPurchase" && !isDefined( self.zarena_purchase_pending ) )
			self.zarena_coin_checkout = undefined;
		else if ( purchase && !isDefined( self.zarena_purchase_pending ) )
			self zarena_coin_purchase( response, coin );
		return purchase || response == "cancelPurchase" || response == "use_token" || response == "use_rampage_token";
	}
	// A late duplicate cannot create another transaction after checkout closes.
	if ( purchase || response == "cancelPurchase" )
		return true;
	if ( response == "use_token" || response == "use_rampage_token" )
	{
		if ( self zarena_coin_selection_allowed() )
		{
			self.zarena_coin_menu_requested = 1;
			if ( response == "use_rampage_token" )
				self.zarena_coin_menu_requested = 2;
		}
		return true;
	}
	return menu == "respawnpopupmenurevive";
}

zarena_coin_purchase( response, coin )
{
	if ( !self zarena_coin_offer_current( coin ) || !isDefined( self.zarena_coin_checkout ) ||
	     isDefined( self.zarena_purchase_pending ) )
		return;
	sku = zarena_coin_purchase_sku( response );
	rampage = sku == 48 || sku == 49 || sku == 24231;
	result = -1;
	if ( sku > 0 && rampage == ( self.zarena_coin_checkout == 2 ) &&
	     ( !isDefined( level.zarena_wipe_deadline ) || getTime() < level.zarena_wipe_deadline ) )
	{
		// The platform owns the price, wallet, inventory and idempotency key.
		// Start once; pending/unknown outcomes only poll the original request.
		self.zarena_purchase_pending = true;
		self.zarena_purchase_deadline = getTime() + 10000;
		result = self codol_zmReviveToken( 6, coin, sku );
		while ( result == 0 && self zarena_coin_offer_current( coin ) )
		{
			wait( 0.05 );
			if ( self zarena_coin_offer_current( coin ) )
				result = self codol_zmReviveToken( 7, coin, sku );
		}
	}
	// A late reply must not close or update the next life/offer's UI.
	if ( !self zarena_coin_offer_current( coin ) )
		return;
	self.zarena_coin_checkout = undefined;
	self.zarena_purchase_pending = undefined;
	self.zarena_purchase_deadline = undefined;
	self.zarena_coin_menu_requested = 0;
	if ( result == 1 )
	{
		// A checkout accepted before the deadline must leave time to use the
		// purchased coin, even when the wallet reply arrived at that deadline.
		if ( isDefined( level.zarena_wipe_deadline ) )
			level.zarena_wipe_deadline = max( level.zarena_wipe_deadline, getTime() + 5000 );
		count = self codol_zmReviveToken( 0, coin );
		self zarena_refresh_revive_panel( count, coin );
		codolprintln( "CoDOL zarena: purchased revive coin offer " + coin + " sku " + sku );
	}
	self reviveTokenUi( int( result == 1 ) );
	if ( result < 0 )
		self iPrintLnBold( "Revive coin purchase could not be confirmed. Check your balance and try again." );
}

zarena_close_revive_panel()
{
	if ( isDefined( self.zarena_coin_checkout ) )
		self reviveTokenUi( 0 );
	self.zarena_coin_checkout = undefined;
	if ( isDefined( self.zarena_coin_panel_open ) && self.zarena_coin_panel_open )
		self closeMenu( "respawnpopupmenurevive" );
	self.zarena_coin_panel_open = false;
	self.zarena_coin_menu_requested = 0;
	self.zarena_coin_force = false;
	self setClientDvar( "ui_tok_info", "0,0,0,0,0,0,0" );
	self setClientDvar( "ui_allow_ingamepurchase", "0" );
}

/* THE COIN PANEL ON A DOWN, NOT ONLY ON A DEATH.
 *
 * The panel used to be raised only from Callback_PlayerKilled, i.e. after the
 * bleed-out had already killed the player. Zombie Siege shows it the moment the
 * player is downed (_zombiemode_laststand.gsc revive_token_think runs under
 * endon "laststand_over"), because that is the only window where a coin is
 * still worth spending -- once dead, the coin merely buys a respawn.
 *
 * Same two keys and the same two native ops as the death panel: USE holds for
 * the ordinary coin, FRAG for the rampage coin (revive_token_think:393-414).
 * A committed coin here goes to revive_success(), the in-place stand-up, not to
 * the respawn-at-surface path. */
zarena_offer_down_revive_coin()
{
	self endon( "disconnect" );
	self endon( "laststand_over" );
	level endon( "zarena_end_game" );

	wait( 0.05 );
	if ( !self maps\mp\gametypes\_zarena_laststand::player_is_in_laststand() )
		return;
	armed = false;
	rampage_armed = false;
	held_since = -1;
	rampage_held_since = -1;
	down = self.downs;
	coin = self zarena_begin_coin_panel();
	down_started = getTime();
	/* The two queries are asynchronous; the panel body itself refuses to open
	 * until both answers are real (see zarena_refresh_revive_panel). */
	while ( self maps\mp\gametypes\_zarena_laststand::player_is_in_laststand() && self.downs == down &&
	        ( !isDefined( self.zarena_coin_pending ) || !self.zarena_coin_pending ) )
	{
		count = self codol_zmReviveToken( 0, coin );
		/* If an answer never turns real (no worker reply), the panel still has
		 * to appear: after 2.5 seconds open it with whatever is known. */
		if ( getTime() - down_started > 2500 )
			self.zarena_coin_force = true;
		self zarena_refresh_revive_panel( count, coin );
		/* DIAGNOSTIC: one line per distinct answer shows whether the native
		 * query ever becomes real during the down. */
		if ( !isDefined( self.zarena_coin_diag ) || self.zarena_coin_diag != count )
		{
			self.zarena_coin_diag = count;
			codolprintln( "CoDOL zarena: down coin query count=" + count + " down=" + down );
		}
		rampage_count = self.zarena_rampage_coin_count;
		if ( !isDefined( rampage_count ) || rampage_count < 0 )
			rampage_count = 0;

		if ( !self zarena_coin_selection_allowed() )
		{
			armed = false;
			rampage_armed = false;
			held_since = -1;
			rampage_held_since = -1;
			self.zarena_coin_menu_requested = 0;
			wait( 0.05 );
			continue;
		}
		use_pressed = self useButtonPressed();
		frag_pressed = self zarena_rampage_key_held();
		if ( !use_pressed )
		{
			armed = true;
			held_since = -1;
		}
		else if ( armed && held_since < 0 )
			held_since = getTime();
		if ( !frag_pressed )
		{
			rampage_armed = true;
			rampage_held_since = -1;
		}
		else if ( rampage_armed && rampage_held_since < 0 )
			rampage_held_since = getTime();

		selected = 0;
		if ( isDefined( self.zarena_coin_menu_requested ) && self.zarena_coin_menu_requested )
			selected = self.zarena_coin_menu_requested;
		else if ( held_since >= 0 && getTime() - held_since >= 650 )
			selected = 1;
		else if ( rampage_held_since >= 0 && getTime() - rampage_held_since >= 650 )
			selected = 2;

		if ( selected )
		{
			self.zarena_coin_menu_requested = 0;
			armed = false;
			rampage_armed = false;
			held_since = -1;
			rampage_held_since = -1;
			rampage = ( selected == 2 );
			codolprintln( "CoDOL zarena: down coin selected " + selected + " rampage " + int( rampage ) +
				" owned " + count + "/" + rampage_count );
			owned = count;
			if ( rampage )
				owned = rampage_count;
			if ( owned <= 0 )
			{
				self zarena_coin_open_checkout( selected, coin );
			}
			else if ( owned > 0 )
			{
				self.zarena_coin_pending = true;
				operation = 1 + 3 * int( rampage );
				result = self codol_zmReviveToken( operation, coin );
				self zarena_wait_for_down_coin( down, result, rampage, coin );
			}
		}
		wait( 0.05 );
	}
}

/* The in-place twin of zarena_wait_for_coin: the poll op is always the commit
 * op plus one (zm revive_token_think:432-437). */
zarena_wait_for_down_coin( down, result, rampage, coin )
{
	operation = 1 + 3 * int( rampage );
	while ( result == 0 && self maps\mp\gametypes\_zarena_laststand::player_is_in_laststand() && self.downs == down )
	{
		wait( 0.05 );
		result = self codol_zmReviveToken( operation + 1, coin );
	}
	self.zarena_coin_pending = undefined;
	if ( result == 1 )
	{
		if ( !isDefined( self.zarena_coins_spent ) )
			self.zarena_coins_spent = 0;
		self.zarena_coins_spent++;
		self zarena_close_revive_panel();
		codolprintln( "CoDOL zarena: down revive coin committed for down " + down + " rampage " + int( rampage ) );
		self maps\mp\gametypes\_zarena_laststand::revive_success( self, true, rampage );
		/* The regen thread idles through the down state now, but restart it
		 * anyway: a dead thread cannot be resumed, and this path also runs after a
		 * stand-up from the death panel. */
		self thread zarena_health_regen();
		self.zarenaLastDamageTime = getTime();
	}
	else
	{
		/* THE FAILED DEBIT WAS SILENT. The death path prints a line here; this one
		 * only cleared the pending flag, so pressing the rampage coin when its
		 * commit was refused looked like the key did nothing at all. */
		if ( result < 0 )
			self iPrintLnBold( "Revive coin could not be confirmed. Release the key before retrying." );
		codolprintln( "CoDOL zarena: down coin debit failed for down " + down +
			" rampage " + int( rampage ) + " result " + result );
		self.zarena_coin_pending = undefined;
		if ( isDefined( self.zarena_coin_panel_open ) && self.zarena_coin_panel_open )
		{
			self closeMenu( "respawnpopupmenurevive" );
			self.zarena_coin_panel_open = false;
		}
		self.zarena_coin_panel_count = -1;
	}
}

zarena_offer_revive_coin( death )
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	wait( 0.05 );
	if ( !self zarena_death_spectator( death ) )
		return;
	armed = false;
	rampage_armed = false;
	held_since = -1;
	rampage_held_since = -1;
	coin = self zarena_begin_coin_panel();
	previous_count = undefined;
	last_prompt = getTime() - 5000;
	query_started = getTime();
	while ( self zarena_waiting_for_revive() && self.zarena_death_number == death )
	{
		if ( !isDefined( self.zarena_coin_pending ) )
		{
			count = self codol_zmReviveToken( 0, coin );
			if ( getTime() - query_started >= 2500 )
				self.zarena_coin_force = true;
			self zarena_refresh_revive_panel( count, coin );
			rampage_count = self.zarena_rampage_coin_count;
			if ( !isDefined( rampage_count ) || rampage_count < 0 )
				rampage_count = 0;
			if ( ( count >= 0 || getTime() - query_started >= 2000 ) &&
			     ( !isDefined( previous_count ) || previous_count != count || getTime() - last_prompt >= 5000 ) )
			{
				if ( !isDefined( previous_count ) || previous_count != count )
					codolprintln( "CoDOL zarena: revive coin stock " + count + " rampage " + rampage_count + " for death " + death );
				previous_count = count;
				last_prompt = getTime();
				/* NO HINT WHEN A COIN IS AVAILABLE. The respawnpopupmenurevive
				 * panel is already on screen and carries its own localized
				 * key instructions under each coin ("长按 E 键使用复活币…",
				 * "按住 2 或者鼠标中键 购买狂暴复活币"), so the server-side
				 * iPrintLnBold that used to sit here printed an English line
				 * across the top of the screen saying the same thing. Only the
				 * states the panel CANNOT express still speak: out of coins, or
				 * an inventory that could not be read. */
				if ( count <= 0 && rampage_count <= 0 )
				{
					if ( count == 0 )
						self iPrintLnBold( "No revive coins. A support teammate can still revive you." );
					else
						self iPrintLnBold( "Revive coin inventory is unavailable. Checking again..." );
				}
			}
			/* TWO COINS, TWO KEYS. zm holds USE for the ordinary coin and FRAG
			 * for the rampage coin (revive_token_think, :393-414). The panel
			 * also reports its own "use_token"/"use_rampage_token" responses,
			 * which arrive through zarena_coin_menu_* below. Both paths end in
			 * the same selection value the native op expects. */
			if ( !self zarena_coin_selection_allowed() )
			{
				armed = false;
				rampage_armed = false;
				held_since = -1;
				rampage_held_since = -1;
				self.zarena_coin_menu_requested = 0;
				wait( 0.05 );
				continue;
			}
			use_pressed = self useButtonPressed();
			frag_pressed = self zarena_rampage_key_held();
			if ( !use_pressed )
			{
				armed = true;
				held_since = -1;
			}
			else if ( armed && held_since < 0 )
				held_since = getTime();
			if ( !frag_pressed )
			{
				rampage_armed = true;
				rampage_held_since = -1;
			}
			else if ( rampage_armed && rampage_held_since < 0 )
				rampage_held_since = getTime();
			selected = 0;
			if ( isDefined( self.zarena_coin_menu_requested ) && self.zarena_coin_menu_requested )
				selected = self.zarena_coin_menu_requested;
			else if ( held_since >= 0 && getTime() - held_since >= 650 )
				selected = 1;
			else if ( rampage_held_since >= 0 && getTime() - rampage_held_since >= 650 )
				selected = 2;
			if ( selected )
			{
				self.zarena_coin_menu_requested = 0;
				armed = false;
				rampage_armed = false;
				held_since = -1;
				rampage_held_since = -1;
				rampage = ( selected == 2 );
				codolprintln( "CoDOL zarena: death coin selected " + selected + " rampage " + int( rampage ) +
					" owned " + count + "/" + rampage_count );
				owned = count;
				if ( rampage )
					owned = rampage_count;
				if ( owned <= 0 )
				{
					self zarena_coin_open_checkout( selected, coin );
				}
				else if ( owned > 0 && ( !isDefined( level.zarena_wipe_deadline ) || getTime() < level.zarena_wipe_deadline ) )
				{
					if ( isDefined( self zarena_revive_landing() ) )
					{
						/* Keep the match alive until this debit has a definite result. */
						self.zarena_coin_pending = true;
						operation = 1 + 3 * int( rampage );
						result = self codol_zmReviveToken( operation, coin );
						self zarena_wait_for_coin( death, result, rampage, coin );
					}
					else
						self iPrintLnBold( "No safe revive point yet. Try again shortly." );
				}
			}
		}
		wait( 0.05 );
	}
}

/* Confirm one debit. `operation` is the commit op that started it (1 ordinary,
 * 4 rampage) and the poll op is always operation+1 -- the same pairing zm uses
 * (revive_token_think :432-437). Polling with a fixed 2 would confirm only the
 * ordinary coin and leave a rampage purchase hanging forever. */
zarena_wait_for_coin( death, result, rampage, coin )
{
	operation = 1 + 3 * int( rampage );
	while ( result == 0 && self zarena_waiting_for_revive() && self.zarena_death_number == death )
	{
		wait( 0.05 );
		result = self codol_zmReviveToken( operation + 1, coin );
	}
	if ( result == 1 )
	{
		if ( !isDefined( self.zarena_coins_spent ) )
			self.zarena_coins_spent = 0;
		self.zarena_coins_spent++;
		self zarena_close_revive_panel();
		codolprintln( "CoDOL zarena: revive coin committed for death " + death + " rampage " + int( rampage ) );
		// A committed coin remains attached to this death until a landing is usable.
		while ( self zarena_waiting_for_revive() && self.zarena_death_number == death )
		{
			landing = self zarena_revive_landing();
			if ( isDefined( landing ) )
			{
				self zarena_spawn_revived( landing );
				/* Same protection window as the in-place stand-up. */
				self thread maps\mp\gametypes\_zarena_laststand::revive_token_feedback( rampage );
				break;
			}
			wait( 0.1 );
		}
	}
	else if ( result < 0 )
		self iPrintLnBold( "Revive coin could not be confirmed. Release USE before retrying." );
	self.zarena_coin_pending = undefined;
}

zarena_watch_team_wipe()
{
	level endon( "zarena_end_game" );
	level.zarena_wipe_deadline = undefined;
	for ( ;; )
	{
		if ( zarena_has_living_player() )
			level.zarena_wipe_deadline = undefined;
		else if ( !isDefined( level.zarena_wipe_deadline ) )
		{
			// The down already offered 45 seconds for rescue and checkout.
			// Retain a final coin window; pending transactions remain protected.
			level.zarena_wipe_deadline = getTime() + 10000;
			codolprintln( "CoDOL zarena: wipe window time " + getTime() + " deadline " + level.zarena_wipe_deadline );
		}
		else if ( getTime() >= level.zarena_wipe_deadline && !zarena_has_pending_coin() )
		{
			level thread maps\mp\gametypes\_zarena_pve::finish_match( false, "team_wipe" );
			return;
		}
		wait( 0.1 );
	}
}

zarena_has_living_player()
{
	foreach ( player in getPlayers() )
	{
		if ( isDefined( player ) && player.sessionteam == "allies" &&
		     ( isAlive( player ) || ( isDefined( player.zarena_spawn_in_progress ) && player.zarena_spawn_in_progress ) ||
		       ( isDefined( player.zarena_boundary_recovery ) && player.zarena_boundary_recovery ) ) )
			return true;
	}
	return false;
}

zarena_has_pending_coin()
{
	foreach ( player in getPlayers() )
	{
		if ( isDefined( player ) && player zarena_waiting_for_revive() &&
		     ( ( isDefined( player.zarena_coin_pending ) && player.zarena_coin_pending ) ||
	       ( isDefined( player.zarena_purchase_pending ) && player.zarena_purchase_pending &&
	         isDefined( player.zarena_purchase_deadline ) && getTime() < player.zarena_purchase_deadline ) ) )
			return true;
	}
	return false;
}

/* Death respawn, deliberately NOT the insertion. spawn_zarena_player is the
   FIRST-INSERTION sequence: backpack menu, cabin seat, five-second ride, the
   white blast and the logo card. Routing a death respawn through it put the
   player back in the elevator after every bite -- the "琚�抚灏告墦涓€鏋�洿鎺ュ湪鐢垫�
   浠撻噸鐢? report. A respawn is a fresh body at the authored surface marker
   with the same loadout and perks, nothing else. */
za_revive_dead()
{
	if ( !self zarena_waiting_for_revive() || isDefined( self.zarena_coin_pending ) ||
	     ( isDefined( self.zarena_boundary_recovery ) && self.zarena_boundary_recovery ) )
		return false;
	landing = self zarena_revive_landing();
	if ( !isDefined( landing ) )
		return false;
	self zarena_spawn_revived( landing );
	return true;
}

zarena_revive_landing()
{
	if ( level.gameEnded || ( isDefined( level.zarena_transitioning ) && level.zarena_transitioning ) ||
	     ( isDefined( self.zarena_spawn_in_progress ) && self.zarena_spawn_in_progress ) )
		return undefined;
	starts = maps\mp\gametypes\_zarena_host::region_starts( level.zarena_region );
	return za_pick_region_start( starts, self getEntityNumber(), self, [] );
}

zarena_spawn_revived( landing )
{
	self zarena_close_revive_panel();
	self.zarena_spawn_in_progress = true;
	self.zarena_respawn_requested = false;
	self.zarena_coin_pending = undefined;
	self thread respawn_at_surface( level.zarena_region, landing );
}

respawn_at_surface( region, landing )
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	starts = maps\mp\gametypes\_zarena_host::region_starts( region );

	self closeMenu();
	self closeInGameMenu();
	self cameraUnlink();
	self unlink();
	self.sessionteam = "allies";
	self.sessionstate = "playing";
	self.statusicon = "";
	self.laststand = false;
	self.maxhealth = 100;
	self.health = self.maxhealth;
	self.allowJump = true;
	self enableWeapons();
	self enableOffhandWeapons();
	self.ignoreme = false;
	self setDontTarget( false );

	self spawn( starts[ landing ], maps\mp\gametypes\_zarena_host::region_spawn_angles( region, landing ) );
	self maps\mp\gametypes\_zarena_team_skills::on_spawn();
	self maps\mp\gametypes\_zarena_gambler::on_spawn();
	self za_restore_skills();
	codolprintln( "CoDOL zarena respawn: " + region + " at " + self.origin );

	weapon = undefined;
	for ( attempt = 0; attempt < 30; attempt++ )
	{
		weapon = self give_loadout();
		if ( isDefined( weapon ) )
			break;
		wait( 0.5 );
	}
	if ( !isDefined( weapon ) )
		weapon = self give_default_pistol();
	if ( isDefined( weapon ) )
	{
		self setSpawnWeapon( weapon );
		self switchToWeapon( weapon );
	}
	/* ONLY an explicit pick grants skills (za_menu_responses sets
	 * zarena_backpack_selected). The bag field defaults to 0 for the loadout
	 * weapon before the pod, so granting here unconditionally handed every
	 * player the tank ladder at match start with no choice made
	 * ("鍒氬紑灞€鎴戝氨鏈夋妧鑳戒簡"). The respawn re-grant exists to repair the
	 * ClientSpawn extension wipe FOR A PICKED bag only. */
	if ( isDefined( self.zarena_backpack_bag ) )
		apply_bag_skills( self, self.zarena_backpack_bag );

	self.zarena_spawn_in_progress = false;
	if ( isDefined( self.zarena_skill_revive_fx ) && self.zarena_skill_revive_fx )
	{
		self.zarena_skill_revive_fx = undefined;
		self maps\mp\gametypes\_zarena_skill_fx::proc( 107, self.origin );
	}
	codolprintln( "CoDOL zarena: respawn complete state=" + self.sessionstate + " alive=" + isAlive( self ) + " origin=" + self.origin );

	self thread zarena_health_regen();
	self thread zarena_ammo_regen();
}

/* The insertion pods. The map authors the cabin geometry as
 * `script_model` targetname `zarena_pillar` with model `za_cb_power_core`
 * (the blue-ring core), one per shaft:
 *
 *   zarena_pillar  origin (-8832,-130,-77)   trapdoor_left/right at z=122
 *   zarena_pillar  origin (-8704,  30,-77)
 *   zarena_pillar  origin (-8576,-130,-77)
 *   zarena_pillar  origin (-8704,-290,-77)
 *
 * The ride endpoints are the map's OWN authored markers, not a guess.
 * zarena_addon_za_island.ff.zone carries eight script_origins tagged
 * script_noteworthy "player_intro_nodes", four at the bottom of each shaft
 * and four at the top:
 *
 *   intro_node1  (-8580.1, -128.6, -322)   me0_auto714  (-8580.1, -128.6, 134)
 *   intro_node2  (-8704,     29.9, -320)   me0_auto715  (-8704,     29.9, 136)
 *   intro_node3  (-8831.9, -128,   -320)   me0_auto713  (-8831.9, -128,   136)
 *   intro_node4  (-8704,   -289.9, -320)   me0_auto712  (-8704,   -289.9, 136)
 *
 * That is a 456-unit shaft, which is why the retail ride is about five
 * seconds and ours was three: the earlier build started the ride at the core
 * model's own height (z=-77), only 173 units. MEASURED: a run that rode from
 * z=-320 to 136 (worker log 902cc9d0) completed the climb and played through
 * four waves, so the authored bottom is usable.
 *
 * The one failure at that depth (worker log 27b28b6c) was NOT the coordinate:
 * its spawnTime 4500 landed BEFORE the engine logged CS_FREE->CS_CONNECTED,
 * i.e. the connection race the `begin` wait now prevents.
 *
 * The trigger_hurt (dmg 10000) at z=-368 is the shaft floor hazard, below
 * every intro node. */
zarena_is_coliseum()
{
	return getDvar( "mapname" ) == "za_coliseum";
}

/* The coliseum uses its authored four player start markers inside the arena
 * instead of the island's underground pod shafts. The map has no pod lift at
 * those island coordinates, so spawning there drops the player into the void
 * far outside the arena. */
coliseum_start_positions()
{
	starts = [];
	starts[ 0 ] = ( -68, 20, 268 );
	starts[ 1 ] = ( 20, 68, 268 );
	starts[ 2 ] = ( 68, -20, 268 );
	starts[ 3 ] = ( -20, -68, 268 );
	return starts;
}

coliseum_start_angles()
{
	angles = [];
	angles[ 0 ] = ( 0, 180, 0 );
	angles[ 1 ] = ( 0, 90, 0 );
	angles[ 2 ] = ( 0, 0, 0 );
	angles[ 3 ] = ( 0, 270, 0 );
	return angles;
}

get_pod_positions()
{
	if ( zarena_is_coliseum() )
		return coliseum_start_positions();
	pods = [];
	pods[ 0 ] = ( -8831.9, -128, -320 );
	pods[ 1 ] = ( -8704, 29.9, -320 );
	pods[ 2 ] = ( -8580.1, -128.6, -322 );
	pods[ 3 ] = ( -8704, -289.9, -320 );
	return pods;
}

/* Surface arrival points: the authored top markers, one per shaft. */
get_pod_surface_positions()
{
	if ( zarena_is_coliseum() )
		return coliseum_start_positions();
	pods = [];
	pods[ 0 ] = ( -8831.9, -128, 136 );
	pods[ 1 ] = ( -8704, 29.9, 136 );
	pods[ 2 ] = ( -8580.1, -128.6, 134 );
	pods[ 3 ] = ( -8704, -289.9, 136 );
	return pods;
}

/* Re-asserts the cabin seat every tick while the insertion sequence owns the
 * player. The shaft has no collision, so gravity would drop the player into
 * the trigger_hurt at z=-368 within a third of a second; this keeps the body
 * on the authored bottom marker until the ride starts. */
pin_to_seat()
{
	self endon( "disconnect" );
	while ( isDefined( self.zarena_seat_hold ) && self.zarena_seat_hold )
	{
		if ( !isAlive( self ) )
			return;
		self setOrigin( self.zarena_seat );
		wait( 0.05 );
	}
}

/* Coliseum first spawn: the arena map has no island lift shaft, so place the
 * player directly at one of its authored start markers with the chosen
 * loadout already armed. */
spawn_coliseum_player()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );

	self closeMenu();
	self closeInGameMenu();
	self cameraUnlink();
	self unlink();
	self.sessionteam = "allies";
	self.sessionstate = "playing";
	self.statusicon = "";
	self.laststand = false;
	self.maxhealth = 100;
	self.health = self.maxhealth;
	self.allowJump = true;
	self enableWeapons();
	self enableOffhandWeapons();
	self freezeControls( false );
	self.ignoreme = false;
	self setDontTarget( false );

	starts = coliseum_start_positions();
	angles = coliseum_start_angles();
	slot = self getEntityNumber() % starts.size;
	self spawn( starts[ slot ], angles[ slot ] );
	self maps\mp\gametypes\_zarena_team_skills::on_spawn();
	self maps\mp\gametypes\_zarena_gambler::on_spawn();
	self za_restore_skills();
	codolprintln( "CoDOL zarena coliseum: spawned player " + self getEntityNumber() + " at " + self.origin );

	weapon = undefined;
	for ( attempt = 0; attempt < 30; attempt++ )
	{
		weapon = self give_loadout();
		if ( isDefined( weapon ) )
			break;
		wait( 0.5 );
	}
	if ( !isDefined( weapon ) )
		weapon = self give_default_pistol();
	if ( isDefined( weapon ) )
	{
		self setSpawnWeapon( weapon );
		self switchToWeapon( weapon );
	}

	if ( isDefined( self.zarena_backpack_bag ) )
		apply_bag_skills( self, self.zarena_backpack_bag );

	self thread zarena_health_regen();
	self thread zarena_ammo_regen();
	self.zarena_spawn_in_progress = false;
	level.zarena_insertion_done = true;
	codolprintln( "CoDOL zarena: insertion complete state=" + self.sessionstate + " alive=" + isAlive( self ) + " origin=" + self.origin );
}

spawn_zarena_player()
{	self endon( "disconnect" );
	level endon( "zarena_end_game" );

	/* Initial and death-driven spawns can overlap when the engine emits its
	 * first player spawn late. A single lease keeps a spectator recovery or
	 * respawn from resetting the player while the insertion sequence is active. */
	if ( isDefined( self.zarena_spawn_in_progress ) && self.zarena_spawn_in_progress )
		return;
	self.zarena_spawn_in_progress = true;

	if ( zarena_is_coliseum() )
	{
		self spawn_coliseum_player();
		return;
	}

	/* ClientSpawn validates the spawn origin immediately.  A z=-520 origin is
	 * outside the playable collision and the native recovery path puts the
	 * player back at a surface spawn before script linking runs.  Always spawn
	 * at the authored surface point, then link at that exact origin (zero
	 * offset) and move the linked frame down into the blue-ring cabin. */
	pods = get_pod_positions();
	surface = get_pod_surface_positions();
	index = 0;
	if ( isDefined( self.zarena_backpack_bag ) )
		index = self.zarena_backpack_bag % pods.size;

	self closeMenu();
	self closeInGameMenu();

	self cameraUnlink();
	self unlink();
	self.sessionteam = "allies";
	self.sessionstate = "playing";
	self.statusicon = "";
	self.laststand = false;
	self.maxhealth = 100;
	self.health = self.maxhealth;
	self.allowJump = false;
	self disableOffhandWeapons();

	/* Seat the player with spawn(), which is the only placement path whose
	 * result the client has been observed to adopt: ClientSpawn memsets the
	 * client, sets ps.origin, runs BG_PlayerStateToEntityState and links the
	 * entity in one pass.
	 *
	 * MEASURED (worker log 27b28b6c): spawn() at the authored bottom marker
	 * (z=-320) does NOT stay there -- ClientSpawn validates the origin, finds
	 * no collision in the shaft, and the native recovery path rewrites it to
	 * the surface. The log line for that attempt reads
	 * `spawn (-8831.9, -128, 136)` even though the pod argument was -320.
	 *
	 * So the seat is taken in two steps: spawn() at the authored SURFACE
	 * marker (a valid, standable origin), then setOrigin down to the authored
	 * bottom marker. The same log shows that second step lands --
	 * `down at (-8831.9, -128, -320) player (-8831.9, -128, -320)` -- and a
	 * run that did exactly this (worker log 902cc9d0) rode the full span and
	 * played four waves. */
	self spawn( surface[ index ], ( 0, 180, 0 ) );
	self maps\mp\gametypes\_zarena_team_skills::on_spawn();
	self maps\mp\gametypes\_zarena_gambler::on_spawn();
	self za_restore_skills();
	codolprintln( "CoDOL zarena lift: spawn " + self.origin + " surface " + surface[ index ] + " pod " + pods[ index ] );

	/* HOLD THE SEAT. The shaft interior between the authored bottom marker
	 * (z=-320) and the trigger_hurt at z=-368 has no collision, so a player
	 * placed there falls. At g_gravity the 48 units to the hazard take about
	 * a third of a second, and the cabin sequence below is several seconds
	 * long, so the seat is re-asserted every frame by a pinner thread until
	 * the ride takes over. Without it the player would drop into the kill
	 * trigger during the blackout. */
	self.zarena_seat = pods[ index ];
	self.zarena_seat_hold = true;
	self thread pin_to_seat();
	self setOrigin( self.zarena_seat );
	wait( 0.2 );
	codolprintln( "CoDOL zarena lift: down actual " + self.origin );

	/* Grant the chosen backpack's weapon now, inside the cabin, so the ride
	 * shows an armed player. ClientSpawn above cleared the inventory, so this
	 * has to run after it. */
	weapon = undefined;
	for ( attempt = 0; attempt < 30; attempt++ )
	{
		weapon = self give_loadout();
		if ( isDefined( weapon ) )
			break;
		wait( 0.5 );
	}
	if ( !isDefined( weapon ) )
		weapon = self give_default_pistol();
	if ( isDefined( weapon ) )
	{
		self setSpawnWeapon( weapon );
		self switchToWeapon( weapon );
	}

	/* RE-GRANT THE BACKPACK PERKS. ClientSpawn above ran
	 * CODOL_PlayerStateExtClearClientPerks, which wipes every perk in the
	 * playerState extension. The grant apply_bag_skills did before the spawn
	 * is therefore gone by now, which is exactly why the skills stopped
	 * working after the spawn order changed. Re-apply here, inside the cabin,
	 * so the perks are live for the whole ride and the match -- but only for
	 * an EXPLICIT pick: the bag field sits at the default 0 until the menu
	 * answer lands, and granting that handed out the tank ladder to a player
	 * who never chose ("鍒氬紑灞€鎴戝氨鏈夋妧鑳戒簡"). */
	if ( isDefined( self.zarena_backpack_bag ) )
		apply_bag_skills( self, self.zarena_backpack_bag );

	/* Close the shaft view while the client streams the cabin geometry. */
	black = newClientHudElem( self );
	black.x = 0;
	black.y = 0;
	black.horzAlign = "fullscreen";
	black.vertAlign = "fullscreen";
	black.foreground = true;
	black.hidewheninmenu = true;
	black.sort = 100;
	black setShader( "black", 640, 480 );
	black.alpha = 1;
	self freezeControls( true );

	/* Hold inside the pod with the blackout still up: the client needs a beat
	 * to stream the cabin and its blue ring before the reveal, otherwise the
	 * fade-out lands on an untextured frame and the player never sees the
	 * pod at all. */
	wait( 2.5 );
	black fadeOverTime( 0.35 );
	black.alpha = 0;
	wait( 0.35 );
	black destroy();

	/* Let the player look around the cabin before the ride starts. */
	wait( 2.0 );

	/* RIDE UP. The previous version called spawn() a second time, which is a
	 * teleport: ClientSpawn memsets the client and writes the origin in one
	 * pass, so the player was inside the cabin and then instantly on the
	 * surface with nothing in between -- reported as "榛戜簡浠ュ悗绔嬮┈鐬�Щ鍒板湴琛?.
	 *
	 * setOrigin is the path that can show motion. PlayerCmd_setOrigin
	 * (asmsource/_g_client_script_cmd_mp.asm:218-300) writes ps.origin,
	 * bumps the teleport timestamp, XORs the teleport bit at ps+0xb0, runs
	 * BG_PlayerStateToEntityState and SV_LinkEntity -- so each step is a
	 * complete, client-adopted state rather than a raw field poke. Stepping
	 * it every tick over the shaft height gives the client a continuous
	 * climb to interpolate.
	 *
	 * The span is the map's authored one: intro_node (z=-320) to the top
	 * marker (z=136), 456 units, which is the retail ride length. The
	 * earlier build rode from the core model at z=-77 and covered only 173
	 * units, which is why it felt short.
	 *
	 * The blackout is already gone by now (it was destroyed before the
	 * look-around wait), so the climb is visible. */
	self.zarena_seat_hold = false;
	seat = pods[ index ];
	start_z = seat[ 2 ];
	end_z = surface[ index ][ 2 ];
	ride_seconds = 5.0;
	steps = 100;
	step_z = ( end_z - start_z ) / steps;
	step_wait = ride_seconds / steps;

	/* The authored ride sound: the pod starting to raise, plus the crowd bed
	 * heard through the tube. The end cue fires when the climb finishes. */
	maps\mp\gametypes\_zarena_present::ride_sound_start( self );

	/* THE WHITE BLAST LEADS THE ARRIVAL by about a second: retail fires it
	 * while the pod is still breaking the surface, not after it lands. The
	 * element is created inside the climb (20 of the 100 steps out, 20 x
	 * 0.05 s = 1.0 s early), holds white over the last second of the climb
	 * and the landing, then fades over the logo. */
	flash = undefined;
	for ( step = 1; step <= steps; step++ )
	{
		if ( !isAlive( self ) )
			break;
		self setOrigin( ( seat[ 0 ], seat[ 1 ], start_z + step_z * step ) );
		if ( step == steps - 20 && !isDefined( flash ) )
		{
			flash = newClientHudElem( self );
			flash.x = 0;
			flash.y = 0;
			flash.horzAlign = "fullscreen";
			flash.vertAlign = "fullscreen";
			flash.foreground = true;
			flash.hidewheninmenu = true;
			flash.sort = 100;
			flash setShader( "white", 640, 480 );
			flash.alpha = 1;
		}
		wait( step_wait );
	}
	/* Land exactly on the authored surface point so the last frame matches
	 * what the arrival beat expects. */
	self setOrigin( surface[ index ] );
	maps\mp\gametypes\_zarena_present::ride_sound_end( self );
	wait( 0.1 );
	codolprintln( "CoDOL zarena lift: up actual " + self.origin );

	if ( isDefined( flash ) )
	{
		/* End the first-person blur with the white card, before cutting away. */
		self shellshock( "flashbang_mp", 0.6 );
		flash fadeOverTime( 0.6 );
		flash.alpha = 0;
		wait( 0.6 );
		self stopShellShock();
		flash destroy();
	}

	/* The arrival camera opens and closes the island title on the same beat. */
	focus = ( 0, 0, 0 );
	for ( i = 0; i < surface.size; i++ )
		focus += surface[ i ];
	focus = focus * ( 1.0 / surface.size );
	maps\mp\gametypes\_zarena_host::arrival_camera( self, focus, 3.0 );

	/* THE OPENING BOSS IDLES. The package's gametypes/ol_island_bosses.gsc
	 * declares opening() = playbossidle("pirate", ...) + playbossidle("kraken",
	 * ...), i.e. the two bosses are shown holding their idle pose while the
	 * player arrives. Level-wide, so it runs once from this thread. */
	self thread maps\mp\gametypes\_zarena_host::opening_once();

	/* Start the opening address after the shared title and camera beat. */
	self thread maps\mp\gametypes\_zarena_present::match_intro( self );

	self zarena_wait_flag( "zarena_intro_movable", 15 );
	self freezeControls( false );
	self enableOffhandWeapons();
	self.allowJump = true;

	self zarena_wait_flag( "zarena_intro_done", 60 );

	self thread zarena_health_regen();
	self thread zarena_ammo_regen();

	/* The backpack was already chosen before the pod (delayed_initial_spawn),
	 * and the weapon is granted before the seat so the cabin shows an armed
	 * player. Nothing loadout-related is left to do here. */
	self.zarena_spawn_in_progress = false;
	level.zarena_insertion_done = true;
	codolprintln( "CoDOL zarena: insertion complete state=" + self.sessionstate + " alive=" + isAlive( self ) + " origin=" + self.origin );
}

/* One bounded wait for an intro-stage notify on this player. GSC has no
   timed waittill, so the helper fires the same notify on the SAME entity
   after `seconds`; the caller sees exactly one notify either way. */
zarena_wait_flag( message, seconds )
{
	self endon( "disconnect" );
	thread zarena_flag_timeout( self, message, seconds );
	self waittill( message );
}

/* THE HEALTH REGEN. zm carries the same thread because its gametype root
   never starts the multiplayer _healthoverlay::playerHealthRegen either --
   without it every nonlethal bite is permanent ("鍙椾激鍚庤�閲忎笉浼氳嚜鍔ㄥ洖澶?).
   Retail rule: after player_health_regen_delay (5 s) without taking damage,
   health climbs back to max. The client owns its damage overlay; this is
   health-only. Restarted at every spawn and every revive. */
zarena_health_regen()
{
	self notify( "zarena_health_regen_replaced" );
	self endon( "zarena_health_regen_replaced" );
	level endon( "zarena_end_game" );
	self endon( "death" );
	self endon( "disconnect" );
	/* NO endon "player_downed" AND NO endon "zarena_regen_restart". Ending the
	 * thread on the down state meant every revive had to remember to start a new
	 * one; the coin path stood the player up and the regen stayed dead, which is
	 * "复活币复活之后 玩家不自动回血". The loop now simply idles while the player is
	 * down and resumes by itself, so any revive path works. */

	for ( ;; )
	{
		wait( 0.1 );
		if ( !isAlive( self ) || self.laststand || self.health <= 0 || self.health >= self.maxhealth )
			continue;
			if ( !isDefined( self.zarenaLastDamageTime ) || getTime() - self.zarenaLastDamageTime < self maps\mp\gametypes\_zarena_team_skills::regen_delay() )
				continue;

			self.health += self maps\mp\gametypes\_zarena_team_skills::regen_amount();
		if ( self maps\mp\gametypes\_zarena_skills::has( 105 ) )
			self maps\mp\gametypes\_zarena_skill_fx::proc( 105, self.origin );
		if ( self.health > self.maxhealth )
			self.health = self.maxhealth;
	}
}

/* THE AMMO REPLENISH. The island's own contract -- the host says it right
   after the first kill ("涓嶇敤鎷呭績瀛愬脊 鍦ㄨ繖涓�矝涓婁綘姘歌繙涓嶄細缂哄皯寮硅嵂鐨?): the
   carried weapons' reserve tops back up on a steady clock, so the player
   never locks out of the fight. Only the reserve is refilled; the clip stays
   manual. Restarted wherever the health regen is (spawn and revival), since
   the loadout list is re-resolved on every spawn. */
/* The retail myAmmoRecharge GFx component reads the per-client 3445 dvar. */
zarena_reserve_arrow()
{
	if ( isDefined( self.zarena_reserve_arrow ) )
	{
		self.zarena_reserve_arrow destroy();
		self.zarena_reserve_arrow = undefined;
	}
	self setClientDvar( "3445", "0" );
}

zarena_reserve_arrow_pulse()
{
	self notify( "zarena_ammo_pulse" );
	self endon( "disconnect" );
	self endon( "zarena_ammo_pulse" );
	self setClientDvar( "3445", "1" );
	wait 0.6;
	self setClientDvar( "3445", "0" );
}

zarena_ammo_regen()
{
	level endon( "zarena_end_game" );
	self endon( "death" );
	self endon( "disconnect" );
	self thread zarena_reserve_arrow();

	/* THE RETAIL PACE (handover doc 浜や粯-TESTOL 20261121 搂4): the reserve
	 * arrow is resident from the start and refills through the pre-wave
	 * window too, about one second per tick and at most ten reserve rounds
	 * per tick. giveMaxAmmo also tops the clip, so the clip is restored
	 * after the stock cap is read; the clip itself stays manual. */
	for ( ;; )
	{
		wait( 1.0 );
		if ( !isAlive( self ) || self.laststand )
			continue;
		if ( !isDefined( self.zarena_loadout_weapons ) )
			continue;
		restocked = false;
		for ( i = 0; i < self.zarena_loadout_weapons.size; i++ )
		{
			weapon = self.zarena_loadout_weapons[ i ];
			clip = self getweaponammoclip( weapon );
			old_stock = self getweaponammostock( weapon );
			self giveMaxAmmo( weapon );
			maxstock = self getweaponammostock( weapon );
			stock = old_stock + 10;
			if ( stock > maxstock )
				stock = maxstock;
			self setweaponammostock( weapon, stock );
			self setweaponammoclip( weapon, clip );
			if ( stock > old_stock )
				restocked = true;
		}
		if ( restocked )
			self thread zarena_reserve_arrow_pulse();
	}
}

zarena_flag_timeout( player, message, seconds )
{
	wait( seconds );
	if ( isDefined( player ) )
		player notify( message );
}

get_spawn_point()
{
	names = [];
	names[ 0 ] = "mp_tdm_spawn_allies_start";
	names[ 1 ] = "mp_dm_spawn";
	names[ 2 ] = "mp_tdm_spawn";
	names[ 3 ] = "info_player_start";

	for ( i = 0; i < names.size; i++ )
	{
		points = getEntArray( names[ i ], "classname" );
		if ( points.size > 0 )
			return points[ randomInt( points.size ) ];
	}

	return undefined;
}

/* THE WAVE LOOP.
   ready (3440 counts down, 3444 drained) -> active (3441/3444 live) -> clear
   (3443 arms after the second wave clears). The actor-spawning workstream
   replaces the active phase's fixed cadence with real spawn/liveness
   accounting; everything the client reads already runs through the dvars. */
zarena_wave_loop()
{
	level endon( "zarena_end_game" );

	// The shipped tables end at their last wave; unlimited keeps looping its
	// table. The difficulty tier selects the loop count.
	final_wave = level.zarena_total_waves;
	endless = level.zarena_difficulty == 2;

	/* NORMAL CAMPAIGN ENTRY: wave 1.
	 *
	 * The default was 17 while the kraken fight was being debugged, so a launch
	 * went straight to the boss and skipped the campaign. The kraken is
	 * hard-wired to wave 17 (run_wave's "wave == 17" arm) and the host schedule
	 * declares campaignwaves(17) (gametypes/ol_island_waves.gsc), so a normal run
	 * from 1 still reaches the boss on its own final wave -- nothing is lost by
	 * going back to the shipped entry point.
	 *
	 * zarena_start_wave is kept as a dvar for deliberate dev jumps (a value above
	 * 1 skips the pacing before that wave). The default is the shipped entry
	 * point, 1, except while the fortress defense wave is being tested: the run
	 * opens on wave 13, and the jump's own region transfer lands the squad in
	 * the fortress. Set it back to 1 when the test is over. */
	start_wave = getDvarInt( "zarena_start_wave", 1 );
	if ( start_wave < 1 )
		start_wave = 1;
	if ( start_wave > final_wave )
		start_wave = final_wave;
	/* run_wave reads this to decide whether the retail pacing gap and countdown
	 * are dead air (they are, when the match was dropped into the middle of the
	 * table) or part of the experience (they are, from wave 1). */
	level.zarena_start_wave_used = start_wave;
	if ( start_wave > 1 )
	{
		codolprintln( "CoDOL zarena: starting at wave " + start_wave + " of " + final_wave + " (dev jump)" );

		/* A JUMP ENTERS IN ITS REGION. The insertion ride always ends at the
		 * beach pods and a region only changes on a wave-clear transfer, so a
		 * jump to 13 used to leave the squad on the beach while the fortress
		 * lanes spawned the wave -- the jump opened "in" the fortress on the
		 * HUD but the team was not there and the spawns were unreachable. Move
		 * the team exactly like a played-through run does, before wave one of
		 * the jump opens. */
		jump_region = maps\mp\gametypes\_zarena_pve::region_for_wave( start_wave );
		if ( jump_region != level.zarena_region )
		{
			if ( !za_transition_region( start_wave, jump_region ) )
				codolprintln( "CoDOL zarena: dev jump to wave " + start_wave + " could not transfer to " + jump_region );
		}
	}

	for ( ;; )
	{
		for ( wave = start_wave; wave <= final_wave; wave++ )
		{
			run_wave( wave );
			if ( level.gameEnded )
				return;
			if ( !endless && wave == final_wave )
			{
				/* OWN THREAD, ALWAYS. finish_match notifies "zarena_end_game",
				 * and that notify terminates every thread that declared
				 * endon on it -- including the one running finish_match. This
				 * loop declares exactly that endon, so a direct call died at
				 * the notify and never reached its own record/exitLevel lines:
				 * the boss outro played, the corpses were swept, and the match
				 * simply sat there with no result screen. */
				level thread maps\mp\gametypes\_zarena_pve::finish_match( true, "campaign_cleared" );
				return;
			}
		}
	}
}

run_wave( wave )
{
	level endon( "zarena_end_game" );

	rows = wave_rows( wave );
	spawns = maps\mp\gametypes\_zarena_waves::wave_spawn_total( level.zarena_difficulty, wave );

	/* RETAIL RHYTHM. The wave clears, the end beat plays, five quiet seconds
	 * pass, and only then the next wave's countdown window opens (the user:
	 * "回合结束了 然后等5秒 然后再进行读秒波次时间"). The first wave, which
	 * follows the insertion address directly, keeps no gap. */
	if ( wave >= 2 )
	{
		wait( 5.0 );
		if ( level.gameEnded )
			return;
	}

	// Ready phase: publish the absolute next-wave deadline the client turns
	// into ZARENA_NEXT_WAVE_IN / ZARENA_NUMBER_SECONDS. 3454 = the HUD's
	// between-waves flag (1 while the countdown runs; see the connect note).
	ready_ms = maps\mp\gametypes\_zarena_waves::ready_seconds( wave ) * 1000;
	deadline = gettime() + ready_ms;
	level.zarena_chest_ready_until = deadline;
	maps\mp\gametypes\_zarena_waves::set_dvar( "3440", deadline );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3441", level.zarena_current_wave );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3444", 0 );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3454", 1 );

	/* THE FORTRESS DEFENSE WAVE. The horde is placed inside the fortress
	 * before the countdown opens, and the squad is held with it: the retail
	 * fortress wave is cleared where it stands, not streamed in from the two
	 * usable entrances. The remaining count stays 0 until the wave opens. */
	defense_staged = maps\mp\gametypes\_zarena_pve::stage_defense_wave( wave, spawns );
	if ( defense_staged )
	{
		maps\mp\gametypes\_zarena_waves::set_dvar( "3444", 0 );
		zarena_hold_players( true );
	}

	// Announcer: the countdown call, then the between-wave filler. Both are
	// the island's own ZA_M1_ lines. They run on their own thread WITH a gap:
	// playLocalSound on one client replaces the sound still playing, so two
	// lines fired back-to-back cut each other and the host audibly "skips"
	// half the script -- the "寰堝璇濅富鎸佷汉鐩存帴灏辫繃浜? report.
	level thread zarena_ready_announcer( wave );

	// THE BACKPACK TIP. Between waves (never before the first) the retail HUD
	// shows the "按开键可以更换背包" reminder a few seconds into the window.
	if ( wave >= 2 )
		level thread maps\mp\gametypes\_zarena_present::backpack_tip();

	wait( ready_ms / 1000.0 );
	level.zarena_chest_ready_until = undefined;
	if ( level.gameEnded )
	{
		if ( defense_staged )
			zarena_hold_players( false );
		return;
	}

	/* THE COUNTDOWN END IS THE RELEASE. The squad and the staged horde start
	 * moving the moment the timer hits zero; the wave-start banner below is
	 * presentation and must not hold either side. */
	if ( defense_staged )
	{
		level.zarena_wave_active = true;
		maps\mp\gametypes\_zarena_pve::release_defense_wave();
		zarena_hold_players( false );
	}

	// Active phase: the skill window expires without delaying the wave.
	za_close_skill_menus();
	level.zarena_current_wave = wave;
	/* A staged roster reports the bodies that actually made it onto the map,
	 * not the table budget: the fortress anchors can run out. */
	if ( defense_staged )
		spawns = level.zarena_target_total;
	level.zarena_wave_remaining = spawns;
	maps\mp\gametypes\_zarena_waves::set_dvar( "3441", wave );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3444", spawns );
	maps\mp\gametypes\_zarena_waves::set_dvar( "3454", 0 );
	publish_skill_slots();

	// THE WAVE-START BEAT. The skull banner with the localized wave-start
	// text, the warning sting, the host's "battle begins" line, and only then
	// the spawns -- the retail order.
	maps\mp\gametypes\_zarena_present::wave_start_banner();
	maps\mp\gametypes\_zarena_announcer::wave_start( wave );

	wait( 3.0 );
	if ( level.gameEnded )
	{
		if ( defense_staged )
			zarena_hold_players( false );
		return;
	}

	/* The wave is open: release the squad and the staged roster together. */
	if ( defense_staged )
		zarena_hold_players( false );

	// Boss waves: the shipped table marks its own boss rows, and each region
	// ends on one. They run through the PvE module's boss path instead of the
	// ordinary spawn budget.
	if ( wave == 17 )
	{
		level thread maps\mp\gametypes\_zarena_present::boss_intro( "kraken" );
		maps\mp\gametypes\_zarena_pve::run_boss_wave( wave, "kraken" );
	}
	else if ( wave_is_boss( wave, rows ) )
	{
		level thread maps\mp\gametypes\_zarena_present::boss_intro( "region_boss" );
		maps\mp\gametypes\_zarena_pve::run_boss_wave( wave, "region_boss" );
	}
	else
		maps\mp\gametypes\_zarena_pve::run_wave( wave, rows, spawns );
	if ( level.gameEnded )
		return;

	// Clear phase: wave ended. ZARENA_WAVE_END; the skill hint arms after
	// waves 2/4/6/8/10/12 per the shipped schedule (handover doc 浜や粯-TESTOL
	// 20261121 搂4; the client's own 3443 contract agrees). The user-visible
	// complaint was the auto-granted start skills (the pre-pod pick
	// grants the picked bag's own skills by design), not the hint timing.
	level.zarena_wave_remaining = 0;
	maps\mp\gametypes\_zarena_waves::set_dvar( "3444", 0 );
	maps\mp\gametypes\_zarena_present::wave_clear_intro();
	next_region = maps\mp\gametypes\_zarena_pve::region_for_wave( wave + 1 );
	if ( next_region != level.zarena_region )
	{
		cleared_at = getTime();
		wait( 5 );
		if ( level.gameEnded )
			return;
		codolprintln( "CoDOL zarena: wave " + wave + " cleared " + ( getTime() - cleared_at ) + " ms before transfer to " + next_region );
		// Let a fully dead team use its coin window before trying to move regions.
		while ( !zarena_has_living_player() )
			wait( 0.1 );
		if ( !za_transition_region( wave + 1, next_region ) )
		{
			/* Own thread: run_wave declares endon("zarena_end_game"), so a
			 * direct call would be terminated by finish_match's own notify. */
			level thread maps\mp\gametypes\_zarena_pve::finish_match( false, "region_unavailable" );
			return;
		}
	}
	// THE SKILL WAVES POP THE MENU (handover doc 搂4: "绗?2 娉㈡竻鍦哄悗閫夋妧鑳?,
	// "绗?4銆?銆?2 娉㈠厛鎹㈠尯鍐嶅脊鑿滃崟"). The announcer line alone left the
	// player without a page to answer ("娌℃湁鐣岄潰寮瑰嚭鏉ヨ�鎴戦€夋嫨鎶€鑳?).
	if ( wave == 2 || wave == 4 || wave == 6 || wave == 8 || wave == 10 || wave == 12 || wave == 13 )
	{
		players = getPlayers();
		for ( pi = 0; pi < players.size; pi++ )
		{
			if ( !isDefined( players[ pi ] ) || !isAlive( players[ pi ] ) )
				continue;
			/* THE GAMBLER LADDER HAS NO PAGE. Its fifth backpack is not one of
			 * the four rows the client's level-up page renders (doc 4.4), and
			 * can_pick() refuses every 4xx id, so a gambler on that page could
			 * only pick a wrong ladder. Once the pact is taken at the crystal
			 * the roll replaces the page; before that the page stays open as
			 * the ordinary fallback. */
			if ( players[ pi ] maps\mp\gametypes\_zarena_gambler::offer_roll( wave ) )
				continue;
			players[ pi ] za_open_skill_menu( wave );
		}
	}
	if ( wave == 2 || wave == 4 || wave == 6 || wave == 8 || wave == 10 || wave == 12 || wave == 13 )
	{
		/* The published 3443 flag is a one-shot latch, the voice is not: retail
		 * reads the upgrade line at EVERY skill window, so the announcer call
		 * moved out of the latch (the "选择技能的波次播报员会说升级时间到了"
		 * line was heard once per match). */
		if ( !level.zarena_skill_hint )
		{
			level.zarena_skill_hint = 1;
			maps\mp\gametypes\_zarena_waves::set_dvar( "3443", 1 );
		}
		maps\mp\gametypes\_zarena_announcer::skill_upgrade( wave );
	}
}

// Check the authored marks before committing a transition for the whole team.
za_pick_region_start( starts, preferred, player, used )
{
	players = getPlayers();
	for ( offset = 0; offset < starts.size; offset++ )
	{
		i = ( preferred + offset ) % starts.size;
		if ( isDefined( used[ i ] ) || !canSpawn( starts[ i ] ) )
			continue;
		occupied = false;
		for ( j = 0; j < players.size; j++ )
		{
			other = players[ j ];
			if ( isDefined( other ) && other != player && isAlive( other ) && distanceSquared( other.origin, starts[ i ] ) < 48 * 48 )
				occupied = true;
		}
		if ( occupied )
			continue;
		trace = bulletTrace( starts[ i ] + ( 0, 0, 8 ), starts[ i ] - ( 0, 0, 64 ), false, player );
		if ( isDefined( trace ) && trace[ "fraction" ] < 1 && trace[ "normal" ][ 2 ] >= 0.5 )
			return i;
	}
	return undefined;
}

za_transition_region( next_wave, region )
{
	/* THE OLD REGION'S ENEMIES DO NOT TRAVEL. Retirement used to be somebody
	 * else's job, so a squad that moved on left the previous area's actors
	 * standing in their last path position, frozen and unkillable-looking
	 * ("转场过去的时候怪是固定在地图上的"). Cull before the teleport so the new
	 * region starts from its own authored spawn rooms. */
	maps\mp\gametypes\_zarena_pve::cull_enemies();
	starts = maps\mp\gametypes\_zarena_host::region_starts( region );
	players = getPlayers();
	travelers = [];
	landings = [];
	used = [];
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( !isDefined( player ) || !isAlive( player ) )
			continue;
		landing = za_pick_region_start( starts, i, player, used );
		if ( !isDefined( landing ) )
		{
			codolprintln( "CoDOL zarena: no free authored start for region " + region );
			return false;
		}
		used[ landing ] = true;
		landings[ travelers.size ] = landing;
		travelers[ travelers.size ] = player;
	}
	if ( travelers.size < 1 )
		return false;

	level.zarena_transitioning = true;
	for ( i = 0; i < travelers.size; i++ )
	{
		player = travelers[ i ];
		landing = landings[ i ];
		player freezeControls( true );
		player setOrigin( starts[ landing ] );
		player setPlayerAngles( maps\mp\gametypes\_zarena_host::region_spawn_angles( region, landing ) );
		codolprintln( "CoDOL zarena: transferred to " + region + " at " + player.origin );
	}
	maps\mp\gametypes\_zarena_pve::publish_region( next_wave );
	/* The transfer reading plays over the region camera: the cavern's Foster
	 * line, the fortress' "defend the fort", the jungle's escalation call. */
	level thread maps\mp\gametypes\_zarena_announcer::region_announce( region );
	shot = maps\mp\gametypes\_zarena_host::region_camera_transform( region );
	selector = maps\mp\gametypes\_zarena_present::region_splash_selector( region );
	setDvar( "codol_zarenaSplash", selector );
	maps\mp\gametypes\_zarena_host::camera_hold( travelers, shot[ "origin" ], vectorToAngles( shot[ "focus" ] - shot[ "origin" ] ), 5.1, false, selector );
	setDvar( "codol_zarenaSplash", 0 );
	for ( i = 0; i < travelers.size; i++ )
	{
		if ( isDefined( travelers[ i ] ) && isAlive( travelers[ i ] ) && !travelers[ i ].laststand )
			travelers[ i ] freezeControls( false );
	}
	level.zarena_transitioning = false;
	foreach ( traveler in travelers )
	{
		if ( maps\mp\gametypes\_zarena_team_skills::usable( traveler ) )
			traveler maps\mp\gametypes\_zarena_team_skills::ensure_life();
	}
	return true;
}

/* Holds or releases the squad for the fortress defense countdown. The held
 * list is kept so the release is never skipped: a player who goes down or
 * bleeds out inside the window would otherwise stay frozen after it. */
zarena_hold_players( hold )
{
	players = getPlayers();
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( !isDefined( player ) )
			continue;
		if ( hold )
		{
			if ( player.laststand )
				continue;
			if ( !isDefined( level.zarena_held_players ) )
				level.zarena_held_players = [];
			level.zarena_held_players[ level.zarena_held_players.size ] = player;
			player freezeControls( true );
			continue;
		}
		player freezeControls( false );
	}
	if ( !hold )
		level.zarena_held_players = undefined;
}

/* The ready phase's host countdown, SYNCED to the HUD. The HUD renders the
   deadline (dvar 3440) as a ticking countdown and the host reads the full
   five -- one number per second (the retail video reads 5 4 3 2 1, and the
   shipped bank carries all five readings). The ready phase is six seconds,
   so the reads land at five/four/three/two/one seconds remaining. Runs on
   its own thread; the ready timer in run_wave is independent. */
zarena_ready_announcer( wave )
{
	level endon( "zarena_end_game" );
	if ( level.gameEnded )
		return;

	/* THE COUNTDOWN VOICE IS WAVE 1 ONLY. The host reads 5 4 3 2 1 over the
	   first wave's insertion window; later waves open on the HUD deadline and
	   the warning sting alone (the user: "鍙湁绗竴鍥炲悎瑙﹀彂鎾姤鍛樻挱鎶?
	   5 4 3 2 1"). Later windows still get the between-wave filler, which the
	   module already carries: without it the whole fifteen-second window had no
	   voice at all ("很多语音都没触发"). */
	if ( wave > 1 )
	{
		wait( 2.0 );
		if ( level.gameEnded )
			return;
		maps\mp\gametypes\_zarena_announcer::downtime( wave );
		return;
	}

	ready = maps\mp\gametypes\_zarena_waves::ready_seconds( wave );
	lead = ready - 5;
	if ( lead > 0 )
		wait( lead );

	maps\mp\gametypes\_zarena_announcer::countdown_5();
	wait( 1.0 );
	if ( level.gameEnded )
		return;
	maps\mp\gametypes\_zarena_announcer::countdown_4();
	wait( 1.0 );
	if ( level.gameEnded )
		return;
	maps\mp\gametypes\_zarena_announcer::countdown_3();
	wait( 1.0 );
	if ( level.gameEnded )
		return;
	maps\mp\gametypes\_zarena_announcer::countdown_2();
	wait( 1.0 );
	if ( level.gameEnded )
		return;
	maps\mp\gametypes\_zarena_announcer::countdown_1();
}

/* True when the shipped table marks this wave as a boss row. The table's own
   category column is the authority; nothing here invents a boss wave. */
wave_is_boss( wave, rows )
{
	for ( i = 0; i < rows.size; i++ )
	{
		if ( rows[ i ][ "category" ] == "boss" )
			return true;
	}
	return false;
}

/* Rows of one wave: the base entry plus its minion_* attachments, in table
   order. Empty until a row exists; the composition is logged for the actor
   workstream's spawn tables. */
wave_rows( wave )
{
	rows = [];
	table = level.zarena_waves;
	for ( i = 0; i < table.size; i++ )
	{
		if ( table[ i ][ "wave" ] != wave )
			continue;
		rows[ rows.size ] = table[ i ];
	}

	for ( i = 0; i < rows.size; i++ )
		codolprintln( "CoDOL zarena wave " + wave + " " + rows[ i ][ "category" ] + " " + rows[ i ][ "composition" ] );

	return rows;
}

/* The client's skill-list byte format, per the contract in this file's header:
 * byte[0] = client number, byte[1] = mode flag, then two-character pairs
 * (tens digit 0, units 1..9) whose value is a zarena_skills row id, at most
 * seven pairs.
 *
 * mp/zarena_skill_trees.csv ships COMPILED inside
 * common_gametype_zombie_arena.ff.zone (its bytes are the engine table image,
 * not CSV text), so tableLookupByRow returns nothing for it -- verified in the
 * live log as "skill ladder gambler list []". The row ids therefore cannot be
 * read back here. What IS available and stable is the authored ladder each
 * backpack page grants, which the arena localizes as
 * ZARENA_SKILLS_LADDER_TANK/_SUPPORT/_SNIPER/_RAMPAGER/_GAMBLER.
 *
 * The slot string is published in the byte format with the ladder ordinal as
 * the single pick, so the client receives a well-formed list instead of an
 * empty string. The ordinal is the bag's own page order (0..4 -> pair 1..5),
 * which is the only value both sides agree on without the compiled table. */
skill_ladder_for_bag( bag )
{
	if ( bag == 0 )
		return "tank";
	if ( bag == 1 )
		return "support";
	if ( bag == 2 )
		return "sniper";
	if ( bag == 3 )
		return "rampager";
	if ( bag == 4 )
		return "gambler";
	return "";
}

/* The zarena_skills.csv ID base of each ladder (doc 搂3.1: TANK 1..7,
   SUPPORT 101..107, SNIPER 201..207, RAMPAGER 301..307, GAMBLER 401..408).
   The base is the ID-100 row so base+n for n=1..7 walks the seven real IDs;
   the HUD skill stream carries those as two-char groups (gambler's eighth
   ID 408 quicksilver is outside the client's seven-group cap). */
skill_ladder_base_for_bag( bag )
{
	if ( bag == 0 )
		return 0;
	if ( bag == 1 )
		return 100;
	if ( bag == 2 )
		return 200;
	if ( bag == 3 )
		return 300;
	if ( bag == 4 )
		return 400;
	return 0;
}

za_accept_skill( response )
{
	/* Only accept exact IDs from the five arena skill ladders. */
	for ( ladder = 0; ladder <= 4; ladder++ )
	{
		limit = 7;
		if ( ladder == 4 )
			limit = 8;
		for ( rank = 1; rank <= limit; rank++ )
		{
			if ( response == "" + ( ladder * 100 + rank ) )
				return true;
		}
	}
	return false;
}

za_watch_hold_input( press, release, pressed, released, help )
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	self notifyOnPlayerCommand( pressed, press );
	self notifyOnPlayerCommand( released, release );
	for ( ;; )
	{
		self waittill( pressed );
		self thread za_show_held_input( released, help );
		self waittill( released );
	}
}

za_show_held_input( released, help )
{
	self endon( "disconnect" );
	self endon( released );
	wait( 0.4 );
	if ( !maps\mp\gametypes\_zarena_skills::active_player( self ) )
		return;
	if ( help )
		self maps\mp\gametypes\_zarena_skills::show_help();
	else
		self maps\mp\gametypes\_zarena_skills::show_teammates();
}

za_watch_gambler_input()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	self notifyOnPlayerCommand( "zarena_gambler_activate", "+activate" );
	for ( ;; )
	{
		self waittill( "zarena_gambler_activate" );
			if ( self maps\mp\gametypes\_zarena_gambler::on_activate() )
				publish_skill_slots();
	}
}

za_watch_ultimate_input()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	self notifyOnPlayerCommand( "zarena_ultimate_pressed", "+actionslot 1" );
	for ( ;; )
	{
		self waittill( "zarena_ultimate_pressed" );
		if ( !maps\mp\gametypes\_zarena_skills::active_player( self ) )
			continue;
		id = self maps\mp\gametypes\_zarena_skills::ready_ultimate();
		if ( !isDefined( id ) )
			continue;
		accepted = false;
		if ( id == 107 )
			accepted = self maps\mp\gametypes\_zarena_team_skills::activate( id );
		else if ( id == 207 )
			accepted = self codol_zarenaQuad( true );
		else if ( id == 7 )
			accepted = self maps\mp\gametypes\_zarena_team_skills::activate( id );
		else if ( id == 307 )
			accepted = self maps\mp\gametypes\_zarena_area_skills::activate( id );
		if ( accepted )
		{
			self maps\mp\gametypes\_zarena_skills::mark_ultimate_used( id );
			self thread maps\mp\gametypes\_zarena_present::ultimate_use_fx( id );
		}
	}
}

za_append_skill( id )
{
	if ( !isDefined( self.zarena_selected_skills ) )
		self.zarena_selected_skills = [];
	slot = self.zarena_selected_skills.size;
	for ( i = 0; i < slot; i++ )
	{
		if ( self.zarena_selected_skills[ i ] == id )
			return false;
	}
	if ( slot >= 7 )
		return false;
	self setzarenaskill( id, slot );
	self.zarena_selected_skills[ slot ] = id;
	publish_skill_slots();
	codolprintln( "CoDOL zarena skill accepted: " + id + " slot=" + slot );
	return true;
}

za_restore_skills()
{
	if ( !isDefined( self.zarena_selected_skills ) )
		return;
	for ( i = 0; i < self.zarena_selected_skills.size; i++ )
		self setzarenaskill( self.zarena_selected_skills[ i ], i );
	publish_skill_slots();
}

encode_skill_stream( player )
{
	c = player getEntityNumber();
	if ( c < 0 || c > 3 || !isDefined( player.zarena_selected_skills ) )
		return "";
	stream = "" + c + "1";
	for ( i = 0; i < player.zarena_selected_skills.size; i++ )
	{
		id = player.zarena_selected_skills[ i ];
		hundreds = int( id / 100 );
		stream = stream + hundreds + ( id - hundreds * 100 );
	}
	return stream;
}

/* The player's own stream plus one extra id. The client turns this byte stream
 * into the authored skill icons (ui_zarena_skill_list_%d is the only zarena
 * channel it resolves to art), so the gambler roll borrows it to show the
 * candidate's real icon instead of a HUD sprite. */
encode_skill_stream_plus( player, extra )
{
	c = player getEntityNumber();
	if ( c < 0 || c > 3 )
		return "";
	stream = "" + c + "1";
	if ( isDefined( player.zarena_selected_skills ) )
	{
		for ( i = 0; i < player.zarena_selected_skills.size; i++ )
		{
			id = player.zarena_selected_skills[ i ];
			hundreds = int( id / 100 );
			stream = stream + hundreds + ( id - hundreds * 100 );
		}
	}
	hundreds = int( extra / 100 );
	return stream + hundreds + ( extra - hundreds * 100 );
}

publish_skill_slots()
{
	// Every recipient needs all four player streams, including empty seats.
	players = getPlayers();
	used = [];
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( !isDefined( player ) )
			continue;
		c = player getEntityNumber();
		if ( c < 0 || c > 3 )
			continue;
		slot = c + 1;
		used[ used.size ] = slot;
		stream = encode_skill_stream( player );
		maps\mp\gametypes\_zarena_waves::set_dvar( "ui_zarena_skill_list_" + slot, stream );
	}
	for ( slot = 1; slot <= 4; slot++ )
	{
		taken = false;
		for ( j = 0; j < used.size; j++ )
		{
			if ( used[ j ] == slot )
				taken = true;
		}
		if ( !taken )
			maps\mp\gametypes\_zarena_waves::set_dvar( "ui_zarena_skill_list_" + slot, "" );
	}
}

/* Called once the backpack pick lands: grant the bag's profile perks
   natively and republish the four HUD slots.

   The perk grant is the part that changes gameplay: setPerk writes the
   playerState perk slot and republishes the aggregated ability mask, which
   the native movement and damage paths read. The ui_zarena_skill_list_*
   dvars are HUD text for the arena skill page and are published alongside
   it, but they are not what makes a skill take effect. */
apply_bag_skills( player, bag )
{
	if ( !isDefined( player ) )
		return;

	ladder = skill_ladder_for_bag( bag );
	player.zarena_skill_ladder = ladder;

	/* The profile class index is character * 5 + bag, the same index
	   give_loadout() resolves weapons from. A missing character index means
	   the profile is still syncing; the caller retries the loadout, so leave
	   the perks alone rather than granting class 0's. */
	character = player getPlayerData( "currentCharacterIndex" );
	index = -1;
	if ( isDefined( character ) )
		index = character * 5 + bag;
	if ( index >= 0 && index < 60 )
		player maps\mp\gametypes\_zarena_perks::give( index );
	else
		codolprintln( "CoDOL zarena: bag " + bag + " perk grant deferred; character index unavailable" );

	/* Picked arena skills are restored after spawn independently of perks. */

	/* THE DOWNED GATE IS NOT A PERK. An earlier build granted
	 * specialty_pistoldeath here to reach the native last-stand gate -- and the
	 * client drew its multiplayer Last Stand pistol icon in the perk strip,
	 * an icon the arena never shows ("鑰佺増鏈�殑鎶€鑳藉浘鏍?). The gate the engine
	 * actually consults is C1 ability bit 23 (modPistolDeath), which
	 * apply_category_ability_floor now publishes for the zarena category the
	 * same way it always has for zm -- going down is the mode, not a perk, and
	 * no perk bit means no icon. */

	codolprintln( "CoDOL zarena: bag " + bag + " skill ladder " + ladder );
}
