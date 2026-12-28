// SPDX-License-Identifier: AGPL-3.0-or-later
connect()
{
	self waittill( "begin" );
	self.connected = true;
	self.statusicon = "";
	self.score = 0;
	self.kills = 0;
	self.deaths = 0;
	self.laststand = false;
	self.zhunt = spawnStruct();
	self.zhunt.cash = 0; // 02:10 reference: $0, Lv1.
	self.zhunt.rank = 1;
	self.zhunt.bag = 0;
	self.zhunt.deaths = 0;
	self.zhunt.damage = 0;
	self.zhunt.tokens_used = 0;
	self.zhunt.revive_use_down = false;
	self.zhunt.revive_repeat_time = -1;
	self.zhunt.token_requested = false;
	self.zhunt.token_pending = false;
	self.zhunt.token_checkout = false;
	self.zhunt.health_bonus = 0;
	self.zhunt.charge = 0;
	self.zhunt.skill_active = false;
	self.zhunt.purchasing = false;
	self.zhunt.selecting_bag = false;
	self.zhunt.inventory = [];
	self.downs = 0;
	level.players[level.players.size] = self;
	self maps\mp\gametypes\_zhunt_hud::initPlayer();
	self maps\mp\gametypes\_zhunt_consumables::initPlayer();
	restored = self maps\mp\gametypes\_zhunt_campaign::restoreProgress();
	self maps\mp\gametypes\_zhunt_result::initPlayer();
	self thread hudWatch();
	self thread menuResponses();
	self thread watchReviveUse( "zhunt_revive_press", "+activate", true );
	self thread watchReviveUse( "zhunt_revive_release", "-activate", false );
	self thread maps\mp\gametypes\_zhunt_shop::watch();
	if ( !isDefined( self maps\mp\gametypes\_zhunt_campaign::savedPlayer() ) && !self.isbot )
	{
		point = self startPoint();
		if ( !isDefined( point ) )
			return;
		self.zhunt.selecting_bag = true;
		self.sessionteam = "allies";
		self.sessionstate = "spectator";
		// The backpack popup waits for an acknowledged snapshot. Spawn the
		// spectator so ClientSpawn publishes its initial weapon state first.
		self SetSpectateDefaults( point.origin, point.angles );
		self spawn( point.origin, point.angles );
		self.health = 0;
		self thread openBackpack();
		self waittill( "zhunt_bag_selected" );
	}
	self spawnPlayer( restored );
	self thread maps\mp\_javelin::JavelinUsageLoop();
	self thread maps\mp\gametypes\_zhunt_equipment::watchThrows();
	level notify( "connected", self );
}

disconnect()
{
	self maps\mp\gametypes\_zhunt_entry::clearChapter();
	self maps\mp\gametypes\_zhunt_weapons::playerStopped( "disconnect" );
	self maps\mp\gametypes\_zhunt_campaign::savePlayer();
	self maps\mp\gametypes\_zhunt_hud::shutdownPlayer();
	players = [];
	foreach ( player in level.players )
	{
		if ( player != self )
			players[players.size] = player;
	}
	level.players = players;
}

healthForRank()
{
	value = tableLookup( "mp/zhunt_weapon_upgrade.csv", 0, self.zhunt.rank, 3 );
	starting = tableLookup( "mp/zhunt_weapon_upgrade.csv", 0, 1, 3 );
	return level.zhunt_base_health + int( value ) - int( starting ) + self.zhunt.health_bonus + ( self maps\mp\gametypes\_zhunt_weapons::healthBonus() );
}

startPoint()
{
	starts = getEntArray( "zh_spawn_start", "classname" );
	if ( starts.size == 0 )
	{
		codolPrintLn( "CoDOL zhunt: addon has no zh_spawn_start; falling back to map spawn" );
		foreach ( cn in strTok( "mp_tdm_spawn_allies_start|mp_tdm_spawn|mp_dm_spawn|mp_global_intermission", "|" ) )
		{
			starts = getEntArray( cn, "classname" );
			if ( starts.size > 0 )
				break;
		}
	}
	if ( starts.size == 0 )
		return;
	return starts[self getEntityNumber() % starts.size];
}

reinforcementPoint()
{
	// A teammate can still be outside. Use only the arena's own entry points.
	if ( isDefined( level.zhunt_task ) && isDefined( level.zhunt_task.arena_starts ) )
	{
		starts = level.zhunt_task.arena_starts;
		for ( i = 0; i < starts.size; i++ )
		{
			point = starts[( self getEntityNumber() + i ) % starts.size];
			if ( !( self spawnPointOccupied( point.origin ) ) ) return point;
		}
		return undefined; // Keep the arena checkpoint if every entry is occupied.
	}
	truck = level.zhunt_vehicle;
	escort = isDefined( truck ) && level.zhunt_vehicle_running;
	cityEscort = isDefined( truck ) && getDvar( "mapname" ) == "mp_deathmarch_chap1_b" &&
		!isDefined( level.zhunt_vehicle_completed["2"] );
	if ( cityEscort )
	{
		point = self maps\mp\gametypes\_zhunt_vehicle::revivePoint( truck );
		if ( isDefined( point ) ) return point;
	}
	foreach ( player in level.players )
	{
		if ( player == self || player.sessionstate != "playing" || !isAlive( player ) || player.laststand )
			continue;
		point = self teammateSpawnPoint( player );
		if ( isDefined( point ) ) return point;
	}
	if ( escort && !cityEscort )
		return self maps\mp\gametypes\_zhunt_vehicle::revivePoint( truck );
	return undefined;
}

teammateSpawnPoint( player )
{
	yaw = player.angles[1];
	start = player.origin + ( 0, 0, 18 );
	for ( radius = 72; radius <= 144; radius += 72 )
	{
		for ( i = 0; i < 8; i++ )
		{
			turn = ( i + self getEntityNumber() ) % 8;
			top = start + anglesToForward( ( 0, yaw + turn * 45, 0 ) ) * radius;
			if ( distanceSquared( playerPhysicsTrace( start, top ), top ) > 1 ) continue;
			point = self standingSpawnPoint( top, 56, yaw );
			if ( isDefined( point ) ) return point;
		}
	}
	return undefined;
}

standingSpawnPoint( top, depth, yaw )
{
	bottom = top - ( 0, 0, depth );
	ground = playerPhysicsTrace( top, bottom );
	if ( ground[2] >= top[2] - 1 || ground[2] <= bottom[2] + 1 ) return undefined;
	position = ground + ( 0, 0, 2 );
	if ( distanceSquared( playerPhysicsTrace( position, top ), top ) > 1 ) return undefined;
	if ( self spawnPointOccupied( position ) ) return undefined;
	point = spawnStruct();
	point.origin = position;
	point.angles = ( 0, yaw, 0 );
	return point;
}

// The standing capsule trace tests the world. Check player occupancy separately.
spawnPointOccupied( position )
{
	foreach ( player in common_scripts\_pve_companion::combatants() )
		if ( isDefined( player ) && player != self && player.sessionstate == "playing" && isAlive( player ) &&
			abs( position[2] - player.origin[2] ) < 72 && distance2d( position, player.origin ) < 40 )
			return true;
	return false;
}

spawnPlayer( preserve )
{
	self endon( "disconnect" );
	if ( level.gameEnded || level.zhunt_travelling || level.zhunt_stage_finished )
		return;
	point = self startPoint();
	if ( !isDefined( point ) )
		return;
	// A completed task records a real reached checkpoint. Never respawn ahead
	// of the party or at a future objective merely because it exists in MapEnts.
	if ( isDefined( level.zhunt_checkpoint ) )
		point = level.zhunt_checkpoint;
	if ( level.zhunt_started )
	{
		nearby = self reinforcementPoint();
		if ( isDefined( nearby ) ) point = nearby;
	}
	self.sessionteam = "allies";
	self.sessionstate = "playing";
	self.laststand = false;
	self.statusicon = "";
	self.maxhealth = self healthForRank();
	self.health = self.maxhealth;
	origin = point.origin;
	if ( !level.zhunt_started )
	{
		// The authored positions are above the street. Frozen players cannot
		// fall far enough to begin their standing animation during the countdown.
		bottom = origin - ( 0, 0, 64 );
		floor = playerPhysicsTrace( origin + ( 0, 0, 8 ), bottom );
		if ( floor[2] > bottom[2] + 1 && floor[2] < origin[2] + 7 ) origin = floor;
	}
	// Only a death recovery grants protection. Map travel can also preserve inventory.
	if ( isDefined( self.zhunt.dead ) && self.zhunt.dead )
		self.zhunt.revive_protected_until = getTime() + 3000;
	self spawn( origin, point.angles );
	if ( preserve )
		self restoreInventory();
	else
		self giveBackpack( true );
	self.zhunt.dead = false;
	self.zhunt.token_requested = false;
	self.zhunt.token_checkout = false;
	self.zhunt.token_sku = undefined;
	self maps\mp\gametypes\_zhunt_hud::clearRevive();
	self.zhunt.spawned = true;
	self thread maps\mp\gametypes\_zhunt_entry::showChapter();
	self maps\mp\gametypes\_zhunt_weapons::playerSpawned();
	self freezeControls( !level.zhunt_started || level.zhunt_cinematic );
	self notify( "zhunt_respawned" );
	self thread watchMeleeHold();
}

watchMeleeHold()
{
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "zhunt_respawned" );
	level endon( "game_ended" );
	level endon( "zhunt_travel" );
	for ( ;; )
	{
		while ( !self meleeButtonPressed() ) wait( 0.05 );
		held = getTime();
		while ( self meleeButtonPressed() && getTime() - held < 500 ) wait( 0.05 );
		if ( self meleeButtonPressed() && level.zhunt_started && self.sessionstate == "playing" &&
			 !self.zhunt.selecting_bag && ( self maps\mp\gametypes\_zhunt_weapons::usable() ) &&
			 isDefined( self.codolMeleeWeapon ) && self hasWeapon( self.codolMeleeWeapon ) &&
			 self getCurrentWeapon() != self.codolMeleeWeapon )
			self switchToWeapon( self.codolMeleeWeapon );
		while ( self meleeButtonPressed() ) wait( 0.05 );
	}
}

classIndex( bag )
{
	// Internal test clients have no uploaded profile or account loadouts.
	if ( self.isbot ) return -1;
	character = self getPlayerData( "currentCharacterIndex" );
	if ( !isDefined( character ) || character < 0 || character >= 12 || bag < 0 || bag >= 5 )
		return -1;
	return character * 5 + bag;
}

loadoutWeaponName( index, slot )
{
	weapon = self codol_getLoadoutWeapon( index, slot );
	if ( !isDefined( weapon ) || weapon == "" )
		return "none";
	return weapon;
}

loadoutItemName( index, field )
{
	item = self codol_getLoadoutItem( index, field );
	if ( !isDefined( item ) || item == "" )
		return "none";
	return item;
}

canEquip( bag )
{
	index = self classIndex( bag );
	if ( index < 0 )
		return false;
	return self loadoutWeaponName( index, 0 ) != "none" || self loadoutWeaponName( index, 1 ) != "none";
}

giveBackpack( fillReserve )
{
	index = self classIndex( self.zhunt.bag );
	if ( index < 0 )
		return false;
	primary = self loadoutWeaponName( index, 0 );
	secondary = self loadoutWeaponName( index, 1 );
	if ( primary == "none" && secondary == "none" )
		return false;
	self maps\mp\gametypes\_zhunt_weapons::playerStopped( "backpack" );
	self takeAllWeapons();
	weapons = [];
	weapons[0] = primary;
	weapons[1] = secondary;
	foreach ( weapon in weapons )
	{
		if ( weapon != "none" )
		{
			pistol = codol_getWeaponBaseName( weapon ) == "deserteaglespecial_mp";
			if ( pistol )
				self maps\mp\gametypes\_zhunt_weapons::updatePistolClipScale();
			self giveWeapon( weapon );
			self giveStartAmmo( weapon );
			// A previous recipe may still own the same clip key. Only a
			// fresh grant should seed both hands from the new magazine.
			if ( pistol )
				self setWeaponAmmoClip( weapon, self getWeaponAmmoClip( weapon ), "left" );
			if ( isDefined( fillReserve ) && fillReserve )
				self giveMaxAmmo( weapon );
		}
	}
	self giveBackpackMelee( index );
	items = [];
	items[0] = self loadoutItemName( index, "lethal" );
	items[1] = self loadoutItemName( index, "special" );
	items[2] = self loadoutItemName( index, "tactical" );
	// Pick 10 stores doubles as flags on lethal/tactical, not extra buttons.
	items[3] = self codol_getLoadoutAmmoCount( index, 0 );
	items[4] = self codol_getLoadoutAmmoCount( index, 1 );
	self maps\mp\gametypes\_zhunt_equipment::grant( items );
	self maps\mp\gametypes\_zhunt_consumables::equip();
	selected = primary;
	if ( selected == "none" )
		selected = secondary;
	self.class_num = index;
	self.primaryWeapon = primary;
	self.secondaryWeapon = secondary;
	self setSpawnWeapon( selected );
	self switchToWeapon( selected );
	if ( !self.isbot )
		self codol_applyProfileCharacter( "tf", selected );
	return true;
}

giveBackpackMelee( index )
{
	self.codolMeleeWeapon = undefined;
	knife = self loadoutItemName( index, "meleeWpn" );
	sword = self loadoutItemName( index, "swordWpn" );
	carried = self codol_setCarriedKnife( knife );
	if ( sword != "none" && sword != "" && codol_weaponSourceAvailable( sword ) )
		weapon = codol_getDefaultWeapon( sword );
	else
	{
		if ( !carried ) return;
		weapon = "defaultknife_mp";
		if ( knife != "none" )
			weapon = tableLookup( "mp/coKnifeStatsTable.csv", 0, knife, 4 );
		if ( !isDefined( weapon ) || weapon == "" || !codol_weaponSourceAvailable( weapon ) ) return;
	}
	self giveWeapon( weapon );
	if ( self hasWeapon( weapon ) )
		self.codolMeleeWeapon = weapon;
}

openBackpack()
{
	self endon( "disconnect" );
	self endon( "zhunt_bag_selected" );
	while ( self.zhunt.selecting_bag && !level.gameEnded )
	{
		if ( self openpopupMenu( "changeclass_marines" ) != 0 )
			return;
		wait( 0.05 );
	}
}

menuResponses()
{
	self endon( "disconnect" );
	for ( ;; )
	{
		self waittill( "menuresponse", menu, response );
		if ( menu == "respawnpopupmenurevive" )
		{
			if ( !isDefined( self.zhunt.dead ) || !self.zhunt.dead || self.zhunt.token_pending ||
				 !isDefined( self.zhunt_revive_panel ) || !self.zhunt_revive_panel )
				continue;
			if ( self.zhunt.token_checkout )
			{
				if ( response == "cancelPurchase" )
				{
					self.zhunt.token_checkout = false;
					self.zhunt.token_sku = undefined;
					if ( !self useButtonPressed() )
						self.zhunt.revive_use_down = false;
				}
				else if ( !isDefined( self.zhunt.token_sku ) && response.size > 12 && getSubStr( response, 0, 12 ) == "purchaseSku_" )
					self.zhunt.token_sku = getSubStr( response, 12, response.size );
			}
			else if ( response == "use_token" )
				self.zhunt.token_requested = true;
			continue;
		}
		if ( menu != "changeclass" && menu != "class" && menu != "changeclass_marines" && menu != "changeclass_opfor" )
			continue;
		if ( !self.zhunt.selecting_bag )
			continue;
		parts = strTok( response, "," );
		if ( parts.size == 0 )
			continue;
		bag = getClassIndex( parts[0] );
		if ( bag < 0 || bag >= 5 || !self canEquip( bag ) )
			continue;
		if ( isDefined( self.zhunt.bag_purchase ) && !self maps\mp\gametypes\_zhunt_shop::finishBagPurchase( bag ) )
			continue;
		self.zhunt.bag = bag;
		self.zhunt.selecting_bag = false;
		self closepopupMenu();
		self closeInGameMenu();
		self notify( "zhunt_bag_selected" );
	}
}

saveInventory( held )
{
	self captureInventory( self.zhunt, held );
}

captureInventory( snapshot, held )
{
	snapshot.inventory = [];
	if ( !isDefined( held ) ) held = self getCurrentWeapon();
	snapshot.active_weapon = held;
	foreach ( weapon in self getWeaponsList() )
	{
		entry = spawnStruct();
		entry.name = weapon;
		entry.clip = self getWeaponAmmoClip( weapon );
		if ( codol_getWeaponBaseName( weapon ) == "deserteaglespecial_mp" || isSubStr( weapon, "akimbo" ) )
			entry.clip_left = self getWeaponAmmoClip( weapon, "left" );
		entry.stock = self getWeaponAmmoStock( weapon );
		snapshot.inventory[snapshot.inventory.size] = entry;
	}
}

restoreInventory()
{
	index = self classIndex( self.zhunt.bag );
	self takeAllWeapons();
	if ( index >= 0 )
	{
		self.class_num = index;
		self giveBackpackMelee( index );
	}
	foreach ( entry in self.zhunt.inventory )
	{
		if ( codol_getWeaponBaseName( entry.name ) == "deserteaglespecial_mp" )
			self maps\mp\gametypes\_zhunt_weapons::updatePistolClipScale();
		self giveWeapon( entry.name );
		self setWeaponAmmoStock( entry.name, entry.stock );
		self setWeaponAmmoClip( entry.name, entry.clip );
		if ( isDefined( entry.clip_left ) )
			self setWeaponAmmoClip( entry.name, entry.clip_left, "left" );
	}
	selected = self.zhunt.active_weapon;
	if ( !isDefined( selected ) || selected == "none" || !self hasWeapon( selected ) )
		selected = self.primaryWeapon;
	if ( !isDefined( selected ) || selected == "none" || !self hasWeapon( selected ) )
		selected = self.secondaryWeapon;
	if ( isDefined( selected ) && selected != "none" && self hasWeapon( selected ) )
	{
		self setSpawnWeapon( selected );
		self switchToWeapon( selected );
		if ( !self.isbot )
			self codol_applyProfileCharacter( "tf", selected );
	}
	if ( isDefined( self.zhunt.equipment ) && self.zhunt.equipment.size == 3 )
		self setOffhandEquipment( self.zhunt.equipment[0], self.zhunt.equipment[1], self.zhunt.equipment[2] );
	self maps\mp\gametypes\_zhunt_consumables::equip();
}

killed()
{
	if ( isDefined( self.zhunt.dead ) && self.zhunt.dead )
		return;
	self.zhunt.dead = true;
	self maps\mp\gametypes\_zhunt_result::recordDeath();
	self.zhunt.deaths++;
	self.deaths = int( self.deaths ) + 1;
	self.downs++;
	// Capture the owned form before stopping beta removes the equipped power weapon.
	held = self maps\mp\gametypes\_zhunt_weapons::duplicableWeapon( self getCurrentWeapon() );
	self maps\mp\gametypes\_zhunt_weapons::playerStopped( "death" );
	self saveInventory( held );
	// Keep dead player health non-positive so PM_DEAD (pm_type=8) never enters
	// 1649370 snapshot projection with positive health (which permanently rejects frames).
	self.health = 0;
	self.sessionstate = "dead";
	self thread reviveWait();
}

reviveHoldComplete( started )
{
	return started >= 0 && getTime() - started >= 500;
}

revivePanelOpen()
{
	return isDefined( self.zhunt.dead ) && self.zhunt.dead && !self.zhunt.token_pending &&
		!self.zhunt.token_checkout && isDefined( self.zhunt_revive_panel ) && self.zhunt_revive_panel;
}

watchReviveUse( event, command, pressed )
{
	self endon( "disconnect" );
	self notifyOnPlayerCommand( event, command );
	for ( ;; )
	{
		self waittill( event );
		// The VM can resume the two listeners in reverse order in one tick.
		// A pair ends in the original state: a tap stays up, a re-press starts over.
		if ( self.zhunt.revive_use_down == pressed )
		{
			self.zhunt.revive_repeat_time = getTime();
			continue;
		}
		if ( self.zhunt.revive_repeat_time != getTime() )
			self.zhunt.revive_use_down = pressed;
		if ( !self revivePanelOpen() )
		{
			self.zhunt.revive_use_start = -1;
			continue;
		}

		// Latch a completed hold on release, never queue it behind an unopened menu.
		if ( !pressed && reviveHoldComplete( self.zhunt.revive_use_start ) )
			self.zhunt.token_requested = true;
		self.zhunt.revive_use_start = -1;
		if ( self.zhunt.revive_use_down )
			self.zhunt.revive_use_start = getTime();
	}
}

reviveWait()
{
	self endon( "disconnect" );
	// 25 sec is the visible death-screen wait in the chapter reference.
	deadline = getTime() + 25000;
	// Ignore keys already held at death, and clear stale +activate state left
	// behind when an alive popup menu consumed the matching key release.
	buttonDown = self useButtonPressed();
	if ( !buttonDown )
		self.zhunt.revive_use_down = false;
	buttonStart = -1;
	self.zhunt.revive_use_start = -1;
	coins = self reviveToken( 0, self.downs );
	limit = getDvarInt( "scr_zhunt_max_revives" );
	while ( !level.gameEnded && !level.zhunt_travelling && !level.zhunt_stage_finished && self.zhunt.dead )
	{
		if ( coins < 0 )
			coins = self reviveToken( 0, self.downs );
		remaining = -1;
		if ( limit > 0 )
			remaining = limit - self.zhunt.tokens_used;
		self maps\mp\gametypes\_zhunt_hud::setRevive( max( 0, int( ( deadline - getTime() + 999 ) / 1000 ) ), coins, remaining );
		if ( self.zhunt.token_checkout && isDefined( self.zhunt.token_sku ) )
		{
			sku = self.zhunt.token_sku;
			self.zhunt.token_sku = undefined;
			self.zhunt.token_pending = true;
			result = self reviveTokenPurchase( sku, self.downs, false, false );
			while ( result == 0 )
			{
				wait( 0.05 );
				result = self reviveTokenPurchase( sku, self.downs, true, false );
			}
			if ( result > 0 )
			{
				coins = result - 1;
				self maps\mp\gametypes\_zhunt_hud::setRevive( max( 0, int( ( deadline - getTime() + 999 ) / 1000 ) ), coins, remaining );
			}
			self reviveTokenUi( int( result > 0 ) );
			self.zhunt.token_pending = false;
			self.zhunt.token_checkout = false;
			self.zhunt.token_requested = false;
			buttonDown = self useButtonPressed();
			if ( !buttonDown )
				self.zhunt.revive_use_down = false;
		}

		panelOpen = self revivePanelOpen();
		down = self useButtonPressed();
		if ( !panelOpen )
			buttonStart = -1;
		else if ( down && !buttonDown )
			buttonStart = getTime();
		buttonDown = down;
		// Count a release sampled exactly at the threshold before clearing it.
		confirmed = panelOpen && ( self.zhunt.token_requested ||
			reviveHoldComplete( buttonStart ) || reviveHoldComplete( self.zhunt.revive_use_start ) );
		if ( !down )
			buttonStart = -1;

		// Menu confirmation and both input paths share one debit per death.
		if ( confirmed && !self.zhunt.token_checkout && coins >= 0 && remaining != 0 )
		{
			self.zhunt.token_requested = false;
			buttonStart = -1;
			self.zhunt.revive_use_start = -1;
			if ( coins == 0 )
			{
				self.zhunt.token_checkout = ( self reviveTokenUi( 2 ) == 1 );
				wait( 0.05 );
				continue;
			}
			self.zhunt.token_pending = true;
			// One stock debit. Poll the same death generation until resolved.
			result = self reviveToken( 1, self.downs );
			while ( result == 0 )
			{
				wait( 0.05 );
				result = self reviveToken( 2, self.downs );
			}
			self.zhunt.token_pending = false;
			if ( result == 1 )
			{
				self.zhunt.tokens_used++;
				self spawnPlayer( true );
				return;
			}
			coins = self reviveToken( 0, self.downs );
			buttonDown = self useButtonPressed();
		}
		if ( getTime() >= deadline )
		{
			// Automatic respawn requires a living teammate; otherwise the team
			// defeat window remains meaningful and allows a token rescue.
			foreach ( player in level.players )
			{
				if ( player != self && player.sessionstate == "playing" )
				{
					self spawnPlayer( false );
					return;
				}
			}
		}
		wait( 0.05 );
	}
	self.zhunt.token_requested = false;
	self.zhunt.token_checkout = false;
	self.zhunt.token_sku = undefined;
	self maps\mp\gametypes\_zhunt_hud::clearRevive();
}

credit( amount, source )
{
	if ( amount <= 0 )
		return;
	self.zhunt.cash += int( amount );
	self notify( "zhunt_cash_awarded", int( amount ), source );
}

creditBounty( target, amount, source, style )
{
	if ( target.zhunt_parts.size == 0 || source == "pve1_headshot" )
		amount *= self maps\mp\gametypes\_zhunt_consumables::cashScale();
	amount = int( amount );
	if ( amount <= 0 ) return;
	self credit( amount, source );
	self codol_publishZhuntBounty( target, style, amount );
}

hudWatch()
{
	self endon( "disconnect" );
	while ( !level.gameEnded && !level.zhunt_travelling )
	{
		self maps\mp\gametypes\_zhunt_hud::updatePlayer( self.zhunt.cash, self.zhunt.rank, self.health, self.maxhealth, self.zhunt.charge, self.zhunt.skill_active );
		wait( 0.1 );
	}
}
