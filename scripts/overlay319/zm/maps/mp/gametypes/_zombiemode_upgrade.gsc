// Battery-era weapon upgrades. The native recipe keeps the gun's base,
// cosmetics, attachments and alternate mode, replacing only its ZM modifier.
#include maps\mp\gametypes\_zombiemode_utility;

init()
{
    precacheModel( "zombie_vending_packapunch" );
    precacheModel( "zombie_vending_packapunch_on" );
    precacheItem( "zombie_knuckle_crack" );
    precacheItem( "defaultknife_mp" );
    precacheModel( "tag_origin" );
    level._effect[ "zm_upgrade_glow" ] = loadFx( "env/electrical/fx_elec_glow_pack_punch" );
    level thread cleanup_on_end();
}

// Self is the player. The primary owning the selected alternate is the same
// upgrade transaction; switching modes cannot buy a second, separate level.
held_primary()
{
    current = self getCurrentWeapon();
    primaries = self getWeaponsListPrimaries();
    foreach ( weapon in primaries )
    {
        if ( weapon == current || weaponAltWeaponName( weapon ) == current )
            return weapon;
    }
    return undefined;
}

same_weapon( first, second )
{
    if ( !isDefined( first ) || !isDefined( second ) || first == "none" || second == "none" )
        return false;
    index = getWeaponIndexFromName( first );
    return index > 0 && index == getWeaponIndexFromName( second );
}

upgrade_tier( weapon )
{
    if ( !isDefined( weapon ) || weapon == "none" )
        return -1;
    if ( maps\mp\gametypes\_zombiemode_weapons::is_weapon_upgraded( weapon ) )
        return 1;
    tier = codol_getWeaponUpgradeLevel( weapon );
    if ( tier >= 0 )
        return tier;
    if ( isDefined( maps\mp\gametypes\_zombiemode_weapons::get_upgrade_name( weapon ) ) )
        return 0;
    return -1;
}

// Registration order includes selectable knives before many real guns. Use
// the other backpack gun first and exclude melee when walking extra primaries.
next_gun( upgrading )
{
    candidates = [];
    candidates[ 0 ] = self.secondaryWeapon;
    candidates[ 1 ] = self.primaryWeapon;
    foreach ( weapon in candidates )
    {
        if ( isDefined( weapon ) && weapon != "none" && self hasWeapon( weapon ) &&
             !same_weapon( weapon, upgrading ) && WeaponType( weapon ) != "melee" )
            return weapon;
    }
    foreach ( weapon in self getWeaponsListPrimaries() )
    {
        if ( !same_weapon( weapon, upgrading ) && weapon != "zombie_knuckle_crack" &&
             WeaponType( weapon ) != "melee" )
            return weapon;
    }
    return "defaultknife_mp";
}

cost()
{
    weapon = self held_primary();
    if ( !isDefined( weapon ) )
        return 0;
    tier = upgrade_tier( weapon );
    if ( tier < 0 || tier >= 3 || maps\mp\gametypes\_zombiemode_weapons::is_weapon_upgraded( weapon ) )
        return 0;
    return tier + 2;
}

// The three battery upgrades add 20% of the base damage per tier.
// Retail type43 records carry visuals; actor damage is applied in ZM's own
// callback so the native MP curve and the weapon's cosmetics stay intact.
scale_damage( damage, weapon )
{
    if ( !isDefined( weapon ) || weapon == "none" )
        return damage;
    tier = upgrade_tier( weapon );
    if ( tier <= 0 )
        return damage;
    return int( damage * ( 100 + tier * 20 ) / 100 );
}

// Factory's powered machine is usable only after all three map pads link.
// Other maps keep their existing power requirement.
is_unlocked()
{
    return getDvar( "mapname" ) != "zm_factory_sh" || is_true( level.zm_factory_all_linked );
}

update_hint( player )
{
    if ( !is_true( self.zm_upgrade_powered ) )
    {
        self setHintString( &"ZOMBIE_NEED_POWER" );
        return;
    }
    if ( !is_unlocked() )
    {
        self setHintString( &"ZOMBIE_INACTIVE_TPAD" );
        return;
    }
    if ( is_true( self.zm_upgrade_busy ) )
    {
        cycle = self.zm_upgrade_cycle;
        if ( isDefined( cycle ) && is_true( cycle.ready ) )
            self setHintString( &"ZOMBIE_GET_UPGRADED" );
        else
            self setHintString( "" );
        return;
    }
    cost = 2;
    if ( isDefined( player ) )
        cost = player cost();
    if ( self.zm_upgrade_hint_cost == cost )
        return;
    self.zm_upgrade_hint_cost = cost;
    if ( cost > 0 )
        self setHintString( &"ZOMBIE_PERK_PACKAPUNCH", cost, &"ZOMBIE_PERK_PACKAPUNCH_EXP" );
    else
        self setHintString( "" );
}

refresh_hint()
{
    level endon( "end_game" );
    for ( ;; )
    {
        if ( !is_true( self.zm_upgrade_busy ) )
        {
            foreach ( player in level.players )
            {
                if ( !is_player_valid( player ) )
                    continue;
                /* codol_getUseTarget() is undefined when the player looks at nothing, and
                 * comparing undefined with an entity throws on every poll. */
                target = player codol_getUseTarget();
                if ( isDefined( target ) && target == self )
                {
                    self update_hint( player );
                    break;
                }
            }
        }
        wait 0.25;
    }
}

vending()
{
    self setCursorHint( "HINT_NOICON" );
    self useTriggerRequireLookAt();
    self setHintString( &"ZOMBIE_NEED_POWER" );
    self.zm_upgrade_powered = false;
    self.zm_upgrade_busy = false;
    self.zm_upgrade_hint_cost = -1;
    self.zm_upgrade_model = getEnt( self.target, "targetname" );
    flag_wait( "power_on" );
    self power_on();
    self thread refresh_hint();
    for ( ;; )
    {
        self waittill( "trigger", player );
        if ( !isDefined( player ) || !isPlayer( player ) || !player useButtonPressed() )
            continue;
        if ( is_true( self.zm_upgrade_busy ) )
        {
            self try_collect( player );
            continue;
        }
        if ( !self try_upgrade( player ) )
        {
            self play_sound_on_ent( "perk_deny" );
            wait 0.2;
        }
    }
}

power_on()
{
    if ( is_true( self.zm_upgrade_powered ) )
        return;
    self.zm_upgrade_powered = true;
    self update_hint();
    if ( !isDefined( self.zm_upgrade_model ) )
        return;
    model = self.zm_upgrade_model;
    model setModel( "zombie_vending_packapunch_on" );
    self thread powered_glow();
}

// The original glow contains three one-shot emitters (1.5/2/3 seconds).
// Refresh the four model tags while powered; one controller owns all pulses.
powered_glow()
{
    level endon( "end_game" );
    self endon( "zm_upgrade_glow_stop" );
    model = self.zm_upgrade_model;
    tags = strTok( "tag_on_glow_left,tag_on_glow_left1,tag_on_glow_right,tag_on_glow_right1", "," );
    for ( ;; )
    {
        foreach ( tag in tags )
            playFxOnTag( level._effect[ "zm_upgrade_glow" ], model, tag );
        wait 1.5;
    }
}

capture_ammo( weapon )
{
    ammo = spawnStruct();
    ammo.clip = self getWeaponAmmoClip( weapon );
    ammo.left = self getWeaponAmmoClip( weapon, "left" );
    ammo.stock = self getWeaponAmmoStock( weapon );
    return ammo;
}

restore_ammo( weapon, ammo )
{
    self setWeaponAmmoClip( weapon, ammo.clip );
    self setWeaponAmmoClip( weapon, ammo.left, "left" );
    self setWeaponAmmoStock( weapon, ammo.stock );
}

// No waits between validation, recipe admission and energy debit. The
// admitted gun is held by the machine until its owner explicitly collects it.
try_upgrade( player )
{
    if ( !is_true( self.zm_upgrade_powered ) || !is_unlocked() || is_true( self.zm_upgrade_busy ) ||
         !is_player_valid( player ) || isDefined( player.zm_upgrade_machine ) ||
         is_true( player.is_drinking ) || player in_revive_trigger() )
        return false;
    current = player held_primary();
    if ( !isDefined( current ) )
        return false;
    cost = player cost();
    if ( cost <= 0 )
        return false;
    energy = cost * maps\mp\gametypes\_zombiemode_rules::battery_energy_unit();
    if ( !isDefined( player.zombieenergy ) || player.zombieenergy < energy )
        return false;
    upgrade = maps\mp\gametypes\_zombiemode_weapons::get_upgrade_name( current );
    if ( !isDefined( upgrade ) )
        upgrade = codol_getWeaponUpgradeName( current );
    if ( !isDefined( upgrade ) || !codol_isWeaponPublished( upgrade ) )
        return false;
    alternate = weaponAltWeaponName( current );
    in_alternate = alternate != "none" && player getCurrentWeapon() == alternate;
    ammo = player capture_ammo( current );
    alt_ammo = undefined;
    if ( alternate != "none" )
        alt_ammo = player capture_ammo( alternate );
    protected_ammo = player maps\mp\gametypes\_zombiemode_weapons::capture_box_ammo();
    player takeWeapon( current );
    player giveWeapon( upgrade );
    if ( !player hasWeapon( upgrade ) )
    {
        player giveWeapon( current );
        player restore_ammo( current, ammo );
        if ( alternate != "none" )
            player restore_ammo( alternate, alt_ammo );
        player switchToWeapon( current );
        player maps\mp\gametypes\_zombiemode_weapons::restore_box_ammo( protected_ammo );
        return false;
    }
    player restore_ammo( upgrade, ammo );
    from_box = player maps\mp\gametypes\_zombiemode_weapons::is_box_ammo_restricted( current );
    player maps\mp\gametypes\_zombiemode_weapons::set_box_ammo_source( upgrade, from_box );
    player maps\mp\gametypes\_zombiemode_box_return::move_weapon( current, upgrade );
    upgraded_alt = weaponAltWeaponName( upgrade );
    if ( alternate != "none" && upgraded_alt != "none" )
        player restore_ammo( upgraded_alt, alt_ammo );
    player maps\mp\gametypes\_zombiemode_weapons::restore_box_ammo( protected_ammo );
    player.zombieenergy -= energy;
    if ( same_weapon( player.primaryWeapon, current ) )
        player.primaryWeapon = upgrade;
    if ( same_weapon( player.secondaryWeapon, current ) )
        player.secondaryWeapon = upgrade;
    self.zm_upgrade_busy = true;
    self.zm_upgrade_hint_cost = -1;
    self update_hint();
    selected = upgrade;
    if ( in_alternate && upgraded_alt != "none" )
        selected = upgraded_alt;
    player play_sound_on_ent( "purchase" );
    self thread finish_cycle( player, current, upgrade, selected );
    return true;
}

// Mechanical Laboratory reference, 04:36-04:42: feed the gun into the
// chamber, crack knuckles for about 2.2 seconds, then offer the completed gun
// after a four-second machine cycle. Only a fresh owner use can return it.
finish_cycle( player, current, upgrade, selected )
{
    level endon( "end_game" );
    self endon( "zm_upgrade_cycle_stop" );
    cycle = spawnStruct();
    cycle.player = player;
    cycle.weapon = upgrade;
    cycle.selected = selected;
    cycle.knuckles = true;
    cycle.controls = true;
    cycle.started = getTime();
    self.zm_upgrade_cycle = cycle;
    player.zm_upgrade_machine = self;
    cycle.ammo = player capture_ammo( upgrade );
    alternate = weaponAltWeaponName( upgrade );
    if ( alternate != "none" )
        cycle.alt_ammo = player capture_ammo( alternate );
    cycle.from_box = player maps\mp\gametypes\_zombiemode_weapons::is_box_ammo_restricted( upgrade );
    if ( isDefined( player.zm_box_returns ) && isDefined( player.zm_box_returns[ upgrade ] ) )
    {
        cycle.box_return = player.zm_box_returns[ upgrade ];
        player.zm_box_returns[ upgrade ] = undefined;
    }
    cycle.primary_slot = same_weapon( player.primaryWeapon, upgrade );
    cycle.secondary_slot = same_weapon( player.secondaryWeapon, upgrade );
    cycle.next_weapon = player next_gun( upgrade );
    cycle.placeholder = "defaultknife_mp";
    cycle.had_placeholder = player hasWeapon( cycle.placeholder );
    // Keep the actual gun out of the selectable inventory while it is in the
    // machine. Other carried guns remain freely usable after the hand animation.
    player takeWeapon( upgrade );
    player giveWeapon( cycle.placeholder );
    if ( cycle.primary_slot )
        player.primaryWeapon = cycle.placeholder;
    if ( cycle.secondary_slot )
        player.secondaryWeapon = cycle.placeholder;
    player maps\mp\gametypes\_zombiemode_weapons::set_box_ammo_source( upgrade, false );
    player thread watch_backpack_reset( cycle );

    player.is_drinking = true;
    player allowAds( false );
    player maps\mp\gametypes\_zombiemode_movement::allow_sprint( false );
    player disableOffhandWeapons();
    player giveWeapon( "zombie_knuckle_crack" );
    player switchToWeapon( "zombie_knuckle_crack" );
    cycle.pending_weapon = "zombie_knuckle_crack";

    model = self.zm_upgrade_model;
    if ( isDefined( model ) )
    {
        // The trigger's origin/yaw differ from the authored machine. Its
        // make tag is the chamber, and local -Y faces out of the opening.
        cycle.chamber = model getTagOrigin( "tag_make_fx" );
        cycle.mouth = cycle.chamber + anglesToRight( model.angles ) * 24;
        cycle.worldgun = spawn( "script_model", cycle.mouth );
        cycle.worldgun.angles = model.angles + ( 0, 180, 0 );
        cycle.worldgun codol_setWorldWeapon( current );
        cycle.worldgun moveTo( cycle.chamber, 0.5 );
        playFxOnTag( level._effect[ "packapunch_fx" ], model, "tag_make_fx" );
    }

    for ( ;; )
    {
        if ( !is_player_valid( player ) || is_true( cycle.cancelled ) || player hasWeapon( upgrade ) ||
             ( cycle.primary_slot && !same_weapon( player.primaryWeapon, cycle.placeholder ) ) ||
             ( cycle.secondary_slot && !same_weapon( player.secondaryWeapon, cycle.placeholder ) ) )
        {
            self end_cycle();
            return;
        }
        elapsed = getTime() - cycle.started;
        // switchToWeapon is a reliable client request, not an immediate
        // state change. Locking in its send frame prevents the switch itself.
        if ( isDefined( cycle.pending_weapon ) && player getCurrentWeapon() == cycle.pending_weapon )
        {
            player disableWeaponSwitch();
            cycle.pending_weapon = undefined;
        }
        if ( elapsed >= 2200 && cycle.knuckles )
        {
            cycle.knuckles = false;
            cycle.pending_weapon = undefined;
            player release_controls( cycle );
            // Use the remaining gun while the machine finishes, as in the
            // reference. Keep the committed upgrade out of the player's hands.
            if ( player hasWeapon( cycle.next_weapon ) )
                player switchToWeapon( cycle.next_weapon );
        }
        if ( elapsed >= 3700 && !is_true( cycle.returning ) )
        {
            cycle.returning = true;
            if ( isDefined( cycle.worldgun ) )
            {
                cycle.worldgun codol_setWorldWeapon( upgrade );
                cycle.worldgun moveTo( cycle.mouth, 0.5 );
            }
        }
        if ( elapsed >= 4200 && !is_true( cycle.ready ) )
        {
            cycle.ready = true;
            cycle.use_released = !player useButtonPressed();
            self update_hint();
        }
        if ( is_true( cycle.ready ) && !player useButtonPressed() )
            cycle.use_released = true;
        wait 0.05;
    }
}

watch_backpack_reset( cycle )
{
    cycle endon( "end" );
    self endon( "disconnect" );
    self waittill( "zm_box_return_reset" );
    cycle.cancelled = true;
}

try_collect( player )
{
    cycle = self.zm_upgrade_cycle;
    if ( !isDefined( cycle ) || !is_true( cycle.ready ) || cycle.player != player ||
         !is_true( cycle.use_released ) || is_true( cycle.cancelled ) ||
         !is_player_valid( player ) || is_true( player.is_drinking ) || player in_revive_trigger() ||
         player hasWeapon( cycle.weapon ) ||
         ( cycle.primary_slot && !same_weapon( player.primaryWeapon, cycle.placeholder ) ) ||
         ( cycle.secondary_slot && !same_weapon( player.secondaryWeapon, cycle.placeholder ) ) ||
         !player useButtonPressed() )
        return false;
    target = player codol_getUseTarget();
    if ( !isDefined( target ) || target != self )
        return false;
    // Preserve ammunition spent on the other guns while this one was pending.
    live_ammo = player maps\mp\gametypes\_zombiemode_box_return::capture_inventory_ammo( cycle.weapon );
    player giveWeapon( cycle.weapon );
    if ( !player hasWeapon( cycle.weapon ) )
    {
        player maps\mp\gametypes\_zombiemode_weapons::restore_box_ammo( live_ammo );
        return false;
    }
    player restore_ammo( cycle.weapon, cycle.ammo );
    alternate = weaponAltWeaponName( cycle.weapon );
    if ( alternate != "none" && isDefined( cycle.alt_ammo ) )
        player restore_ammo( alternate, cycle.alt_ammo );
    player maps\mp\gametypes\_zombiemode_weapons::restore_box_ammo( live_ammo );
    player maps\mp\gametypes\_zombiemode_weapons::set_box_ammo_source( cycle.weapon, cycle.from_box );
    if ( !cycle.had_placeholder )
        player takeWeapon( cycle.placeholder );
    if ( cycle.primary_slot )
        player.primaryWeapon = cycle.weapon;
    if ( cycle.secondary_slot )
        player.secondaryWeapon = cycle.weapon;
    if ( isDefined( cycle.box_return ) )
    {
        player.zm_box_returns[ cycle.weapon ] = cycle.box_return;
        player notify( "zm_box_return_watch_restart" );
        player thread maps\mp\gametypes\_zombiemode_box_return::watch();
    }
    selected = cycle.selected;
    self notify( "zm_upgrade_cycle_stop" );
    self end_cycle();
    player switchToWeapon( selected );
    self update_hint();
    return true;
}

release_controls( cycle )
{
    if ( !is_true( cycle.controls ) )
        return;
    cycle.controls = false;
    self takeWeapon( "zombie_knuckle_crack" );
    self enableWeaponSwitch();
    self.is_drinking = false;
    if ( !is_player_valid( self ) )
        return;
    self allowAds( true );
    self maps\mp\gametypes\_zombiemode_movement::allow_sprint( true );
    self enableOffhandWeapons();
}

end_cycle()
{
    cycle = self.zm_upgrade_cycle;
    self.zm_upgrade_cycle = undefined;
    self.zm_upgrade_busy = false;
    self update_hint();
    if ( !isDefined( cycle ) )
        return;
    cycle notify( "end" );
    if ( isDefined( cycle.worldgun ) )
        cycle.worldgun delete();
    model = self.zm_upgrade_model;
    if ( isDefined( model ) )
        stopFxOnTag( level._effect[ "packapunch_fx" ], model, "tag_make_fx" );
    player = cycle.player;
    if ( !isDefined( player ) )
        return;
    if ( isDefined( player.zm_upgrade_machine ) && player.zm_upgrade_machine == self )
        player.zm_upgrade_machine = undefined;
    // Last stand owns its own ADS/sprint/offhand locks. Do not undo those
    // when the presentation was interrupted by a down.
    player release_controls( cycle );
}

cleanup_on_end()
{
    level waittill( "end_game" );
    machines = getEntArray( "zombie_vending_upgrade", "targetname" );
    foreach ( machine in machines )
        machine stop_effects();
}

stop_effects()
{
    self notify( "zm_upgrade_glow_stop" );
    self notify( "zm_upgrade_cycle_stop" );
    self end_cycle();
    model = self.zm_upgrade_model;
    if ( !isDefined( model ) || !is_true( self.zm_upgrade_powered ) )
        return;
    tags = strTok( "tag_on_glow_left,tag_on_glow_left1,tag_on_glow_right,tag_on_glow_right1", "," );
    foreach ( tag in tags )
        stopFxOnTag( level._effect[ "zm_upgrade_glow" ], model, tag );
    stopFxOnTag( level._effect[ "packapunch_fx" ], model, "tag_make_fx" );
}
