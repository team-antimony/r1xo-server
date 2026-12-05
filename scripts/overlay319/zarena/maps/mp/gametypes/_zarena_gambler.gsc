// Gambler is match-local. The localization confirms each card's purpose and
// the 30-second gun interval, not the fallback radius, damage or proc limits.
// 403 and 408 are owned by native code; this module only deals those cards.

init()
{
	level.zarena_gambler_crystals = getEntArray( "gambler_trigger", "targetname" );
	level.zarena_gambler_guns = [];
	candidates = [];
	candidates[ 0 ] = "m4_mp";
	candidates[ 1 ] = "ak47_mp";
	candidates[ 2 ] = "mp5k_mp";
	candidates[ 3 ] = "scar_mp";
	candidates[ 4 ] = "m1014_mp";
	candidates[ 5 ] = "rpd_mp";
	foreach ( base in candidates )
	{
		// Compose mounted defaults during map precache, before gamestate. Bare
		// archive definitions have tag_origin models in Build164. Loans below
		// still require the composed name to have reached wire publication.
		// getDefaultWeapon is shadowed by the older ZM compatibility builtin.
		// This unique alias resolves the same typed default-parts composer.
		gun = codol_getActorWeaponRecipe( base );
		if ( !isDefined( gun ) || gun == base || gun == "none" || gun == "defaultweapon_mp" )
			continue;
		precacheItem( gun );
		if ( getWeaponIndexFromName( gun ) <= 0 || weaponType( gun ) != "bullet" ||
		     !isWeaponPrimary( gun ) || weaponClipSize( gun ) <= 0 || weaponStartAmmo( gun ) <= 0 )
			continue;
		entry = spawnStruct();
		entry.name = gun;
		entry.base = base;
		level.zarena_gambler_guns[ level.zarena_gambler_guns.size ] = entry;
	}
	// Wire publication happens after map precache. Filter again when a loan is due.
	precacheString( &"ZARENA_GAMBLER_ACTIVATED" );
	/* THE CRYSTAL PROMPT. "按 [{+activate}] 启动赌徒技能升级" is the shipped
	 * ZARENA_GAMBLER_HINT line; the client substitutes the bound use key for the
	 * token. The card title/desc pairs are precached with it for the draw banner
	 * in card_banner(). */
	precacheString( &"ZARENA_GAMBLER_HINT" );
	precacheString( &"ZARENA_GAMBLER_SPRINT" );
	precacheString( &"ZARENA_GAMBLER_SPRINT_DESC" );
	precacheString( &"ZARENA_GAMBLER_DOT" );
	precacheString( &"ZARENA_GAMBLER_DOT_DESC" );
	precacheString( &"ZARENA_GAMBLER_FIRSTNLAST" );
	precacheString( &"ZARENA_GAMBLER_FIRSTNLAST_DESC" );
	precacheString( &"ZARENA_GAMBLER_ELECTRO_CLOUD" );
	precacheString( &"ZARENA_GAMBLER_ELECTRO_CLOUD_DESC" );
	precacheString( &"ZARENA_GAMBLER_DOWNED_FLASH" );
	precacheString( &"ZARENA_GAMBLER_DOWNED_FLASH_DESC" );
	precacheString( &"ZARENA_GAMBLER_RANDOM_GUNS" );
	precacheString( &"ZARENA_GAMBLER_RANDOM_GUNS_DESC" );
	precacheString( &"ZARENA_GAMBLER_EXPLOSIVE_PROT" );
	precacheString( &"ZARENA_GAMBLER_EXPLOSIVE_PROT_DESC" );
	precacheString( &"ZARENA_GAMBLER_QUICKSILVER" );
	precacheString( &"ZARENA_GAMBLER_QUICKSILVER_DESC" );
	/* THE ROLL MENU IS THE SHIPPED ONE. common_gametype_zombie_arena carries
	 * ui_mp/scriptmenus/zombiearena_gamblerroll.menu (next to
	 * zombiearena_levelup) and the two UI sounds zmb_ui_gambler_roll /
	 * zmb_ui_gambler_pick. The menu is what cycles the card art in the original;
	 * the hand-drawn banner below is the fallback the island actually shows. */
	precacheMenu( "zombiearena_gamblerroll" );
	/* THE CARD ART. Every talent and gambler card has a HUD material in
	 * code_post_gfx_mp (the same set the level-up page draws); setShader needs
	 * the server to precache the material first. */
	precacheShader( "scaleform_ash/miscicons/gambler" );
	art = talent_icons();
	for ( i = 0; i < art.size; i++ )
		precacheShader( art[ i ] );
	keys = talent_titles();
	for ( i = 0; i < keys.size; i++ )
		precacheString( keys[ i ] );
	keys = talent_descs();
	for ( i = 0; i < keys.size; i++ )
		precacheString( keys[ i ] );
	codolprintln( "CoDOL zarena gambler: triggers=" + level.zarena_gambler_crystals.size +
	              " registered gun candidates=" + level.zarena_gambler_guns.size +
	              " roll sound=" + soundExists( "zmb_ui_gambler_roll" ) +
	              " pick sound=" + soundExists( "zmb_ui_gambler_pick" ) );
}

/* THE DRAW BANNER. The shipped splashtable carries exactly one gambler row
 * (za_gambler_activated, used for the pact itself); the per-card names in
 * zarena_skills.csv are skill-table rows, not splashTable rows, so
 * showHudSplash cannot resolve them. The draw therefore draws its own banner
 * from the shipped title/description pair and the shipped card art, at the
 * scale the skill splash uses.
 *
 * THE TALENT TABLES. A rolled card is a real talent (branch*100+rank), not
 * only a gambler card, so its banner has to name it. The shipped localized
 * zone carries one title/desc pair per talent and code_post_gfx_mp carries one
 * HUD material per talent; the order below is the client's ladder order
 * (0 tank, 1 support, 2 sniper, 3 rampager) and the shipped authoring order of
 * the _DESC strings, which the native ids confirm (201 damage, 202 magazine,
 * 302 reload, 305 blast radius). Index = branch * 7 + rank - 1. */
talent_index( id )
{
	branch = int( id / 100 );
	rank = id - branch * 100;
	if ( branch < 0 || branch > 3 || rank < 1 || rank > 7 )
		return -1;
	return branch * 7 + rank - 1;
}

talent_titles()
{
	t = [];
	t[ 0 ] = &"ZARENA_TANK_ARMOR";
	t[ 1 ] = &"ZARENA_TANK_MELEE";
	t[ 2 ] = &"ZARENA_TANK_AURA";
	t[ 3 ] = &"ZARENA_TANK_MAGNET";
	t[ 4 ] = &"ZARENA_TANK_TACTICALS";
	t[ 5 ] = &"ZARENA_TANK_FIRE";
	t[ 6 ] = &"ZARENA_TANK_ABSORB";
	t[ 7 ] = &"ZARENA_SUPPORT_TRANSFER";
	t[ 8 ] = &"ZARENA_SUPPORT_EMPOWER";
	t[ 9 ] = &"ZARENA_SUPPORT_DRAIN";
	t[ 10 ] = &"ZARENA_SUPPORT_MOBILE";
	t[ 11 ] = &"ZARENA_SUPPORT_REGEN";
	t[ 12 ] = &"ZARENA_SUPPORT_REVIVE";
	t[ 13 ] = &"ZARENA_SUPPORT_SUPERHEAL";
	t[ 14 ] = &"ZARENA_SNIPER_DAMAGE";
	t[ 15 ] = &"ZARENA_SNIPER_MAGS";
	t[ 16 ] = &"ZARENA_SNIPER_ACCURACY";
	t[ 17 ] = &"ZARENA_SNIPER_MULTIPLIER";
	t[ 18 ] = &"ZARENA_SNIPER_SPECIALS";
	t[ 19 ] = &"ZARENA_SNIPER_HEADSHOT";
	t[ 20 ] = &"ZARENA_SNIPER_QUAD";
	t[ 21 ] = &"ZARENA_RAMPAGER_PENETRATION";
	t[ 22 ] = &"ZARENA_RAMPAGER_RELOAD";
	t[ 23 ] = &"ZARENA_RAMPAGER_GRENADES";
	t[ 24 ] = &"ZARENA_RAMPAGER_RICOCHET";
	t[ 25 ] = &"ZARENA_RAMPAGER_RADIUS";
	t[ 26 ] = &"ZARENA_RAMPAGER_EXPLODING";
	t[ 27 ] = &"ZARENA_RAMPAGER_NUKE";
	return t;
}

talent_descs()
{
	t = [];
	t[ 0 ] = &"ZARENA_TANK_ARMOR_DESC";
	t[ 1 ] = &"ZARENA_TANK_MELEE_DESC";
	t[ 2 ] = &"ZARENA_TANK_AURA_DESC";
	t[ 3 ] = &"ZARENA_TANK_MAGNET_DESC";
	t[ 4 ] = &"ZARENA_TANK_TACTICALS_DESC";
	t[ 5 ] = &"ZARENA_TANK_FIRE_DESC";
	t[ 6 ] = &"ZARENA_TANK_ABSORB_DESC";
	t[ 7 ] = &"ZARENA_SUPPORT_TRANSFER_DESC";
	t[ 8 ] = &"ZARENA_SUPPORT_EMPOWER_DESC";
	t[ 9 ] = &"ZARENA_SUPPORT_DRAIN_DESC";
	t[ 10 ] = &"ZARENA_SUPPORT_MOBILE_DESC";
	t[ 11 ] = &"ZARENA_SUPPORT_REGEN_DESC";
	t[ 12 ] = &"ZARENA_SUPPORT_REVIVE_DESC";
	t[ 13 ] = &"ZARENA_SUPPORT_SUPERHEAL_DESC";
	t[ 14 ] = &"ZARENA_SNIPER_DAMAGE_DESC";
	t[ 15 ] = &"ZARENA_SNIPER_MAGS_DESC";
	t[ 16 ] = &"ZARENA_SNIPER_ACCURACY_DESC";
	t[ 17 ] = &"ZARENA_SNIPER_MULTIPLIER_DESC";
	t[ 18 ] = &"ZARENA_SNIPER_SPECIALS_DESC";
	t[ 19 ] = &"ZARENA_SNIPER_HEADSHOT_DESC";
	t[ 20 ] = &"ZARENA_SNIPER_QUAD_DESC";
	t[ 21 ] = &"ZARENA_RAMPAGER_PENETRATION_DESC";
	t[ 22 ] = &"ZARENA_RAMPAGER_RELOAD_DESC";
	t[ 23 ] = &"ZARENA_RAMPAGER_GRENADES_DESC";
	t[ 24 ] = &"ZARENA_RAMPAGER_RICOCHET_DESC";
	t[ 25 ] = &"ZARENA_RAMPAGER_RADIUS_DESC";
	t[ 26 ] = &"ZARENA_RAMPAGER_EXPLODING_DESC";
	t[ 27 ] = &"ZARENA_RAMPAGER_NUKE_DESC";
	return t;
}

/* THE ROLL ART. The per-talent names in the skills table (za_tank_armor ...)
 * are client UI IMAGES, not materials, and the misc atlas entries that no
 * shipped splash row references are not registered either: both drew the
 * missing-material checkerboard ("抽奖是黑色框"). The materials the splash
 * table names DO resolve (the gambler dice proves it), so the roll cycles that
 * set. */
roll_icons()
{
	t = [];
	t[ 0 ] = "za_tank_absorb";
	t[ 1 ] = "za_support_superheal";
	t[ 2 ] = "za_sniper_quad";
	t[ 3 ] = "za_rampage_nuke";
	t[ 4 ] = "splash_zarena_bonus_reward";
	t[ 5 ] = "splash_stasis_start";
	t[ 6 ] = "specialty_ck_goldkey";
	t[ 7 ] = "award_crit";
	t[ 8 ] = "scaleform_ash/miscicons/za_gambler_gun";
	t[ 9 ] = "scaleform_ash/miscicons/gambler";
	return t;
}

talent_icons()
{
	return roll_icons();
}

/* One card's banner content, talent or gambler. */
card_head( id )
{
	if ( id >= 400 )
		return card_title( id );
	index = talent_index( id );
	t = talent_titles();
	if ( index < 0 || index >= t.size )
		return &"ZARENA_GAMBLER_ACTIVATED";
	return t[ index ];
}

card_line( id )
{
	if ( id >= 400 )
		return card_desc( id );
	index = talent_index( id );
	t = talent_descs();
	if ( index < 0 || index >= t.size )
		return &"ZARENA_GAMBLER_ACTIVATED_DESC";
	return t[ index ];
}

show_card( id )
{
	if ( !isAlive( self ) )
		return;
	self thread card_banner( id );
}

card_banner( id )
{
	self endon( "disconnect" );
	self endon( "death" );
	level endon( "zarena_end_game" );

	head = card_head( id );
	line = card_line( id );
	if ( soundExists( "zmb_ui_gambler_pick" ) )
		self playLocalSound( "zmb_ui_gambler_pick" );

	/* NO EMBLEM HERE. The only material this client draws for the gambler is the
	 * dice, and using it as the won talent's icon read as "抽到的图标对不上".
	 * The talent's real icon is painted by the client in the skill bar when the
	 * roll parks it in the playerState slot, so the banner keeps the name and
	 * the description only. */

	title = newClientHudElem( self );
	title.alignX = "center";
	title.alignY = "middle";
	title.horzAlign = "center_adjustable";
	title.vertAlign = "middle";
	title.x = 0;
	title.y = -10;
	title.sort = 90;
	title.font = "hudbig";
	title.fontScale = 1.0;
	title.color = ( 1, 0.7, 0.1 );
	title.alpha = 1;
	title.foreground = true;
	title.hidewheninmenu = true;
	title setText( head );

	body = newClientHudElem( self );
	body.alignX = "center";
	body.alignY = "middle";
	body.horzAlign = "center_adjustable";
	body.vertAlign = "middle";
	body.x = 0;
	body.y = 55;
	body.sort = 90;
	body.font = "hudbig";
	body.fontScale = 0.7;
	body.color = ( 0.8, 0.9, 1 );
	body.alpha = 1;
	body.foreground = true;
	body.hidewheninmenu = true;
	body setText( line );

	wait 2.5;
	title fadeOverTime( 0.5 );
	body fadeOverTime( 0.5 );
	title.alpha = 0;
	body.alpha = 0;
	wait 0.5;
	title destroy();
	body destroy();
}

card_title( id )
{
	if ( id == 401 )
		return &"ZARENA_GAMBLER_SPRINT";
	if ( id == 402 )
		return &"ZARENA_GAMBLER_DOT";
	if ( id == 403 )
		return &"ZARENA_GAMBLER_FIRSTNLAST";
	if ( id == 404 )
		return &"ZARENA_GAMBLER_ELECTRO_CLOUD";
	if ( id == 405 )
		return &"ZARENA_GAMBLER_DOWNED_FLASH";
	if ( id == 406 )
		return &"ZARENA_GAMBLER_RANDOM_GUNS";
	if ( id == 407 )
		return &"ZARENA_GAMBLER_EXPLOSIVE_PROT";
	if ( id == 408 )
		return &"ZARENA_GAMBLER_QUICKSILVER";
	return &"ZARENA_GAMBLER_ACTIVATED";
}

card_desc( id )
{
	if ( id == 401 )
		return &"ZARENA_GAMBLER_SPRINT_DESC";
	if ( id == 402 )
		return &"ZARENA_GAMBLER_DOT_DESC";
	if ( id == 403 )
		return &"ZARENA_GAMBLER_FIRSTNLAST_DESC";
	if ( id == 404 )
		return &"ZARENA_GAMBLER_ELECTRO_CLOUD_DESC";
	if ( id == 405 )
		return &"ZARENA_GAMBLER_DOWNED_FLASH_DESC";
	if ( id == 406 )
		return &"ZARENA_GAMBLER_RANDOM_GUNS_DESC";
	if ( id == 407 )
		return &"ZARENA_GAMBLER_EXPLOSIVE_PROT_DESC";
	if ( id == 408 )
		return &"ZARENA_GAMBLER_QUICKSILVER_DESC";
	return &"ZARENA_GAMBLER_ACTIVATED_DESC";
}

near_crystal()
{
	if ( !isDefined( level.zarena_gambler_crystals ) )
		level.zarena_gambler_crystals = getEntArray( "gambler_trigger", "targetname" );
	if ( level.zarena_gambler_crystals.size > 0 )
	{
		foreach ( crystal in level.zarena_gambler_crystals )
		{
			if ( isDefined( crystal ) && self isTouching( crystal ) )
				return true;
		}
		// Keep the coordinate test as the fallback even when the trigger exists:
		// a brush trigger can be reported without its geometry being mounted.
	}
	/* THE STANDING ANCHOR. The stock island addon ships the crystal as
	 * trigger_use_touch at (-9395 -111 90) (brush ?110), but the brush trigger is
	 * not spawned server-side -- the live log reads "triggers=0" -- so the use
	 * volume has to be rebuilt from the shipped origin.
	 *
	 * No line-of-sight trace: the crystal body and its stone plinth are solid and
	 * sit between the eye and the anchor, which made the old bulletTracePassed
	 * test answer false at arm's length. A horizontal radius with a vertical
	 * tolerance is what the retail use volume amounts to here. */
	if ( getDvar( "mapname" ) != "za_island" )
		return false;
	anchor = ( -9395, -111, 90 );
	delta = self.origin - anchor;
	return delta[ 0 ] * delta[ 0 ] + delta[ 1 ] * delta[ 1 ] <= 110 * 110 &&
	       abs( delta[ 2 ] ) <= 150;
}

has_free_slot()
{
	if ( !isDefined( self.zarena_selected_skills ) )
		return true;
	return self.zarena_selected_skills.size < 7;
}

/* THE PACT WINDOW. The shipped prompt offers the crystal before wave 2 ends
 * ("按 [{+activate}] 启动赌徒技能升级"); after that the pact is spent. The
 * counter is the wave the loop is serving, so the between-wave window that
 * follows wave 2's clear still reads 2. */
pact_open()
{
	return !level.gameEnded && level.zarena_current_wave <= 2 &&
	       ( !isDefined( level.zarena_transitioning ) || !level.zarena_transitioning );
}

pact_taken()
{
	return isDefined( self.zarena_gambler_unlocked ) && self.zarena_gambler_unlocked;
}

/* THE ACTIVATION. One press at the crystal takes the pact; from then on the
 * crystal hands a random card at every talent wave (offer_roll below). Retail
 * lets any player use the pillar -- no backpack tier is required. */
on_activate()
{
	if ( self pact_taken() || !maps\mp\gametypes\_zarena_skills::active_player( self ) )
		return false;
	if ( !self pact_open() )
	{
		codolprintln( "CoDOL zarena gambler: pact window closed, wave=" + level.zarena_current_wave );
		return false;
	}
	if ( !self near_crystal() )
		return false;
	self.zarena_gambler_unlocked = true;
	self.zarena_talent_bag = 4;
	self ForceUseHintOff();
	/* THE SHIPPED CONFIRMATION. splashTable row za_gambler_activated carries
	 * ZARENA_GAMBLER_ACTIVATED ("赌徒技能启动！"), the _DESC line ("神奇水晶将会
	 * 奖励你随机技能！") and the dice icon (scaleform_ash/miscicons/gambler). */
	self showHudSplash( "za_gambler_activated", 0 );
	codolprintln( "CoDOL zarena gambler: unlocked player=" + self getEntityNumber() +
	              " wave=" + level.zarena_current_wave );
	return true;
}

/* Called once per talent wave for every seated player. A gambler never sees the
 * level-up page: the roll replaces the page. Retail does not hand the card out
 * the instant the wave clears -- the crystal rolls for a beat first. */
offer_roll( wave )
{
	if ( !self pact_taken() || level.gameEnded )
		return false;
	self thread roll_after_delay( wave );
	return true;
}

roll_after_delay( wave )
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	/* RETAIL DOES NOT ROLL THE INSTANT THE WAVE CLEARS. The crystal sits for a
	 * beat (five seconds) before the draw opens, which is also what the player
	 * sees in the reference footage. */
	wait 5;
	if ( level.gameEnded || !self pact_taken() )
		return;
	self roll_notice();
	self roll_card( wave );
}

/* THE ROLL. The dice and the crystal line sit at the top of the screen; the
 * centre shows only the CARD ART, one talent at a time (retail cycles icons,
 * not names, while the crystal rolls). The crystal line comes from
 * codol_gbkText: this client draws HUD strings as GBK bytes, so a UTF-8
 * Chinese literal (scripts are UTF-8) rendered as mojibake. */
roll_notice()
{
	level endon( "zarena_end_game" );
	if ( !isAlive( self ) )
		return;
	/* zarena_gambler_menu (default 1) opens the shipped roll menu, which is the
	 * only thing that can paint the original card-art cycle. Whether the box the
	 * player sees is that menu or our own sprite is decided by this value: the
	 * sprite carries hidewheninmenu, so it is invisible while the menu is up. */
	use_menu = ( getDvarInt( "zarena_gambler_menu", 1 ) == 1 );
	menu_opened = 0;
	if ( use_menu )
	{
		menu_opened = self openMenuNoMouse( "zombiearena_gamblerroll" );
		if ( !isDefined( menu_opened ) || menu_opened != 1 )
			menu_opened = 0;
		codolprintln( "CoDOL gambler: roll menu opened=" + menu_opened );
	}

	dice = newClientHudElem( self );
	dice.alignX = "center";
	dice.alignY = "middle";
	dice.horzAlign = "center_adjustable";
	dice.vertAlign = "middle";
	dice.x = 0;
	dice.y = -200;
	dice.sort = 89;
	dice.color = ( 1, 1, 1 );
	dice.alpha = 1;
	dice.foreground = true;
	dice.hidewheninmenu = true;
	dice setShader( "scaleform_ash/miscicons/gambler", 64, 64 );

	head = newClientHudElem( self );
	head.alignX = "center";
	head.alignY = "middle";
	head.horzAlign = "center_adjustable";
	head.vertAlign = "middle";
	head.x = 0;
	head.y = -160;
	head.sort = 90;
	head.font = "hudbig";
	head.fontScale = 1.0;
	head.color = ( 1, 0.7, 0.1 );
	head.alpha = 1;
	head.foreground = true;
	head.hidewheninmenu = true;
	head setText( codol_gbkText( 1 ) );

	/* THE CENTRE LINE CYCLES NAMES, NOT ART. This build has no per-talent HUD
	 * material: the skills table's card art is an .iwi image that only Scaleform
	 * can draw, and every splash-table material paints solid black in a HUD
	 * sprite (that was the "黑框"). The shipped zombiearena_gamblerroll menu does
	 * open (opened=1) but paints nothing, so the roll shows the candidate's
	 * localized NAME under the dice emblem -- text is the one thing this client
	 * always renders. */
	pool = roll_pool();
	card = newClientHudElem( self );
	card.alignX = "center";
	card.alignY = "middle";
	card.horzAlign = "center_adjustable";
	card.vertAlign = "middle";
	card.x = 0;
	card.y = -20;
	card.sort = 90;
	card.font = "hudbig";
	card.fontScale = 1.1;
	card.color = ( 1, 0.85, 0.2 );
	card.alpha = 1;
	card.foreground = true;
	card.hidewheninmenu = true;
	/* THE ICON HAS TO COME FROM THE PLAYERSTATE SKILL BLOCK. The client's
	 * HudZombieArena only rebuilds when that seven-slot block changes
	 * (_zarena.gsc:12, 0x317960); the ui_zarena_skill_list_%d string on its own
	 * repaints nothing (measured: the roll with the stream alone still showed no
	 * icon). So the roll parks its candidate in the player's first free slot --
	 * setzarenaskill preview writes only the block the HUD reads -- and puts the real list
	 * back the moment the roll ends. The byte stream is published alongside as
	 * before. */
	icon_channel = ( getDvarInt( "zarena_gambler_icon", 1 ) == 1 );
	slot = self getEntityNumber() + 1;
	roll_slot = 6;
	if ( isDefined( self.zarena_selected_skills ) )
	{
		if ( self.zarena_selected_skills.size < 7 )
			roll_slot = self.zarena_selected_skills.size;
	}
	if ( icon_channel && pool.size )
	{
		for ( k = 0; k < 16; k++ )
		{
			if ( !maps\mp\gametypes\_zarena_skills::active_player( self ) )
				break;
			id = pool[ k % pool.size ];
			self setzarenaskill( id, roll_slot, 1 );
			if ( slot >= 1 && slot <= 4 )
				maps\mp\gametypes\_zarena_waves::set_dvar( "ui_zarena_skill_list_" + slot,
					maps\mp\gametypes\_zarena::encode_skill_stream_plus( self, id ) );
			if ( isDefined( card ) )
				card setText( card_head( id ) );
			if ( soundExists( "zmb_ui_gambler_roll" ) )
				self playLocalSound( "zmb_ui_gambler_roll" );
			wait 0.2;
		}
		self setzarenaskill( 0, roll_slot, 1 );
		maps\mp\gametypes\_zarena::publish_skill_slots();
	}
	else
	{
		for ( k = 0; k < 16; k++ )
		{
			if ( pool.size )
				card setText( card_head( pool[ k % pool.size ] ) );
			if ( soundExists( "zmb_ui_gambler_roll" ) )
				self playLocalSound( "zmb_ui_gambler_roll" );
			wait 0.2;
		}
	}
	/* The result banner takes over from the same centre. */
	card destroy();
	head destroy();
	dice destroy();
	if ( menu_opened )
		self closeMenu( "zombiearena_gamblerroll" );
}

/* THE POOL IS EVERY SKILL. Retail's crystal rolls the whole talent table, not
 * just the gambler ladder: branches 0..3 ranks 1..6 are the menu talents, rank
 * 7 of each branch is the action-slot ultimate (kept out -- the ultimate has
 * its own wave-13 gate) and 401..408 are the gambler's own cards. */
roll_pool()
{
	pool = [];
	for ( branch = 0; branch < 4; branch++ )
	{
		for ( rank = 1; rank <= 6; rank++ )
		{
			id = branch * 100 + rank;
			if ( !self maps\mp\gametypes\_zarena_skills::has( id ) )
				pool[ pool.size ] = id;
		}
	}
	for ( id = 401; id <= 408; id++ )
	{
		if ( !self maps\mp\gametypes\_zarena_skills::has( id ) )
			pool[ pool.size ] = id;
	}
	return pool;
}

roll_card( wave )
{
	if ( !self has_free_slot() )
		return false;
	pool = roll_pool();
	if ( !pool.size )
		return false;
	// Script RNG, uniform over the remaining pool. No client supplies an ID.
	id = pool[ randomInt( pool.size ) ];
	if ( !self maps\mp\gametypes\_zarena::za_append_skill( id ) )
		return false;
	if ( id < 400 )
		self.zarena_talent_bag = int( id / 100 );
	else
		self.zarena_talent_bag = 4;
	if ( id == 406 )
		self.zarena_gambler_next_gun = getTime() + 30000;
	self show_card( id );
	codolprintln( "CoDOL zarena gambler: wave " + wave + " player " + self getEntityNumber() +
	              " drew " + id );
	return true;
}

/* THE CRYSTAL PROMPT. The shipped hint is interned per client through the
 * forced-use-hint slot, so it must be raised once on entering the volume and
 * cleared on leaving -- the pool holds 32 strings. */
hint_watch()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	on = false;
	for ( ;; )
	{
		want = !self pact_taken() && maps\mp\gametypes\_zarena_skills::active_player( self ) &&
		       self pact_open() && self near_crystal();
		if ( want && !on )
		{
			self ForceUseHintOn( &"ZARENA_GAMBLER_HINT" );
			on = true;
		}
		else if ( !want && on )
		{
			self ForceUseHintOff();
			on = false;
		}
		wait 0.25;
	}
}


player_watch()
{
	self endon( "disconnect" );
	self thread hint_watch();
	while ( !level.gameEnded )
	{
		if ( !maps\mp\gametypes\_zarena_skills::active_player( self ) )
		{
			// Region travel and life changes never carry a loan into a new loadout.
			self remove_gun( isAlive( self ) );
			self.zarena_gambler_sprint_origin = undefined;
		}
		else
		{
			if ( self maps\mp\gametypes\_zarena_skills::has( 401 ) && level.zarena_wave_active )
				self sprint_tick();
			else
				self.zarena_gambler_sprint_origin = undefined;
			if ( self maps\mp\gametypes\_zarena_skills::has( 406 ) )
				self gun_tick();
		}
		wait 0.1;
	}
	self on_life_end();
}

on_spawn()
{
	self on_life_end();
}

// The arena callback uses this explicit down transition. Downed players do
// not lose earned cards or credit; only the temporary weapon and movement
// state need to be cleaned up before laststand takes over.
on_downed( attacker )
{
	self setzarenaskill( 0, 0, 1 );
	self remove_gun( true );
	self.zarena_gambler_sprint_origin = undefined;
}

on_life_end()
{
	self setzarenaskill( 0, 0, 1 );
	self remove_gun( isAlive( self ) );
	self.zarena_gambler_sprint_origin = undefined;
	// Cards, the pact and the wave schedule are match-scoped, not life-scoped.
}

// 401: a straight, physical sprint (not just a sprint key press). Reuse
// the existing small humanoid's shotgun fall/get-up reaction via its pain path.
sprint_tick()
{
	origin = self.origin;
	previous = self.zarena_gambler_sprint_origin;
	self.zarena_gambler_sprint_origin = origin;
	if ( !isDefined( previous ) || !self sprintButtonPressed() || !isDefined( level.zarena_enemies ) )
		return;
	step = origin - previous;
	squared = distanceSquared( origin, previous );
	if ( abs( step[ 2 ] ) > 28 || squared < 18 * 18 || squared > 64 * 64 )
		return;
	forward = anglesToForward( ( 0, self.angles[ 1 ], 0 ) );
	if ( vectorDot( vectorNormalize( step ), forward ) < 0.88 )
		return;
	foreach ( enemy in level.zarena_enemies )
	{
		if ( !small_humanoid( enemy ) || !isDefined( enemy.allowpain ) || !enemy.allowpain ||
		     ( isDefined( enemy.zarena_gambler_knock_until ) && getTime() < enemy.zarena_gambler_knock_until ) )
			continue;
		delta = enemy.origin - origin;
		if ( distanceSquared( origin, enemy.origin ) > 52 * 52 || abs( delta[ 2 ] ) > 32 ||
		     vectorDot( delta, forward ) < -8 || !clear_path( origin, enemy, self ) )
			continue;
		enemy.zarena_gambler_knock_until = getTime() + 3500;
		enemy.zm_shotgun_hit_pending = true;
		enemy doDamage( 1, origin, self, self, 0, "MOD_CRUSH" );
		self maps\mp\gametypes\_zarena_skill_fx::proc( 401, origin );
		return;
	}
}

live_enemy( enemy )
{
	return isDefined( enemy ) && isAI( enemy ) && isDefined( enemy.is_zombie ) &&
	       enemy.is_zombie && isAlive( enemy ) && enemy.health > 0;
}

small_humanoid( enemy )
{
	return live_enemy( enemy ) && isDefined( enemy.animname ) && enemy.animname == "zombie" &&
	       isDefined( enemy.has_legs ) && enemy.has_legs && !isDefined( enemy.zarena_is_crab ) &&
	       !isDefined( enemy.zarena_is_bugger );
}

clear_path( from, enemy, ignore )
{
	return bulletTracePassed( from + ( 0, 0, 36 ), enemy.origin + ( 0, 0, 40 ), false, ignore );
}

// 402: watch the real non-player damage event. Start next frame so the
// original melee is resolved first; never ignite from the DOT itself.
watch_enemy()
{
	if ( isDefined( self.zarena_gambler_damage_watch_started ) )
		return;
	self.zarena_gambler_damage_watch_started = true;
	self endon( "death" );
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		self waittill( "damage", amount, attacker, direction, point, mod );
		if ( amount <= 0 || !isDefined( mod ) || mod != "MOD_MELEE" ||
		     !maps\mp\gametypes\_zarena_skills::active_player( attacker ) ||
		     !attacker maps\mp\gametypes\_zarena_skills::has( 402 ) )
			continue;
		// No stacking or extending a burn: cap to three ticks per enemy.
		if ( isDefined( self.zarena_gambler_burning ) )
			continue;
		self.zarena_gambler_burning = true;
		self thread burn( attacker, level.zarena_current_wave );
	}
}

burn( attacker, wave )
{
	self endon( "death" );
	level endon( "zarena_end_game" );
	for ( tick = 0; tick < 3; tick++ )
	{
		wait 0.5;
		if ( !live_enemy( self ) || !level.zarena_wave_active || level.zarena_current_wave != wave ||
		     !maps\mp\gametypes\_zarena_skills::active_player( attacker ) ||
		     !attacker maps\mp\gametypes\_zarena_skills::has( 402 ) )
			break;
		self doDamage( 12, self.origin, attacker, attacker, 0, "MOD_UNKNOWN" );
		attacker maps\mp\gametypes\_zarena_skill_fx::proc( 402, self.origin );
	}
	self.zarena_gambler_burning = undefined;
}

// 404: one bounded arc from a real kill. Set cooldown before applying any
// damage so an arc kill never recursively chains more arcs in the same beat.
on_kill( victim )
{
	if ( !isDefined( victim ) || !isDefined( victim.is_zombie ) || !victim.is_zombie ||
	     !maps\mp\gametypes\_zarena_skills::active_player( self ) ||
	     !self maps\mp\gametypes\_zarena_skills::has( 404 ) || !level.zarena_wave_active ||
	     !isDefined( level.zarena_enemies ) ||
	     ( isDefined( self.zarena_gambler_next_arc ) && getTime() < self.zarena_gambler_next_arc ) )
		return;
	origin = victim.origin;
	self.zarena_gambler_next_arc = getTime() + 1200;
	hits = 0;
	foreach ( enemy in level.zarena_enemies )
	{
		if ( enemy == victim || !live_enemy( enemy ) || distanceSquared( origin, enemy.origin ) > 192 * 192 ||
		     !clear_path( origin, enemy, victim ) )
			continue;
		enemy doDamage( 35, origin, self, self, 0, "MOD_UNKNOWN" );
		self maps\mp\gametypes\_zarena_skill_fx::proc( 404, enemy.origin );
		hits++;
		if ( hits == 3 )
			break;
	}
}

// 405: call after damage actually landed, including the hit that downs the
// player. Only a genuine zombie attacker and living, visible zombies qualify.
on_damaged( attacker )
{
	if ( !live_enemy( attacker ) || level.gameEnded ||
	     ( isDefined( level.zarena_transitioning ) && level.zarena_transitioning ) ||
	     !self maps\mp\gametypes\_zarena_skills::has( 405 ) || !isDefined( level.zarena_enemies ) ||
	     ( isDefined( self.zarena_gambler_next_flash ) && getTime() < self.zarena_gambler_next_flash ) )
		return;
	self.zarena_gambler_next_flash = getTime() + 8000;
	self thread flash_nearby_zombies();
}

flash_nearby_zombies()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	// Callback_PlayerDamage runs before finishPlayerDamage. Delay until the
	// actor's pain anim has had its chance to clear the preceding flash.
	wait 0.05;
	if ( level.gameEnded || ( isDefined( level.zarena_transitioning ) && level.zarena_transitioning ) ||
	     !self maps\mp\gametypes\_zarena_skills::has( 405 ) || !isDefined( level.zarena_enemies ) )
		return;
	players_origin = self.origin;
	foreach ( enemy in level.zarena_enemies )
	{
		if ( !live_enemy( enemy ) || distanceSquared( players_origin, enemy.origin ) > 192 * 192 ||
		     !clear_path( players_origin, enemy, self ) )
			continue;
		// Do not adopt or shorten another effect's existing flash state.
		if ( enemy getFlashBangedStrength() )
			continue;
		enemy setFlashBanged( true );
		self maps\mp\gametypes\_zarena_skill_fx::proc( 405, enemy.origin );
		enemy thread clear_flash();
	}
}

clear_flash()
{
	self endon( "death" );
	wait 1.5;
	if ( live_enemy( self ) )
		self setFlashBanged( false );
}

// 406: one registered, published loan at a time. No takeAllWeapons,
// replacing bag items, switching away from a cutlass or banking elapsed rolls.
gun_tick()
{
	now = getTime();
	if ( !isDefined( self.zarena_gambler_next_gun ) )
		self.zarena_gambler_next_gun = now + 30000;
	if ( now < self.zarena_gambler_next_gun )
		return;
	self.zarena_gambler_next_gun = now + 30000;
	last = self.zarena_gambler_gun;
	self remove_gun( true );
	if ( isDefined( self.zarena_cutlass_until ) || self hasWeapon( "supercutlass_mp" ) ||
	     !isDefined( level.zarena_gambler_guns ) || !level.zarena_gambler_guns.size )
		return;
	owned = self getWeaponsList();
	pool = [];
	foreach ( entry in level.zarena_gambler_guns )
	{
		gun = entry.name;
		if ( !codol_isWeaponPublished( gun ) || self hasWeapon( gun ) )
			continue;
		same_base = false;
		foreach ( carried in owned )
		{
			if ( carried == entry.base || codol_getWeaponBaseName( carried ) == entry.base )
				same_base = true;
		}
		if ( !same_base )
			pool[ pool.size ] = gun;
	}
	if ( !pool.size )
		return;
	choices = [];
	foreach ( gun in pool )
	{
		if ( !isDefined( last ) || gun != last || pool.size == 1 )
			choices[ choices.size ] = gun;
	}
	gun = choices[ randomInt( choices.size ) ];
	before = self getCurrentWeapon();
	self giveWeapon( gun );
	if ( !self hasWeapon( gun ) )
		return;
	// Fill just the newly owned clip, not shared reserve ammo pools.
	self setWeaponAmmoClip( gun, weaponClipSize( gun ) );
	if ( self getWeaponAmmoClip( gun ) <= 0 )
	{
		self takeWeapon( gun );
		return;
	}
	self maps\mp\gametypes\_zarena_skill_fx::proc( 406, self.origin );
	self.zarena_gambler_gun = gun;
	self.zarena_gambler_before_gun = before;
	self switchToWeapon( gun );
}

remove_gun( restore )
{
	if ( !isDefined( self.zarena_gambler_gun ) )
		return;
	gun = self.zarena_gambler_gun;
	before = self.zarena_gambler_before_gun;
	self.zarena_gambler_gun = undefined;
	self.zarena_gambler_before_gun = undefined;
	if ( !self hasWeapon( gun ) )
		return;
	selected = self getCurrentWeapon() == gun;
	self takeWeapon( gun );
	if ( !restore || !selected )
		return;
	if ( isDefined( before ) && before != "none" && self hasWeapon( before ) )
		self switchToWeapon( before );
	else
	{
		weapons = self getWeaponsListPrimaries();
		if ( weapons.size > 0 )
			self switchToWeapon( weapons[ 0 ] );
	}
}

// 407 candidate interpretation: the owner's exploding hand grenade cannot
// hurt other allies. No self-immunity, protection from enemy blasts or
// reduction for arbitrary explosives and bullet/projectile sources.
damage_override( damage, meansofdeath, attacker )
{
	if ( meansofdeath == "MOD_GRENADE_SPLASH" && isDefined( attacker ) && attacker != self &&
	     maps\mp\gametypes\_zarena_skills::active_player( attacker ) &&
	     attacker.sessionteam == "allies" && self.sessionteam == "allies" &&
	     attacker maps\mp\gametypes\_zarena_skills::has( 407 ) )
	{
		if ( damage > 0 )
			self maps\mp\gametypes\_zarena_skill_fx::proc( 407, self.origin );
		return 0;
	}
	return damage;
}
