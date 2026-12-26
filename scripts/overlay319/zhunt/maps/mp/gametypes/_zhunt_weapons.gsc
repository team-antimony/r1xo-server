// SPDX-License-Identifier: AGPL-3.0-or-later
// The four retail PVE weapon families. Described mechanics/durations come from
// SF_WEAPON_BIA_*; unspecified rates are explicit reconstruction dvars below.
// The native loader applies pveWeaponReplacement type43 fields, preserving the
// original weapon identity and attachments in inventory and campaign saves.
init()
{
    setting( "charge_bow", 0.04 );
    setting( "charge_drone", 0.025 );
    setting( "charge_core", 0.004 );
    setting( "charge_blade", 0.06 );
    setting( "charge_blade_kill", 0.12 );
    setting( "core_duration", 15 );
    setting( "core_hit_heal", 5 );
    // Retail power definitions already change MG4's 150ms cycle to 50ms;
    // do not multiply that a second time in script.
    setting( "blade_health", 100 );
    setting( "blade_heal", 5 );
    setting( "blade_kill_heal", 15 );
    setting( "blade_move", 1.2 );
    setting( "blade_range", 192 );
    setting( "blade_wave_range", 384 );
    setting( "bow_heal", 10 );
    setting( "ark_heal", 2 );
    setting( "bastion_damage", 0.5 );
    setting( "cannon_chance", 0.1 );
    setting( "drone_interval", 0.4 );
    setting( "detonate_radius", 150 );
    setting( "detonate_heal", 10 );
    precacheItem( "mg4sspower_mp" );
    precacheItem( "mg4ssaltfirepower_mp" );
    precacheItem( "katanasspower_mp" );
    precacheItem( "zhunt_aa12ssspecial_mp" );
    precacheItem( "aa12ss_dronegun" );
    precacheItem( "zhunt_detonate_mp" );
    precacheModel( "tag_origin" );
    precacheShader( "kill_feedback" );
    precacheShader( "hud_medals_headshot" );
    level.zhunt_weapon_drone_fx = loadFx( "weapon/aa12ss/fx_aa12ss_drone01" );
    level.zhunt_weapon_drone_beam = "gfx_tracer_laser_godray";
    precacheShader( level.zhunt_weapon_drone_beam );
    level.zhunt_weapon_drone_fire_fx = loadFx( "weapon/aa12ss/fx_aa12ss_drone03" );
    level.zhunt_weapon_detonate_fx = loadFx( "weapon/mag43/fx_mag43_detonate01" );
    if ( maps\mp\gametypes\_zhunt_ch1_melee::chapterMap() )
        level.zhunt_blade_wave_fx = loadFx( "weapon/katanass/fx_twinkatanass_ballistic01" );
}

setting( name, value )
{
    key = "scr_zhunt_weapon_" + name;
    if ( getDvar( key ) == "" ) setDvar( key, value );
}

value( name ) { return getDvarFloat( "scr_zhunt_weapon_" + name ); }
modeWeapon( weapon ) { return weapon; }

family( weapon )
{
    if ( !isDefined( weapon ) || weapon == "" || weapon == "none" ) return "";
    base = codol_getWeaponBaseName( weapon );
    if ( base == "bowss_mp" ) return "bow";
    if ( base == "aa12ss_mp" ) return "drone";
    if ( base == "mg4ss_mp" || base == "mg4ssaltfire_mp" || base == "mg4sspower_mp" || base == "mg4ssaltfirepower_mp" ) return "core";
    if ( base == "katanass_mp" || base == "katanasspower_mp" ) return "blade";
    return "";
}

ensureState()
{
    if ( isDefined( self.zhunt_weapon ) ) return;
    self.zhunt_weapon = spawnStruct();
    self.zhunt_weapon.charge = [];
    self.zhunt_weapon.charge["bow"] = 0;
    self.zhunt_weapon.charge["drone"] = 0;
    self.zhunt_weapon.charge["beta"] = 0;
    self.zhunt_weapon.active = "";
    self.zhunt_weapon.family = "";
    self.zhunt_weapon.proc_depth = 0;
    self.zhunt_weapon.cannon = false;
    self.zhunt_weapon.drone_target = undefined;
    self.zhunt_weapon.bastion = false;
    self.zhunt_weapon.running = false;
    self.zhunt_weapon.hp_bonus = 0;
    self.zhunt_weapon.set_pieces = 0;
    self.zhunt_weapon.ammo_remainder = [];
}

chargeKey( kind )
{
    if ( kind == "core" || kind == "blade" ) return "beta";
    return kind;
}

playerSpawned()
{
    self ensureState();
    self inventoryChanged();
    self.maxhealth = self maps\mp\gametypes\_zhunt_player::healthForRank();
    self.health = self.maxhealth;
}

// Retail mp/cocharitemstatstable.csv row 30: cha_polaris (Zoe, item ID 24688)
// grants modSideRollingZhunt ("Loki Mobility Device") in zhunt.
hasLokiMobility()
{
    if ( self.isbot || self.sessionteam != "allies" ) return false;
    character = self getPlayerData( "currentCharacterIndex" );
    if ( !isDefined( character ) || character < 0 || character >= 12 ) return false;
    return self getPlayerData( "characterClasses", character, "slots", 0 ) == 24688;
}

inventoryChanged()
{
    self ensureState();
    old = self.maxhealth;
    self.zhunt_weapon.hp_bonus = 0;
    arkRoll = self hasLokiMobility();
    foreach ( weapon in self getWeaponsListAll() )
    {
        if ( family( weapon ) == "blade" ) self.zhunt_weapon.hp_bonus = int( value( "blade_health" ) );
        if ( family( weapon ) == "drone" && self.sessionteam == "allies" ) arkRoll = true;
    }
    if ( arkRoll ) self setAbilityModifier( "modSideRollingZhunt" );
    else self unsetAbilityModifier( "modSideRollingZhunt" );
    // Original 6D40C3 reads this carry passive to draw the HP-up icon.
    if ( !self.isbot ) self setClientDvar( "katanass_buffed", self.zhunt_weapon.hp_bonus > 0 );
    self updatePistolClipScale();
    self refreshSet();
    self.maxhealth = self maps\mp\gametypes\_zhunt_player::healthForRank();
    if ( self.sessionstate == "playing" && isAlive( self ) )
        self.health = int( max( 1, min( self.maxhealth, self.health + self.maxhealth - old ) ) );
    if ( self.zhunt_weapon.running ) return;
    self.zhunt_weapon.running = true;
    self notifyOnPlayerCommand( "zhunt_weapon_x", "+targetmap" );
    self notifyOnPlayerCommand( "zhunt_weapon_ads", "+speed_throw" );
    self notifyOnPlayerCommand( "zhunt_weapon_ads", "+toggleads_throw" );
    self notifyOnPlayerCommand( "zhunt_weapon_ads", "toggleads" );
    self thread inputX();
    self thread inputADS();
    self thread watchShockCannon();
    if ( isDefined( level.zhunt_blade_wave_fx ) ) self thread watchBladeSwing();
    self thread watchRoll();
    self thread monitor();
}

// Original mp/pveset.csv pve1. Count equipped pieces once, including both
// forms of the same gun and the packed nine-entry character item list.
refreshSet()
{
    pieces = [];
    foreach ( weapon in self getWeaponsListAll() )
    {
        base = codol_getWeaponBaseName( weapon );
        kind = family( weapon );
        if ( kind == "core" ) pieces["mg4ss"] = true;
        if ( kind == "blade" ) pieces["katanass"] = true;
        if ( base == "deserteaglespecial_mp" ) pieces["deserteaglespecial"] = true;
    }
    if ( !self.isbot )
    {
        character = self getPlayerData( "currentCharacterIndex" );
        for ( slot = 1; slot < 9; slot++ )
        {
            item = self getPlayerData( "characterClasses", character, "slots", slot );
            if ( item == 27245 ) pieces["eye_mr18zhloot"] = true;
            if ( item == 26753 ) pieces["ves_mr18hardshell"] = true;
        }
    }
    self.zhunt_weapon.set_pieces = pieces.size;
    if ( !self.isbot )
    {
        activated = "";
        if ( pieces.size >= 2 ) activated = "pve1|" + ( pieces.size - 1 );
        self setClientDvar( "pve_set_activated_info", activated );
    }
}

pistolClipScale()
{
    payer = self common_scripts\_pve_companion::walletOwner();
    if ( !isDefined( payer ) || !isDefined( payer.zhunt ) ) return 1;
    return 1 + float( tableLookup( "mp/zhunt_weapon_upgrade.csv", 0, payer.zhunt.rank, 2 ) );
}

// The server also needs the tier while the pistol is holstered. The retail
// prediction flag affects every weapon, so enable it only while holding this one.
updatePistolClipScale()
{
    self setAbilityModifierValue( "modClipSizeMultiplier", self pistolClipScale() );
}

setAmmoTick()
{
    if ( self.zhunt_weapon.set_pieces < 3 ) return;
    weapon = self getCurrentWeapon();
    if ( !isDefined( weapon ) || weapon == "none" || isWeaponClipOnly( weapon ) ) return;
    clip = weaponClipSize( weapon );
    if ( clip <= 0 ) return;
    if ( codol_getWeaponBaseName( weapon ) == "deserteaglespecial_mp" )
        clip = int( clip * ( self pistolClipScale() ) );
    if ( !isDefined( self.zhunt_weapon.ammo_remainder[weapon] ) ) self.zhunt_weapon.ammo_remainder[weapon] = 0;
    accrued = self.zhunt_weapon.ammo_remainder[weapon] + clip * 4;
    amount = int( accrued / 100 );
    self.zhunt_weapon.ammo_remainder[weapon] = accrued - amount * 100;
    if ( amount <= 0 ) return;
    stock = self getWeaponAmmoStock( weapon );
    self setWeaponAmmoStock( weapon, stock + amount );
    if ( self getWeaponAmmoStock( weapon ) < stock + amount ) self.zhunt_weapon.ammo_remainder[weapon] = 0;
}

healthBonus()
{
    if ( !isDefined( self.zhunt_weapon ) ) return 0;
    return self.zhunt_weapon.hp_bonus;
}

playerStopped( reason )
{
    if ( reason == "death" || reason == "disconnect" || reason == "travel" || reason == "stage_complete" )
        self maps\mp\gametypes\_zhunt_combat_hud::clearKillCount();
    if ( !isDefined( self.zhunt_weapon ) ) return;
    self stopActive( reason != "death" );
    self clearHeldModifiers();
    self unsetAbilityModifier( "modSideRollingZhunt" );
    if ( isDefined( self.zhunt_weapon.pistol_held ) && self.zhunt_weapon.pistol_held )
        self unsetAbilityModifier( "modClipSizeMultiplier" );
    self.zhunt_weapon.pistol_held = false;
    if ( reason == "death" )
        self.zhunt_weapon.cannon = false;
    self.zhunt_weapon.drone_target = undefined;
    self.zhunt_weapon.bastion = false;
    self setMoveSpeedScale( 1 );
    self.zhunt_weapon.running = false;
    self.zhunt_weapon.family = "";
    self.zhunt_weapon.displaced_weapon = undefined;
    self notify( "zhunt_weapon_stop" );
    if ( isDefined( self.zhunt_kill_marker ) )
    {
        self.zhunt_kill_marker destroy();
        self.zhunt_kill_marker = undefined;
    }
    if ( isDefined( self.zhunt_headshot_badge ) )
    {
        self.zhunt_headshot_badge destroy();
        self.zhunt_headshot_badge = undefined;
    }
    self codol_publishZhuntWeaponEnergy( 0 );
}

saveState()
{
    self ensureState();
    state = spawnStruct();
    state.bow = self.zhunt_weapon.charge["bow"];
    state.drone = self.zhunt_weapon.charge["drone"];
    state.beta = self.zhunt_weapon.charge["beta"];
    state.cannon = self.zhunt_weapon.cannon;
    return state;
}

restoreState( state )
{
    self ensureState();
    if ( !isDefined( state ) ) return;
    self.zhunt_weapon.charge["bow"] = max( 0, min( 1, state.bow ) );
    self.zhunt_weapon.charge["drone"] = max( 0, min( 1, state.drone ) );
    self.zhunt_weapon.charge["beta"] = max( 0, min( 1, state.beta ) );
    self.zhunt_weapon.cannon = isDefined( state.cannon ) && state.cannon;
}

duplicableWeapon( weapon )
{
    if ( isDefined( self.zhunt_weapon ) && isDefined( self.zhunt_weapon.saved_weapon ) &&
         ( weapon == "mg4sspower_mp" || weapon == "mg4ssaltfirepower_mp" || weapon == "katanasspower_mp" ) )
        return self.zhunt_weapon.saved_weapon;
    return weapon;
}

inputX()
{
    self endon( "disconnect" ); self endon( "zhunt_weapon_stop" );
    for ( ;; ) { self waittill( "zhunt_weapon_x" ); self activate(); }
}

inputADS()
{
    self endon( "disconnect" ); self endon( "zhunt_weapon_stop" );
    for ( ;; ) { self waittill( "zhunt_weapon_ads" ); self secondary(); }
}

watchBladeSwing()
{
    self endon( "disconnect" );
    self endon( "zhunt_weapon_stop" );
    for ( ;; )
    {
        self waittill( "zhunt_blade_swing", weapon, damage, direct, origin, forward );
        if ( !self usable() || self.zhunt_weapon.active != "blade" || level.zhunt_stage_finished ) continue;
        playSoundAtPosition( "wpn_katanass_elec_swing_npc", self.origin );
        level thread bladeWaveFx( self, origin, forward );

        // The existing chapter sweep owns damage. The moving crescent is visual only.
        if ( !isDefined( level.zhunt_enemies ) ) continue;
        range = value( "blade_range" );
        foreach ( actor in level.zhunt_enemies )
        {
            if ( !isDefined( actor ) || actor.health <= 0 || actor getEntityNumber() == direct ) continue;
            point = actor.origin + (0,0,32);
            delta = point - origin;
            if ( distanceSquared( point, origin ) > range * range ||
                 vectorDot( vectorNormalize( delta ), forward ) < 0.5 ) continue;
            // Other infected do not shield the sweep; world collision does.
            trace = bulletTrace( origin, point, false, self );
            if ( trace["fraction"] < 1 ) continue;
            actor doDamage( damage, point, self, self, false, "MOD_MELEE", 0, weapon );
        }
    }
}

// Keep the launch direction fixed. The level owns the short-lived FX carrier
// so cancellation or a disconnect can still retire it and its tagged effect.
bladeWaveFx( owner, origin, forward )
{
    range = value( "blade_wave_range" );
    if ( range <= 0 ) return;
    angles = vectorToAngles( forward );
    up = anglesToUp( angles );
    trace = bulletTrace( origin, origin + forward * range, false, owner );
    reach = range * trace["fraction"];
    if ( reach <= 0 ) return;

    // The four ballistic sprites lie in local XZ. Their bright edge runs
    // along -Z near (-20, 10, -90). Aim that edge downrange, banking the
    // right tip slightly higher, and keep the plane below the viewer.
    fxAngles = combineAngles( angles, ( -10, -90, 90 ) );
    offset = anglesToForward( fxAngles ) * 20 + anglesToRight( fxAngles ) * 10 - forward * 90 - up * 14;
    start = origin + forward * min( 48, reach * 0.5 );
    wave = spawn( "script_model", start + offset );
    wave setModel( "tag_origin" );
    wave.angles = fxAngles;
    playFxOnTag( level.zhunt_blade_wave_fx, wave, "tag_origin" );
    // Reach the trace one script tick before teardown so the last pose
    // can be seen even when the mover updates after the script.
    wave moveTo( trace["position"] + offset, 0.15, 0.1, 0 );
    for ( step = 0; step < 4; step++ )
    {
        wait( 0.05 );
        if ( !isDefined( owner ) || !owner usable() || !isDefined( owner.zhunt_weapon ) ||
             owner.zhunt_weapon.active != "blade" || level.zhunt_stage_finished ) break;
    }
    killFxOnTag( level.zhunt_blade_wave_fx, wave, "tag_origin" );
    // Let the kill event reach clients before freeing the looping FX carrier.
    wait( 0.2 );
    wave delete();
}

usable()
{
    return isAlive( self ) && !self.laststand && !level.gameEnded && !level.zhunt_travelling &&
        !level.zhunt_cinematic && !level.zhunt_result_controls_locked;
}

activate()
{
    self ensureState();
    if ( !self usable() ) return false;
    kind = family( self getCurrentWeapon() );
    if ( kind == "" ) return false;
    if ( self.zhunt_weapon.active != "" )
    {
        if ( kind == "core" || kind == "blade" ) self stopActive( true );
        return false;
    }
    key = chargeKey( kind );
    minimum = 1;
    if ( key == "beta" ) minimum = 1.0 / 6;
    if ( self.zhunt_weapon.charge[key] < minimum ) return false;
    self.zhunt_weapon.active = kind;
    duration = value( "core_duration" );
    if ( kind == "bow" ) duration = 10;
    if ( kind == "drone" ) duration = 20;
    self.zhunt_weapon.active_start = getTime();
    self.zhunt_weapon.active_full_duration = int( duration * 1000 );
    self.zhunt_weapon.active_end = getTime() + int( duration * 1000 * self.zhunt_weapon.charge[key] );
    if ( kind == "bow" )
    {
        self setAbilityModifierValue( "modBowFury", 1 );
        self setAbilityModifier( "modRateOfFire" );
        self setAbilityModifierValue( "modRateOfFire", 1.5 );
    }
    if ( kind == "drone" )
    {
        self setAbilityModifier( "modDroneFire" );
        self setAbilityModifierValue( "modDroneFire", 2 );
        self thread drones();
    }
    if ( kind == "core" || kind == "blade" )
    {
        self setAbilityModifierValue( "modGUEnhanced", 1 );
        self.zhunt_weapon.saved_weapon = self getCurrentWeapon();
        if ( kind == "core" )
        {
            // A mounted Gaia is an alternate of the composed primary. Save
            // that owner so giveWeapon restores the complete pair and parts.
            primary = self getCurrentPrimaryWeapon();
            if ( family( primary ) == "core" ) self.zhunt_weapon.saved_weapon = primary;
        }
        self.zhunt_weapon.saved_clip = self getWeaponAmmoClip( self.zhunt_weapon.saved_weapon );
        self.zhunt_weapon.saved_stock = self getWeaponAmmoStock( self.zhunt_weapon.saved_weapon );
        powered = "mg4sspower_mp";
        if ( codol_getWeaponBaseName( self getCurrentWeapon() ) == "mg4ssaltfire_mp" )
            powered = "mg4ssaltfirepower_mp";
        if ( kind == "blade" ) powered = "katanasspower_mp";
        self giveWeapon( powered );
        // Power Gaia and blades are native unlimited weapons. Their availability
        // markers are not the base gun's shared raw ammo pool; preserve it above.
        self switchToWeapon( powered );
        // Commit this in-hand blade transform through the immediate native
        // selector; the ordinary switch did not select power in the VM probe.
        if ( kind == "blade" ) self setSpawnWeapon( powered );
        self.zhunt_weapon.powered_weapon = powered;
        // switchToWeapon completes on later movement frames. Keep the base
        // until the power variant is current, so that interval is not an
        // accidental switch to "none" that cancels beta and loses its charge.
        if ( kind == "core" )
        {
            self setAbilityModifier( "modBulletPenetration" );
            self setAbilityModifierValue( "modBulletPenetration", 10 );
        }
        else
        {
            self setAbilityModifier( "modMeleeRange" );
            self setAbilityModifierValue( "modMeleeRange", value( "blade_range" ) );
            self setMoveSpeedScale( value( "blade_move" ) );
        }
    }
    return true;
}

stopActive( preserve )
{
    kind = self.zhunt_weapon.active;
    if ( kind == "" ) return;
    self.zhunt_weapon.active = "";
    self notify( "zhunt_weapon_active_stop" );
    if ( kind == "drone" && isDefined( self.zhunt_weapon.drone_carriers ) )
    {
        level thread removeDrones( self.zhunt_weapon.drone_carriers );
        self.zhunt_weapon.drone_carriers = undefined;
    }
    if ( isDefined( self.zhunt_weapon.saved_weapon ) )
    {
        current = self getCurrentWeapon();
        clip = self getWeaponAmmoClip( self.zhunt_weapon.powered_weapon );
        stock = self getWeaponAmmoStock( self.zhunt_weapon.powered_weapon );
        if ( kind == "core" )
        {
            clip = self.zhunt_weapon.saved_clip;
            stock = self.zhunt_weapon.saved_stock;
        }
        self giveWeapon( self.zhunt_weapon.saved_weapon );
        if ( kind != "blade" )
        {
            self setWeaponAmmoClip( self.zhunt_weapon.saved_weapon, clip );
            self setWeaponAmmoStock( self.zhunt_weapon.saved_weapon, stock );
        }
        if ( family( current ) == kind )
        {
            restored = self.zhunt_weapon.saved_weapon;
            base = codol_getWeaponBaseName( current );
            if ( kind == "core" && ( base == "mg4ssaltfire_mp" || base == "mg4ssaltfirepower_mp" ) &&
                 codol_getWeaponBaseName( restored ) == "mg4ss_mp" )
            {
                alternate = weaponAltWeaponName( restored );
                if ( isDefined( alternate ) && alternate != "" && alternate != "none" ) restored = alternate;
            }
            self switchToWeapon( restored );
            // takeWeapon clears the selected weapon immediately. Commit the
            // restored form before retiring the powered form's inventory.
            self setSpawnWeapon( restored );
        }
        self takeWeapon( self.zhunt_weapon.powered_weapon );
        self.zhunt_weapon.saved_weapon = undefined;
        self.zhunt_weapon.powered_weapon = undefined;
        if ( isDefined( self.zhunt_weapon.pending_power ) )
        {
            self takeWeapon( self.zhunt_weapon.pending_power );
            self.zhunt_weapon.pending_power = undefined;
        }
    }
    if ( !isDefined( preserve ) || !preserve || ( kind != "core" && kind != "blade" ) )
        self.zhunt_weapon.charge[chargeKey( kind )] = 0;
    self unsetAbilityModifier( "modRateOfFire" );
    self unsetAbilityModifier( "modBulletPenetration" );
    self unsetAbilityModifier( "modMeleeRange" );
    self setMoveSpeedScale( 1 );
    self setAbilityModifierValue( "modBowFury", 0 );
    self setAbilityModifierValue( "modDroneFire", 0 );
    self setAbilityModifierValue( "modGUEnhanced", 0 );
}

clearHeldModifiers()
{
    self unsetAbilityModifier( "modBowFury" );
    self unsetAbilityModifier( "modDroneFire" );
    self unsetAbilityModifier( "modGUEnhanced" );
    self unsetAbilityModifier( "modSpecialFire" );
}

publishEnergy( kind )
{
    energy = 0;
    if ( kind != "" ) energy = self.zhunt_weapon.charge[chargeKey( kind )];
    if ( kind == "drone" )
    {
        // C1 6CF8D8 treats any positive value up to 1 as ready. The
        // fractional progress belongs only in the weapon energy field.
        droneValue = 0;
        if ( energy >= 1 ) droneValue = 1;
        if ( self.zhunt_weapon.active == "drone" ) droneValue = 2;
        self setAbilityModifierValue( "modDroneFire", droneValue );
    }
    self codol_publishZhuntWeaponEnergy( energy );
}

monitor()
{
    self endon( "disconnect" ); self endon( "zhunt_weapon_stop" );
    nextHeal = getTime();
    self.zhunt_weapon.pistol_held = false;
    for ( ;; )
    {
        wait( 0.05 );
        weapon = self getCurrentWeapon();
        base = codol_getWeaponBaseName( weapon );
        pistol = base == "deserteaglespecial_mp";
        if ( pistol != self.zhunt_weapon.pistol_held )
        {
            self.zhunt_weapon.pistol_held = pistol;
            if ( pistol )
            {
                self setAbilityModifier( "modClipSizeMultiplier" );
                self updatePistolClipScale();
            }
            else self unsetAbilityModifier( "modClipSizeMultiplier" );
        }
        bastion = base == "mg4ssaltfire_mp" || base == "mg4ssaltfirepower_mp";
        if ( !bastion )
            self.zhunt_weapon.displaced_weapon = undefined;
        else if ( ( !isDefined( self.zhunt_weapon.displaced_weapon ) || self.zhunt_weapon.displaced_weapon != weapon ) &&
                  self codol_zhuntBastionDisplaced() && self switchGaiaForm( weapon ) )
            self.zhunt_weapon.displaced_weapon = weapon;
        if ( !self usable() )
        {
            self stopActive();
            self.zhunt_weapon.bastion = false;
            self setMoveSpeedScale( 1 );
            continue;
        }
        kind = family( weapon );
        if ( isDefined( self.zhunt_weapon.pending_power ) && weapon == self.zhunt_weapon.powered_weapon )
        {
            self takeWeapon( self.zhunt_weapon.pending_power );
            self.zhunt_weapon.pending_power = undefined;
        }
        if ( isDefined( self.zhunt_weapon.saved_weapon ) && weapon == self.zhunt_weapon.powered_weapon &&
             self hasWeapon( self.zhunt_weapon.saved_weapon ) )
            self takeWeapon( self.zhunt_weapon.saved_weapon );
        if ( kind != self.zhunt_weapon.family )
        {
            if ( self.zhunt_weapon.active != "" && self.zhunt_weapon.active != "drone" &&
                 kind != self.zhunt_weapon.active ) self stopActive();
            self clearHeldModifiers(); self.zhunt_weapon.family = kind;
            self.zhunt_weapon.bastion = false;
            self setMoveSpeedScale( 1 );
            if ( kind == "bow" )
            {
                self setAbilityModifier( "modBowFury" );
                self setAbilityModifierValue( "modBowFury", 0 );
            }
            if ( kind == "drone" )
            {
                self setAbilityModifier( "modDroneFire" );
                if ( self.zhunt_weapon.cannon ) self setAbilityModifier( "modSpecialFire" );
            }
            if ( kind == "core" || kind == "blade" )
            {
                self setAbilityModifier( "modGUEnhanced" );
                self setAbilityModifierValue( "modGUEnhanced", 0 );
            }
        }
        if ( self.zhunt_weapon.active != "" )
        {
            left = self.zhunt_weapon.active_end - getTime();
            full = self.zhunt_weapon.active_full_duration;
            self.zhunt_weapon.charge[chargeKey( self.zhunt_weapon.active )] = max( 0, float( left ) / full );
            if ( left <= 0 ) self stopActive();
        }
        self publishEnergy( kind );
        if ( bastion != self.zhunt_weapon.bastion )
        {
            self.zhunt_weapon.bastion = bastion;
            speed = 1;
            if ( bastion ) speed = 0;
            if ( kind == "blade" && self.zhunt_weapon.active == "blade" ) speed = value( "blade_move" );
            self setMoveSpeedScale( speed );
        }
        if ( getTime() >= nextHeal )
        {
            nextHeal = getTime() + 1000;
            self setAmmoTick();
            if ( kind == "drone" ) self heal( value( "ark_heal" ) );
            if ( kind == "bow" && self.zhunt_weapon.active == "bow" ) self heal( value( "bow_heal" ) );
        }
    }
}

secondary()
{
    if ( !self usable() ) return;
    // The ordinary pair uses the client's predicted alternate-weapon selection.
    if ( family( self getCurrentWeapon() ) == "core" && self.zhunt_weapon.active == "core" )
        self switchGaiaForm( self getCurrentWeapon() );
}

watchShockCannon()
{
    self endon( "disconnect" );
    self endon( "zhunt_weapon_stop" );
    for ( ;; )
    {
        self waittill( "zhunt_shock_cannon" );
        self fireShockCannon();
    }
}

fireShockCannon()
{
    if ( !self usable() || !self.zhunt_weapon.cannon || family( self getCurrentWeapon() ) != "drone" ) return;
    muzzle = self codol_zhuntShockMuzzle();
    if ( !isDefined( muzzle ) ) return;
    eye = self getEye();
    forward = anglesToForward( self getPlayerAngles() );
    aim = bulletTrace( eye, eye + forward * 8192, true, self );
    target = aim["position"];
    // Keep the spawn on the player's side of cover, even if the world
    // model clips through it. Close targets must never turn the shot back.
    offset = muzzle - eye;
    clearance = bulletTrace( eye, muzzle, true, self );
    if ( clearance["fraction"] < 1 )
        muzzle = eye + offset * max( 0, clearance["fraction"] - 1 / max( 1, length( offset ) ) );
    if ( vectorDot( target - muzzle, forward ) < 1 )
        muzzle = eye + forward * max( 0, vectorDot( target - eye, forward ) - 1 );
    if ( distanceSquared( muzzle, target ) < 0.01 ) target = muzzle + forward;
    projectile = magicBullet( "zhunt_aa12ssspecial_mp", muzzle, target, self );
    if ( !isDefined( projectile ) ) return;
    self.zhunt_weapon.cannon = false;
    self unsetAbilityModifier( "modSpecialFire" );
}

switchGaiaForm( weapon )
{
    if ( self.zhunt_weapon.active == "core" )
    {
        next = "mg4ssaltfirepower_mp";
        if ( weapon == next ) next = "mg4sspower_mp";
        self giveWeapon( next );
        self switchToWeapon( next );
        self.zhunt_weapon.pending_power = weapon;
        self.zhunt_weapon.powered_weapon = next;
        return true;
    }
    if ( codol_getWeaponBaseName( weapon ) == "mg4ssaltfire_mp" )
        alternate = self getCurrentPrimaryWeapon();
    else
        alternate = weaponAltWeaponName( weapon );
    if ( !isDefined( alternate ) || alternate == "" || alternate == "none" ||
         !self codol_requestZhuntGaiaSelection( alternate ) ) return false;
    self switchToWeapon( alternate );
    return true;
}

receivedScale( attacker, point )
{
    if ( !isDefined( self.zhunt_weapon ) || !self.zhunt_weapon.bastion ) return 1;
    source = point;
    if ( isDefined( attacker ) ) source = attacker.origin;
    if ( !isDefined( source ) ) return 1;
    toward = vectorNormalize( source - self.origin );
    if ( vectorDot( anglesToForward( self getPlayerAngles() ), toward ) <= 0 ) return 1;
    return value( "bastion_damage" );
}

watchRoll()
{
    self endon( "disconnect" ); self endon( "zhunt_weapon_stop" );
    for ( ;; )
    {
        self waittill( "sideroll_end" );
        self onRoll();
    }
}

onRoll()
{
    if ( !self usable() ) return;
    weapon = self getCurrentWeapon();
    kind = family( weapon );
    if ( kind != "drone" && kind != "core" ) return;
    // Powered Gaia uses unlimited ammo. Reload the shared pool restored by stopActive.
    saved = kind == "core" && self.zhunt_weapon.active == "core";
    if ( saved )
    {
        weapon = self.zhunt_weapon.saved_weapon;
        clip = self.zhunt_weapon.saved_clip;
        stock = self.zhunt_weapon.saved_stock;
    }
    else
    {
        clip = self getWeaponAmmoClip( weapon );
        stock = self getWeaponAmmoStock( weapon );
    }
    count = int( min( weaponClipSize( weapon ) - clip, stock ) );
    if ( count <= 0 ) return;
    if ( saved )
    {
        self.zhunt_weapon.saved_clip = clip + count;
        self.zhunt_weapon.saved_stock = stock - count;
        return;
    }
    self setWeaponAmmoClip( weapon, clip + count );
    self setWeaponAmmoStock( weapon, stock - count );
}

damageScale( weapon, means )
{
    if ( !isDefined( self.zhunt_weapon ) ) return 1;
    if ( self.zhunt_weapon.set_pieces >= 2 &&
         ( means == "MOD_EXPLOSIVE" || means == "MOD_GRENADE" ||
           means == "MOD_GRENADE_SPLASH" || means == "MOD_PROJECTILE_SPLASH" ) ) return 1.25;
    // Native power definitions supply the actual damage and fire interval.
    return 1;
}

weakpoint( victim, hitloc )
{
    if ( hitloc == "head" || hitloc == "helmet" ) return true;
    if ( !isDefined( victim.zhunt_classname ) ) return false;
    col = maps\mp\gametypes\_zhunt_damage::hitLocationColumn( hitloc );
    if ( col == 0 ) return false;
    parts = strTok( tableLookup( "mp/zhunt_zombie_bodypart_hardness.csv", 0, victim.zhunt_classname, col ), "|" );
    return parts.size >= 4 && int( parts[1] ) > 0;
}

onDamage( victim, actual, weapon, means, hitloc, point, shotDamage, dir )
{
    if ( actual <= 0 || !isDefined( self.zhunt_weapon ) || self.zhunt_weapon.proc_depth > 0 ) return;
    kind = family( weapon ); if ( kind == "" ) return;
    weak = weakpoint( victim, hitloc );
    if ( kind == "bow" && ( weak || self.zhunt_weapon.active == "bow" ) )
    {
        self addCharge( kind, value( "charge_bow" ) );
        if ( !isDefined( shotDamage ) ) shotDamage = actual;
        self scatter( victim, weapon, shotDamage, point, dir );
    }
    bullet = means == "MOD_HEAD_SHOT" || means == "MOD_RIFLE_BULLET" || means == "MOD_PISTOL_BULLET";
    if ( kind == "drone" && bullet ) self droneHit( victim, weak );
    if ( kind == "core" )
    {
        self addCharge( kind, value( "charge_core" ) );
        // The hit can arrive after the shooter has left beta or switched forms.
        base = codol_getWeaponBaseName( weapon );
        if ( base == "mg4sspower_mp" || base == "mg4ssaltfirepower_mp" )
            self heal( value( "core_hit_heal" ) );
    }
    if ( kind == "blade" )
    {
        self addCharge( kind, value( "charge_blade" ) );
        amount = value( "blade_heal" );
        if ( self.zhunt_weapon.active == "blade" ) amount *= 2;
        self heal( amount );
    }
}

droneHit( victim, weak )
{
    if ( victim.health > 0 )
    {
        self.zhunt_weapon.drone_target = victim;
        self.zhunt_weapon.drone_hit_time = getTime();
    }

    // All pellets from the same native shot enter damage callbacks in one frame.
    // Roll once on the first real hit, and award energy on the first weak-point hit.
    shotTime = getTime();
    if ( !isDefined( self.zhunt_weapon.drone_shot_time ) || self.zhunt_weapon.drone_shot_time != shotTime )
    {
        self.zhunt_weapon.drone_shot_time = shotTime;
        self.zhunt_weapon.drone_shot_charged = false;
        if ( !self.zhunt_weapon.cannon && randomFloat( 1 ) < value( "cannon_chance" ) )
        {
            self.zhunt_weapon.cannon = true;
            self setAbilityModifier( "modSpecialFire" );
            if ( !self.isbot ) self playLocalSound( "zh_unf_shock_cannon" );
        }
    }
    if ( weak && !self.zhunt_weapon.drone_shot_charged )
    {
        self.zhunt_weapon.drone_shot_charged = true;
        self addCharge( "drone", value( "charge_drone" ) );
    }
}

isHeadshot( means, hitloc )
{
    return means == "MOD_HEAD_SHOT" ||
        ( ( means == "MOD_RIFLE_BULLET" || means == "MOD_PISTOL_BULLET" ) &&
          ( hitloc == "head" || hitloc == "helmet" ) );
}

onKill( victim, weapon, means, hitloc )
{
    if ( !self.isbot )
    {
        self showKillMarker();
        if ( level.zhunt_chapter == 1 && victim.zhunt_parts.size == 0 )
            self maps\mp\gametypes\_zhunt_combat_hud::showKillCount();
    }
    if ( !isDefined( self.zhunt_weapon ) || self.zhunt_weapon.proc_depth > 0 ) return;
    bullet = means == "MOD_HEAD_SHOT" || means == "MOD_RIFLE_BULLET" || means == "MOD_PISTOL_BULLET";
    headshot = isHeadshot( means, hitloc );
    if ( headshot )
    {
        if ( !self.isbot ) self showHeadshotBadge();
        if ( self.zhunt_weapon.set_pieces >= 4 )
            self maps\mp\gametypes\_zhunt_player::creditBounty( victim, 30, "pve1_headshot", 7 );
    }
    kind = family( weapon );
    if ( kind == "blade" )
    {
        self addCharge( kind, value( "charge_blade_kill" ) );
        amount = value( "blade_kill_heal" );
        if ( self.zhunt_weapon.active == "blade" ) amount *= 2;
        self heal( amount );
    }
    if ( kind == "core" && bullet && ( headshot || weakpoint( victim, hitloc ) ) )
    {
        origin = victim.origin + ( 0, 0, 35 );
        if ( headshot && codol_hasTag( victim, "j_head" ) ) origin = victim getTagOrigin( "j_head" );
        self heal( value( "detonate_heal" ) );
        playFx( level.zhunt_weapon_detonate_fx, origin );
        self.zhunt_weapon.proc_depth++;
        codol_radiusDamage( origin, value( "detonate_radius" ), 250, 0, self, "zhunt_detonate_mp", "MOD_EXPLOSIVE" );
        self.zhunt_weapon.proc_depth--;
    }
}

showKillMarker()
{
    if ( !isDefined( self.zhunt_kill_marker ) )
    {
        self.zhunt_kill_marker = newClientHudElem( self );
        marker = self.zhunt_kill_marker;
        marker.horzAlign = "center";
        marker.vertAlign = "middle";
        marker.alignX = "center";
        marker.alignY = "top";
        marker.foreground = true;
        marker.hidewheninmenu = true;
        marker setShader( "kill_feedback", 24, 48 );
    }
    marker = self.zhunt_kill_marker;
    offset = getDvarFloat( "cg_crosshairVerticalOffset" ) * 240;
    if ( getDvarInt( "camera_thirdPerson" ) ) offset = self getThirdPersonCrosshairOffset() * 240;
    // The retail 72x144 image places the X in the top 72x72 texels.
    marker.y = -12 - int( offset );
    marker.alpha = 1;
    marker fadeOverTime( 0.35 );
    marker.alpha = 0;
}

showHeadshotBadge()
{
    self notify( "zhunt_headshot_badge" );
    if ( !isDefined( self.zhunt_headshot_badge ) )
    {
        self.zhunt_headshot_badge = newClientHudElem( self );
        badge = self.zhunt_headshot_badge;
        badge.horzAlign = "center";
        badge.vertAlign = "middle";
        badge.alignX = "center";
        badge.alignY = "middle";
        badge.y = 110;
        badge.foreground = true;
        badge.hidewheninmenu = true;
        badge setShader( "hud_medals_headshot", 48, 48 );
        badge.alpha = 0;
    }
    self.zhunt_headshot_badge fadeOverTime( 0.1 );
    self.zhunt_headshot_badge.alpha = 1;
    self playLocalSound( "zmb_headshot" );
    self thread fadeHeadshotBadge( self.zhunt_headshot_badge );
}

fadeHeadshotBadge( badge )
{
    self endon( "disconnect" );
    self endon( "zhunt_weapon_stop" );
    self endon( "zhunt_headshot_badge" );
    wait( 1.65 );
    badge fadeOverTime( 0.3 );
    badge.alpha = 0;
    wait( 0.3 );
    badge destroy();
    self.zhunt_headshot_badge = undefined;
}

addCharge( kind, amount )
{
    if ( self.zhunt_weapon.active != "" ) return;
    if ( self.zhunt_weapon.set_pieces >= 5 ) amount *= 1.3;
    key = chargeKey( kind );
    self.zhunt_weapon.charge[key] = min( 1, self.zhunt_weapon.charge[key] + amount );
    if ( kind == "drone" && self.zhunt_weapon.charge[key] >= 0.999999 )
        self.zhunt_weapon.charge[key] = 1;
    // Damage callbacks can run between HUD ticks. Publish the held weapon's
    // updated accumulator in the same frame as a hit or kill.
    held = self.zhunt_weapon.family;
    if ( held != "" && chargeKey( held ) == key )
        self publishEnergy( held );
}

heal( amount )
{
    if ( self.sessionstate != "playing" || !isAlive( self ) || self.laststand ) return;
    self.health = int( min( self.maxhealth, self.health + int( amount ) ) );
}

scatter( victim, weapon, shotDamage, point, dir )
{
    // The four rays share 60% of the triggering shot before rank, hardness
    // and overkill. Each victim applies its own damage modifiers on impact.
    if ( !isDefined( point ) ) point = victim.origin + ( 0, 0, 40 );
    if ( !isDefined( dir ) || length( dir ) <= 0 ) dir = point - self getEye();
    if ( length( dir ) <= 0 ) dir = anglesToForward( self getPlayerAngles() );
    forward = vectorNormalize( dir );
    right = anglesToRight( vectorToAngles( forward ) );
    spreadDamage = shotDamage * 0.6;
    self.zhunt_weapon.proc_depth++;
    for ( i = 0; i < 4; i++ )
    {
        direction = vectorNormalize( forward + right * ( float( i ) - 1.5 ) * 0.13 );
        trace = bulletTrace( point + direction * 2, point + direction * 1600, true, victim );
        codol_zhuntBowTracer( weapon, point, trace["position"] );
        if ( isDefined( trace["entity"] ) && isDefined( trace["entity"].zhunt_id ) && trace["entity"].health > 0 )
        {
            // The native damage builtin uses the hit position and an integer amount.
            damage = int( spreadDamage * ( i + 1 ) / 4 ) - int( spreadDamage * i / 4 );
            if ( damage > 0 )
                trace["entity"] doDamage( damage, trace["position"], self, self, false, "MOD_RIFLE_BULLET", 0, weapon );
        }
    }
    self.zhunt_weapon.proc_depth--;
}

droneAimPoint( actor )
{
    if ( codol_hasTag( actor, "j_spineupper" ) ) return actor getTagOrigin( "j_spineupper" );
    return actor.origin + ( 0, 0, 30 );
}

droneShotPoint( origin, target )
{
    points = [];
    points[0] = droneAimPoint( target );
    points[1] = target.origin + ( 0, 0, 18 );
    points[2] = target.origin + ( 0, 0, 45 );
    foreach ( point in points )
    {
        direction = vectorNormalize( point - origin );
        trace = bulletTrace( origin, point + direction * 12, true, self );
        if ( isDefined( trace["entity"] ) && trace["entity"] == target ) return trace["position"];
    }
    return undefined;
}

droneTarget( eye, forward )
{
    range = 1550;
    trace = bulletTrace( eye, eye + forward * range, true, self );
    target = trace["entity"];
    if ( isDefined( target ) && isDefined( target.zhunt_id ) && target.health > 0 ) return target;

    target = self.zhunt_weapon.drone_target;
    if ( isDefined( target ) && target.health > 0 && getTime() - self.zhunt_weapon.drone_hit_time <= 1250 )
    {
        if ( distanceSquared( eye, target.origin ) < range * range && isDefined( self droneShotPoint( eye, target ) ) )
            return target;
    }

    target = undefined;
    best = range * range;
    foreach ( actor in level.zhunt_enemies )
    {
        if ( !isDefined( actor ) || actor.health <= 0 ) continue;
        delta = actor.origin - eye;
        d = lengthSquared( delta );
        if ( d >= best || vectorDot( vectorNormalize( delta ), forward ) < 0.5 ||
             !isDefined( self droneShotPoint( eye, actor ) ) ) continue;
        target = actor;
        best = d;
    }
    return target;
}

dronePosition( eye, yaw, slot )
{
    offset = anglesToForward( ( 0, yaw + slot * 60, 0 ) ) * 74 + ( 0, 0, 34 + ( slot % 2 ) * 21 );
    trace = bulletTrace( eye, eye + offset, false, self );
    return eye + offset * max( 0, trace["fraction"] - 4 / length( offset ) );
}

removeDrones( carriers )
{
    if ( !isDefined( carriers ) ) return;
    foreach ( carrier in carriers )
        if ( isDefined( carrier ) )
            killFxOnTag( level.zhunt_weapon_drone_fx, carrier, "tag_origin" );
    // Keep the kill event in snapshots before retiring its parent, even
    // when the owning player has already disconnected.
    wait( 0.2 );
    foreach ( carrier in carriers )
        if ( isDefined( carrier ) )
            carrier delete();
}

drones()
{
    self endon( "disconnect" ); self endon( "zhunt_weapon_stop" );
    self endon( "zhunt_weapon_active_stop" );
    weapon = "aa12ss_dronegun";
    damage = getWeaponMaxDamage( weapon );
    eye = self getEye();
    startYaw = ( self getPlayerAngles() )[1];
    carriers = [];
    for ( i = 0; i < 6; i++ )
    {
        carrier = spawn( "script_model", self dronePosition( eye, startYaw, i ) );
        carrier setModel( "tag_origin" );
        // drone01 exhaust points down local Z. Keep the tag upright.
        carrier.angles = ( 0, startYaw, 0 );
        carriers[i] = carrier;
    }
    self.zhunt_weapon.drone_carriers = carriers;
    wait( 0.05 );
    // Infinite loop: attach once per moving body, never once per volley.
    foreach ( carrier in carriers )
        if ( isDefined( carrier ) )
            playFxOnTag( level.zhunt_weapon_drone_fx, carrier, "tag_origin" );

    nextShot = getTime();
    while ( self.zhunt_weapon.active == "drone" && getTime() < self.zhunt_weapon.active_end )
    {
        eye = self getEye();
        yaw = startYaw + ( getTime() - self.zhunt_weapon.active_start ) * 0.045;
        for ( i = 0; i < carriers.size; i++ )
            if ( isDefined( carriers[i] ) )
                carriers[i] moveTo( self dronePosition( eye, yaw, i ), 0.1 );
        if ( getTime() >= nextShot )
        {
            self droneVolley( carriers, eye, weapon, damage );
            nextShot += int( 1000 * max( 0.1, value( "drone_interval" ) ) );
        }
        wait( 0.1 );
    }
}

droneVolley( carriers, eye, weapon, damage )
{
    target = self droneTarget( eye, anglesToForward( self getPlayerAngles() ) );
    foreach ( carrier in carriers )
    {
        if ( !isDefined( target ) || target.health <= 0 ) break;
        if ( !isDefined( carrier ) ) continue;
        origin = carrier.origin;
        point = self droneShotPoint( origin, target );
        if ( !isDefined( point ) ) continue;
        delta = point - origin;
        if ( lengthSquared( delta ) < 1 ) delta = anglesToForward( carrier.angles );
        else codol_zhuntDroneBeam( level.zhunt_weapon_drone_beam, origin, point );
        aim = vectorToAngles( delta );
        carrier.angles = ( 0, aim[1], 0 );
        playFx( level.zhunt_weapon_drone_fire_fx, origin, vectorNormalize( delta ) );
        playSoundAtPosition( "weap_m4carbine_fire_npc", origin );
        // Reuse the confirmed actor contact; a second trace can miss.
        target doDamage( damage, point, self, self, false, "MOD_RIFLE_BULLET", 0, weapon );
    }
}
