// zm perk machines and Pack-a-Punch.
//
// Port of T5's maps\_zombiemode_perks.gsc (2,118 lines).
//
// TAKEN, by T5 function:
//   init                          :5     -- the zombie_vending /
//                                           zombie_vending_upgrade sweeps and
//                                           the zombie_perk_cost tuning.
//   vending_trigger_think         :1083  -- THE MACHINE: per-perk cost, the
//                                           power gate (level waittill
//                                           "<perk>_power_on"), the hint
//                                           string, and the buy loop with its
//                                           already-have / too-poor / four-perk
//                                           refusals.
//   perk_give_bottle_begin        :1811  -- the bottle weapon per perk.
//   perk_give_bottle_end          :1882
//   give_perk                     :1456  -- SetPerk, the juggernog health
//                                           bump and teammate revive speed.
//   perk_think                    :1566  -- CoDOL removes vending perks on death.
//   vending_weapon_upgrade        :393   -- Pack-a-Punch: pay, take the gun,
//                                           hand back its _upgraded variant.
//   vending_weapon_upgrade_cost   :519
//   wait_for_player_to_take       :538
//   wait_for_timeout              :595
//   turn_*_on                     :709-:1005 -- collapsed into the single
//                                           power notify fan-out that
//                                           _zombiemode_power.gsc sends.
//
// NOT TAKEN, and why:
//   2026-09-20: third_person_weapon_upgrade (:283) and do_knuckle_crack /
//   upgrade_knuckle_crack_begin / _end (:611,:624,:663) -- the Pack-a-Punch
//   presentation rig -- are now PORTED, and the reason they could be is that
//   neither actually needed a scripted animation.  Re-reading T5:
//     * third_person_weapon_upgrade is a script_model rig driven by setModel
//       / rotateto / moveto / delete.  Every one of those is registered.
//     * the knuckle crack is a WEAPON SWAP: T5 takes the held gun, gives
//       "zombie_knuckle_crack" and switches to it, and the animation is the
//       weapon's own viewmodel anim, played by the CLIENT.  MEASURED,
//       docs/zone_assets/ALL_weapon.txt: "zombie_knuckle_crack" ships in
//       common_gametype_zm, so the client has the viewmodel and its anims.
//   The two calls T5 makes that are genuinely unavailable are named at their
//   call sites below: useweaponhidetags (the world-gun tag cull) and the
//   AllowLean / AllowCrouch / AllowProne / AllowMelee quartet (of T5's six
//   movement locks only AllowAds and AllowSprint are registered here).
//   T5 perk_hud_create / _destroy / _flash / perk_flash_audio (:1632-:1809)
//   are replaced by _zombiemode_loadoutperks' shared bottom-right HUD using
//   the mounted CoDOL perk table's own potion icons.
//   check_player_has_perk (:1520) -- SetInvisibleToPlayer, not registered.
//   revive_solo_fx / electric_perks_dialog / place_additionalprimaryweapon_
//   machine / give_random_perk / lose_random_perk / quantum_bomb_* -- separate
//   systems or FX only.
//
// FOUR BUILTINS T5 USES HERE THAT THIS SERVER DOES NOT REGISTER (MEASURED
// 2026-09-20): AllowLean, AllowMelee, AllowCrouch, AllowProne.  T5 clamps the
// player's movement while they drink.  AllowAds and AllowSprint ARE
// registered and are used; the other four clamps are simply absent, so a
// player can still crouch and melee mid-drink.
//
// ONE MORE: SetMaxHealth is not registered either.  Juggernog therefore writes
// self.maxhealth and self.health directly, which is how the zm spawn path
// already sets a player's health (_zombiemode.gsc spawnPlayer).

#include maps\mp\gametypes\_zombiemode_utility;

init()
{
	set_zombie_var( "zombie_perk_juggernaut_health", 160 );

	if ( !isDefined( level.packapunch_timeout ) )
		level.packapunch_timeout = 15;

	// MEASURED, docs/zone_assets/ALL_fx.txt: CoDOL ships T5's own
	// Pack-a-Punch effect as "maps/zombie/fx_zombie_packapunch" in
	// common_gametype_zm.  third_person_weapon_upgrade guards the lookup.
	level._effect[ "packapunch_fx" ] = loadfx( "maps/zombie/fx_zombie_packapunch" );
	maps\mp\gametypes\_zombiemode_upgrade::init();
	maps\mp\gametypes\_zombiemode_vending_fx::init();

	// CoDOL aliases, not T5 names.  MEASURED: the T5 names are absent from
	// docs/zone_assets/ALL_sound.txt; these ship in common_gametype_zm.
	add_sound( "perk_deny", "evt_perk_deny" );
	add_sound( "bottle_dispense", "evt_bottle_dispense" );

	vending_triggers = getEntArray( "zombie_vending", "targetname" );
	// The perks this MAP carries, for _zombiemode_powerups::free_perk_powerup:
	// T5 :2293 draws the free perk from the machines that exist, so a player
	// cannot be handed a perk the map has no machine for.
	level.zombie_perk_machines = [];
	for ( i = 0; i < vending_triggers.size; i++ )
	{
		if ( isDefined( vending_triggers[ i ].script_noteworthy ) )
			level.zombie_perk_machines[ level.zombie_perk_machines.size ] = vending_triggers[ i ].script_noteworthy;
		vending_triggers[ i ] thread vending_trigger_think();
	}

	upgrade_triggers = getEntArray( "zombie_vending_upgrade", "targetname" );
	for ( i = 0; i < upgrade_triggers.size; i++ )
		upgrade_triggers[ i ] thread vending_weapon_upgrade();

	codolprintln( "CoDOL zm: " + vending_triggers.size + " perk machines, " +
		upgrade_triggers.size + " pack-a-punch\n" );
}

// CoDOL battery-era vending: the player's first through fourth bottles cost
// 2, 3, 4 and 5 batteries, regardless of machine or party size. Count owned
// vending perks; backpack passives and consumable perk-pop effects are separate.
perk_cost()
{
	count = 0;
	if ( isDefined( self.num_perks ) )
		count = self.num_perks;
	if ( count < 0 )
		count = 0;
	if ( count > 3 )
		count = 3;
	return 2 + count;
}

// Shared by the use transaction and its tests; no waits between validation
// and native energy debit. The score purse is not involved in vending.
try_pay_for_perk( perk )
{
	if ( !is_player_valid( self ) || is_true( self.is_drinking ) || self has_perk( perk ) )
		return 0;
	if ( isDefined( self.num_perks ) && self.num_perks >= 4 )
		return 0;
	cost = self perk_cost();
	energy = cost * maps\mp\gametypes\_zombiemode_rules::battery_energy_unit();
	if ( !isDefined( self.zombieenergy ) || self.zombieenergy < energy )
		return 0;
	self.zombieenergy -= energy;
	return cost;
}

perk_name( perk )
{
	switch( perk )
	{
	case "specialty_armorvest":
		return "Juggernog";
	case "specialty_quickrevive":
		return "Quick Revive";
	case "specialty_fastreload":
		return "Speed Cola";
	case "specialty_rof":
		return "Double Tap";
	case "specialty_longersprint":
		return "Stamin-Up";
	case "specialty_flakjacket":
		return "PhD Flopper";
	case "specialty_deadshot":
		return "Deadshot Daiquiri";
	case "specialty_additionalprimaryweapon":
		return "Mule Kick";
	}
	return perk;
}

// T5 :1811.
// MEASURED (qconsole.log, 2 occurrences): "precacheItem must be called before
// any wait statements in the gametype or level script", thrown at the
// precacheItem( bottle ) that used to sit after `level waittill(
// perk + "_power_on" )` in vending().  Every bottle is precached here instead,
// from init, which is inside the precache window.
precache_perk_bottles()
{
	perks = perk_list();
	for ( i = 0; i < perks.size; i++ )
	{
		bottle = perk_bottle( perks[ i ] );
		if ( isDefined( bottle ) )
			precacheItem( bottle );
	}
}

// array() is NOT a registered builtin on this server (MEASURED; the same note
// is already on zm/character/character_zm_zombie.gsc:31), so the list is built
// by assignment.
perk_list()
{
	list = [];
	list[ list.size ] = "specialty_armorvest";
	list[ list.size ] = "specialty_quickrevive";
	list[ list.size ] = "specialty_fastreload";
	list[ list.size ] = "specialty_rof";
	list[ list.size ] = "specialty_longersprint";
	list[ list.size ] = "specialty_flakjacket";
	list[ list.size ] = "specialty_deadshot";
	list[ list.size ] = "specialty_additionalprimaryweapon";
	return list;
}

// The four original perk-machine keys are mounted in
// localized_common_gametype_zm. Each takes a battery count as &&1 and the perk
// explanation as &&2. Missing &&2 crashes the client when it looks at a
// machine. The separate solo Quick Revive key and later T5 perk keys are not
// mounted in this build; solo Quick Revive uses the normal key and the same
// battery ladder. Unknown/custom machines use a literal fallback below.
perk_hint( perk )
{
	switch( perk )
	{
	case "specialty_armorvest":
		return &"ZOMBIE_PERK_JUGGERNAUT";
	case "specialty_quickrevive":
		return &"ZOMBIE_PERK_QUICKREVIVE";
	case "specialty_fastreload":
		return &"ZOMBIE_PERK_FASTRELOAD";
	case "specialty_rof":
		return &"ZOMBIE_PERK_DOUBLETAP";
	}

	return undefined;
}

perk_hint_detail( perk )
{
	switch( perk )
	{
	case "specialty_armorvest":
		return &"ZOMBIE_PERK_JUGGERNAUT_EXP";
	case "specialty_quickrevive":
		return &"ZOMBIE_PERK_QUICKREVIVE_EXP";
	case "specialty_fastreload":
		return &"ZOMBIE_PERK_FASTRELOAD_EXP";
	case "specialty_rof":
		return &"ZOMBIE_PERK_DOUBLETAP_EXP";
	}

	return undefined;
}

set_purchase_hint( player, cost )
{
	perk = self.script_noteworthy;
	key = perk_hint( perk );
	if ( isDefined( key ) )
	{
		// Keep references on the wire: the original client resolves the price,
		// battery icon, description and line break from both format arguments.
		self setHintString( key, cost, perk_hint_detail( perk ) );
		return;
	}
	hint = "Press [{+activate}] to buy " + perk_name( perk ) + " (##1 x " + cost + ")";
	self setHintString( hint );
}

// Ownership excludes the shared machine from this player's use targets and
// hints. Other players keep their own availability and next-bottle price.
refresh_purchase_hints()
{
	cost = self perk_cost();
	machines = getEntArray( "zombie_vending", "targetname" );
	foreach ( machine in machines )
	{
		if ( !isDefined( machine.script_noteworthy ) )
			continue;
		if ( self has_perk( machine.script_noteworthy ) )
		{
			machine disablePlayerUse( self );
			continue;
		}
		machine enablePlayerUse( self );
		if ( !is_true( machine.zm_perk_powered ) )
			continue;
		machine set_purchase_hint( self, cost );
	}
}

perk_bottle( perk )
{
	switch( perk )
	{
	case "specialty_armorvest":
		return "zombie_perk_bottle_jugg";
	case "specialty_quickrevive":
		return "zombie_perk_bottle_revive";
	case "specialty_fastreload":
		return "zombie_perk_bottle_sleight";
	case "specialty_rof":
		return "zombie_perk_bottle_doubletap";
	case "specialty_longersprint":
		return "zombie_perk_bottle_marathon";
	case "specialty_flakjacket":
		return "zombie_perk_bottle_nuke";
	case "specialty_deadshot":
		return "zombie_perk_bottle_deadshot";
	case "specialty_additionalprimaryweapon":
		return "zombie_perk_bottle_additionalprimaryweapon";
	}
	return undefined;
}

// T5 :1083.  self is a zombie_vending trigger; script_noteworthy is the perk.
vending_trigger_think()
{
	perk = self.script_noteworthy;

	if ( !isDefined( perk ) )
	{
		codolprintln( "CoDOL zm: a zombie_vending trigger has no script_noteworthy; ignored\n" );
		return;
	}

	self setCursorHint( "HINT_NOICON" );
	self useTriggerRequireLookAt();
	self setHintString( &"ZOMBIE_NEED_POWER" );
	self.zm_perk_powered = false;
	self maps\mp\gametypes\_zombiemode_vending_fx::prepare();

	level waittill( perk + "_power_on" );
	self.zm_perk_powered = true;
	self maps\mp\gametypes\_zombiemode_vending_fx::power_on();
	// codoMP_319: CoDOL's machine power-up sound (common_gametype_zm).
	self playSound( "zmb_perks_power_on" );

	self set_purchase_hint( undefined, 2 );
	foreach ( player in level.players )
		player refresh_purchase_hints();

	for ( ;; )
	{
		self waittill( "trigger", player );

		if ( !isDefined( player ) || !isPlayer( player ) )
			continue;

		if ( !is_player_valid( player ) )
			continue;

		if ( !player useButtonPressed() )
			continue;

		if ( player in_revive_trigger() )
			continue;

		if ( is_true( player.is_drinking ) )
		{
			wait( 0.1 );
			continue;
		}

		if ( player has_perk( perk ) )
			continue;

		if ( !player try_pay_for_perk( perk ) )
		{
			self play_sound_on_ent( "perk_deny" );
			wait( 0.5 );
			continue;
		}

		self play_sound_on_ent( "bottle_dispense" );

		gun = player perk_give_bottle_begin( perk );

		// T5 waits for the drink animation to finish via
		// waittill_any( "fake_death", "death", "player_downed",
		// "weapon_change_complete" ).  waittill_any is not a builtin here and
		// there is no weapon_change_complete notify without the animation
		// layer, so the drink is timed: 2.5s is T5's bottle length.
		player thread perk_drink_timer();
		player waittill_either( "player_downed", "perk_drink_done" );

		player perk_give_bottle_end( gun );

		if ( !is_player_valid( player ) )
			continue;

		player give_perk( perk );
	}
}

perk_drink_timer()
{
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "player_downed" );
	wait( 2.5 );
	self notify( "perk_drink_done" );
}

// T5 :1811, minus the four unregistered movement clamps (see the header).
perk_give_bottle_begin( perk )
{
	self.is_drinking = true;

	self allowAds( false );
	self maps\mp\gametypes\_zombiemode_movement::allow_sprint( false );

	wait( 0.05 );

	if ( self getStance() == "prone" )
		self setStance( "crouch" );

	gun = self getCurrentWeapon();

	bottle = perk_bottle( perk );
	if ( isDefined( bottle ) && getWeaponIndexFromName( bottle ) > 0 )
	{
		self giveWeapon( bottle );
		self switchToWeapon( bottle );
	}

	return gun;
}

// T5 :1882.
perk_give_bottle_end( gun )
{
	if ( isAlive( self ) && !is_true( self.laststand ) )
	{
		self allowAds( true );
		self maps\mp\gametypes\_zombiemode_movement::allow_sprint( true );
	}

	bottles = [];
	bottles[ 0 ] = "zombie_perk_bottle_jugg";
	bottles[ 1 ] = "zombie_perk_bottle_revive";
	bottles[ 2 ] = "zombie_perk_bottle_sleight";
	bottles[ 3 ] = "zombie_perk_bottle_doubletap";
	bottles[ 4 ] = "zombie_perk_bottle_marathon";
	bottles[ 5 ] = "zombie_perk_bottle_nuke";
	bottles[ 6 ] = "zombie_perk_bottle_deadshot";
	bottles[ 7 ] = "zombie_perk_bottle_additionalprimaryweapon";

	for ( i = 0; i < bottles.size; i++ )
	{
		if ( self hasWeapon( bottles[ i ] ) )
			self takeWeapon( bottles[ i ] );
	}

	if ( isAlive( self ) && !is_true( self.laststand ) &&
		isDefined( gun ) && gun != "none" && self hasWeapon( gun ) )
		self switchToWeapon( gun );

	self.is_drinking = false;
}

// Nacht has no vending triggers, but still mounts the free-drink pickup.
// Use the four implemented basic drinks there instead of consuming it empty.
available_drink_perks()
{
	if ( isDefined( level.zombie_perk_machines ) && level.zombie_perk_machines.size > 0 )
		return level.zombie_perk_machines;
	perks = [];
	perks[ 0 ] = "specialty_armorvest";
	perks[ 1 ] = "specialty_quickrevive";
	perks[ 2 ] = "specialty_fastreload";
	perks[ 3 ] = "specialty_rof";
	return perks;
}

// The map uses T5 machine names. C1's perk slots do not recognize armorvest,
// quickrevive or rof; keep drink ownership separately and publish the native
// reload/fire modifiers without replacing the player's backpack perk slots.
has_perk( perk )
{
	if ( isDefined( self.zm_perks ) && is_true( self.zm_perks[ perk ] ) )
		return true;
	if ( perk == "specialty_armorvest" || perk == "specialty_quickrevive" || perk == "specialty_rof" )
		return false;
	return self hasPerk( perk );
}

// T5 :1456.
give_perk( perk )
{
	if ( self has_perk( perk ) )
		return;
	if ( perk == "specialty_fastreload" )
	{
		self setAbilityModifier( "modReloadSpeedScale" );
		self setAbilityModifierValue( "modReloadSpeedScale", 2 );
	}
	else if ( perk == "specialty_rof" )
	{
		self setAbilityModifier( "modRateOfFire" );
		self setAbilityModifierValue( "modRateOfFire", 1.33 );
	}
	else if ( perk != "specialty_armorvest" && perk != "specialty_quickrevive" )
		self setPerk( perk );

	if ( !isDefined( self.num_perks ) )
		self.num_perks = 0;
	self.num_perks++;

	if ( !isDefined( self.zm_perks ) )
		self.zm_perks = [];
	self.zm_perks[ perk ] = true;

	if ( perk == "specialty_armorvest" )
	{
		// T5 SetMaxHealth( zombie_perk_juggernaut_health ); not registered
		// here, so the two fields the spawn path already writes are written.
		self.premaxhealth = self.maxhealth;
		self.maxhealth = level.zombie_vars[ "zombie_perk_juggernaut_health" ];
		self.health = self.maxhealth;
	}

	// Quick Revive speeds teammate rescue. CoDOL solo self-revival is paid
	// through the revive-token panel, never T5's free extra-life counter.

	self notify( "perk_bought", perk );
	self maps\mp\gametypes\_zombiemode_loadoutperks::refresh_effect_icons();
	self refresh_purchase_hints();
	self thread perk_think( perk );
}

// CoDOL vending bottles survive a down/revive; full death removes them and
// the next spawn resets the bottle count and its corresponding purchase price.
perk_think( perk )
{
	self endon( "disconnect" );

	self waittill( "death" );

	if ( perk == "specialty_fastreload" )
		self unsetAbilityModifier( "modReloadSpeedScale" );
	else if ( perk == "specialty_rof" )
		self unsetAbilityModifier( "modRateOfFire" );
	else if ( perk != "specialty_armorvest" && perk != "specialty_quickrevive" )
		self unsetPerk( perk );

	if ( isDefined( self.num_perks ) && self.num_perks > 0 )
		self.num_perks--;

	if ( isDefined( self.zm_perks ) )
		self.zm_perks[ perk ] = undefined;

	if ( perk == "specialty_armorvest" )
	{
		self.maxhealth = self.premaxhealth;
		if ( self.health > self.maxhealth )
			self.health = self.maxhealth;
	}

	self notify( "perk_lost", perk );
	self maps\mp\gametypes\_zombiemode_loadoutperks::refresh_effect_icons();
	self refresh_purchase_hints();
}

// ==========================================================================
// PACK-A-PUNCH -- T5 :393 vending_weapon_upgrade, :519 cost, :538 / :595 the
// take-or-time-out pair.
//
// The upgrade names are real content here: MEASURED from
// docs/zone_assets/ALL_weapon.txt, CoDOL's zm zones ship 40-odd
// "<base>_upgraded_zm" weapons alongside their bases, which is exactly the
// pairing maps\mp\gametypes\_zombiemode_weapons::add_zombie_weapon records.
// ==========================================================================

vending_weapon_upgrade_cost()
{
	return self maps\mp\gametypes\_zombiemode_upgrade::cost();
}

vending_weapon_upgrade()
{
	self maps\mp\gametypes\_zombiemode_upgrade::vending();
}

// ==========================================================================
// THE PACK-A-PUNCH PRESENTATION.  T5 _zombiemode_perks.gsc:283
// third_person_weapon_upgrade, :611 do_knuckle_crack, :624
// upgrade_knuckle_crack_begin, :663 upgrade_knuckle_crack_end.
//
// Listed as deferred by the previous pass on the grounds that both were
// animscripted().  Neither is -- see the header.  Ported.
// ==========================================================================

// T5 :611.  Self is the player.  Swap to the knuckles for the duration of
// the upgrade, then swap back.
//
// waittill_any is not a registered builtin and _zombiemode_utility has only
// the two-message waittill_either; the four T5 messages are covered by a
// notify-relay thread per message onto one struct, which is what waittill_any
// is.
do_knuckle_crack()
{
	self endon( "disconnect" );

	gun = self upgrade_knuckle_crack_begin();
	if ( !isDefined( gun ) )
		return;

	waiter = spawnStruct();
	self thread knuckle_crack_relay( waiter, "death" );
	self thread knuckle_crack_relay( waiter, "fake_death" );
	self thread knuckle_crack_relay( waiter, "player_downed" );
	self thread knuckle_crack_relay( waiter, "weapon_change_complete" );

	waiter waittill( "done" );

	self upgrade_knuckle_crack_end( gun );
}

knuckle_crack_relay( waiter, message )
{
	self endon( "disconnect" );
	waiter endon( "done" );

	self waittill( message );

	waiter notify( "done" );
}

// T5 :624.
//
// T5 locks six movement modes.  MEASURED: of AllowLean / AllowAds /
// AllowSprint / AllowCrouch / AllowProne / AllowMelee, only AllowAds and
// AllowSprint are registered on this server, so those two are set and the
// other four are not faked.  T5's "if prone, stand up to crouch" is done with
// getStance / setStance, which ARE registered.
upgrade_knuckle_crack_begin()
{
	weapon = "zombie_knuckle_crack";

	// MEASURED, docs/zone_assets/ALL_weapon.txt: zombie_knuckle_crack ships
	// in common_gametype_zm.  Validated the same way every other zm weapon
	// is, so a zone without it degrades to "no presentation" rather than to
	// a player left holding nothing.
	precacheItem( weapon );
	if ( getWeaponIndexFromName( weapon ) <= 0 )
		return undefined;

	gun = self getCurrentWeapon();
	if ( !isDefined( gun ) || gun == "none" )
		return undefined;

	self allowAds( false );
	self maps\mp\gametypes\_zombiemode_movement::allow_sprint( false );

	if ( self getStance() == "prone" )
		self setStance( "crouch" );

	self notify( "zmb_lost_knife" );
	self takeWeapon( gun );

	self giveWeapon( weapon );
	self switchToWeapon( weapon );

	return gun;
}

// T5 :663.
upgrade_knuckle_crack_end( gun )
{
	weapon = "zombie_knuckle_crack";

	self allowAds( true );
	self maps\mp\gametypes\_zombiemode_movement::allow_sprint( true );

	self takeWeapon( weapon );

	if ( self maps\mp\gametypes\_zombiemode_laststand::player_is_in_laststand() )
		return;

	// The caller gives and switches to the upgraded weapon straight after
	// this returns; falling back to a primary only matters when it did not
	// (the player went down, or the machine timed out).
	primaries = self getWeaponsListPrimaries();
	if ( isDefined( primaries ) && primaries.size > 0 )
		self switchToWeapon( primaries[ 0 ] );
}

// T5 :283 third_person_weapon_upgrade.  Self is the player, machine is the
// Pack-a-Punch trigger.
//
// T5 takes (current_weapon, origin, angles, packa_rollers, perk_machine) off
// the machine's own authored struct.  CoDOL's zm maps author the machine as a
// single trigger with no rollers child (docs/CODOL_ZOMBIES_STARTUP_20260915.md
// lists no packa_rollers entity on any of the three zm maps), so the rig is
// built off the trigger's own origin and angles and the roller rotation is
// dropped -- there is nothing to rotate.
//
// ONE T5 CALL IS UNAVAILABLE: worldgun useweaponhidetags( weapon ), which
// culls the attachment tags the world model should not draw.  MEASURED, it is
// not a registered builtin.  The world gun therefore draws with every tag
// visible.  That is a cosmetic difference on a model shown for four seconds,
// and it is NOT stubbed -- the call is simply absent and named here.
//
// The dual-wield branch (T5 :296) is dropped with it: it needs
// weapon_is_dual_wield and get_left_hand_weapon_model_name, neither of which
// this port's _zombiemode_weapons carries.
third_person_weapon_upgrade( current_weapon, upgrade_name, machine )
{
	self endon( "disconnect" );

	if ( !isDefined( machine ) )
		return;

	origin = machine.origin;
	angles = machine.angles;
	if ( !isDefined( angles ) )
		angles = ( 0, 0, 0 );

	forward = anglesToForward( angles );
	interact_pos = origin + ( forward * -25 );

	if ( isDefined( level._effect[ "packapunch_fx" ] ) )
		playFx( level._effect[ "packapunch_fx" ], origin + ( 0, 1, -34 ), forward );

	// The gun goes in.
	model = getWeaponModel( current_weapon );
	worldgun = undefined;
	if ( isDefined( model ) && model != "" )
	{
		worldgun = spawn( "script_model", interact_pos );
		worldgun.angles = self.angles;
		worldgun setModel( model );
		worldgun rotateto( angles + ( 0, 90, 0 ), 0.35, 0, 0 );
	}

	wait( 0.5 );

	if ( isDefined( worldgun ) )
		worldgun moveto( origin, 0.5, 0, 0 );

	self playSound( "zmb_perks_packa_upgrade" );

	wait( 0.35 );

	if ( isDefined( worldgun ) )
		worldgun delete();

	// T5 waits 3 s here; this port waits out whatever is left of
	// level.packapunch_timeout so the presentation and the hand-back finish
	// together however the machine is tuned.
	remaining = level.packapunch_timeout - 1.5;
	if ( remaining < 0.5 )
		remaining = 0.5;
	wait( remaining );

	self playSound( "zmb_perks_packa_ready" );

	// The upgraded gun comes out.
	upgrade_model = getWeaponModel( upgrade_name );
	if ( !isDefined( upgrade_model ) || upgrade_model == "" )
		return;

	worldgun = spawn( "script_model", origin );
	worldgun.angles = angles + ( 0, 90, 0 );
	worldgun setModel( upgrade_model );
	worldgun moveto( interact_pos, 0.5, 0, 0 );

	wait( 1 );

	worldgun delete();
}
