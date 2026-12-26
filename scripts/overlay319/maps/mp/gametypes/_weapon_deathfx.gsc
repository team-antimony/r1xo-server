// SPDX-License-Identifier: AGPL-3.0-or-later
// Build 1649370 authored special_deatheffect attributes. These original
// assets are project-selected visual mappings; retail placement, timing and
// complete death-animation/material behavior have not been recovered.

init()
{
	if ( isDefined( level.codolWeaponDeathFx ) )
		return;

	level.codolWeaponDeathFx = [];
	level.codolWeaponDeathFxFinal = [];
	level.codolWeaponDeathFxActions = [];
	level.codolWeaponDeathFxKinds = [];
	level.codolWeaponDeathFxSequence = 0;
	// Authored descriptions distinguish body replacement from effects on a
	// retained body. The burst handoff time below is a project visual policy.
	add( "explode", "weapon/fx_hit_ronin01", "j_spine4", "replace" );
	add( "halloween", "weapon/fx_hit_halloween_night01", "j_spine4", "retain" );
	add( "smoke", "weapon/fx_hit_death_engine01", "j_spine4", "retain" );
	add( "sakura", "misc/fx_death03_cherryblossom", "j_spine4", "replace" );
	add( "campaigner", "misc/fx_death04_campaigner", "j_spine4", "replace" );
	add( "coin", "misc/fx_coinkill01", "j_spine4", "replace" );
	add( "fish", "misc/fx_fish01", "j_spine4", "replace" );
	add( "feather", "misc/fx_death02", "j_spine4", "retain" );
	add( "pixels", "misc/fx_death01", "j_spine4", "replace" );
	add( "space", "weapon/fx_space_death", "j_spine4", "replace" );
	add( "goo", "weapon/irradiated/irradiated_death_exp", "j_spine4", "replace" );
	add( "goo_blue", "weapon/irradiated/irradiated_death_blue_exp", "j_spine4", "replace" );
	add( "heartbreaker", "weapon/heartbreak/fx_heart_break_death", "j_spine4", "replace" );
	add( "heartbreaker", "weapon/heartbreak/fx_heart_break_shatter", "j_spine4", "replace" );
	add( "tesla", "weapon/tesla/fx_tesla_death", "j_spine4", "replace" );
	add( "sliquifier", "weapon/sliquifier/sliquifier_death", "j_spine4", "replace" );
	add( "blhole", "weapon/csg12/fx_csg12_singularity", "j_spine4", "animated" );
	add( "ice", "weapon/freeze_gun/fx_freezegun_shard_linked_torso", "j_spine4", "shatter" );
	add( "ice", "weapon/freeze_gun/fx_freezegun_shard_linked_limb", "j_elbow_le", "shatter" );
	add( "ice", "weapon/freeze_gun/fx_freezegun_shard_linked_limb", "j_elbow_ri", "shatter" );
	add( "ice", "weapon/freeze_gun/fx_freezegun_shard_linked_limb", "j_knee_le", "shatter" );
	add( "ice", "weapon/freeze_gun/fx_freezegun_shard_linked_limb", "j_knee_ri", "shatter" );
	// These belong to the terminal shatter, after the freeze animation.
	level.codolWeaponDeathFxFinal["ice"] = [];
	level.codolWeaponDeathFxFinal["ice"][0] = loadfx( "weapon/freeze_gun/fx_freezegun_crumple_ice" );
	level.codolWeaponDeathFxFinal["ice"][1] = loadfx( "weapon/freeze_gun/fx_freezegun_body_shatter" );
}

add( kind, name, tag, action )
{
	if ( !isDefined( level.codolWeaponDeathFx[kind] ) )
		level.codolWeaponDeathFx[kind] = [];
	entry = spawnStruct();
	// Native loadfx only admits new effects during level initialization.
	entry.fx = loadfx( name );
	entry.tag = tag;
	level.codolWeaponDeathFx[kind][level.codolWeaponDeathFx[kind].size] = entry;
	level.codolWeaponDeathFxActions[kind] = action;
}

weaponKind( weapon )
{
	base = codol_getWeaponBaseName( weapon );
	if ( isDefined( level.codolWeaponDeathFxKinds[base] ) )
		return level.codolWeaponDeathFxKinds[base];

	kind = "";
	for ( column = 58; column <= 66; column++ )
	{
		attribute = tableLookup( "mp/coweapitemswea.csv", 0, base, column );
		if ( attribute == "special_heartbreaker" )
		{
			selected = "heartbreaker";
		}
		else if ( attribute.size > 19 && getSubStr( attribute, 0, 19 ) == "special_deatheffect" )
		{
			selected = getSubStr( attribute, 19 );
		}
		else
			continue;
		if ( kind != "" && kind != selected )
		{
			codolprintln( "CoDOL weapon death fx: conflicting attributes for " + base );
			level.codolWeaponDeathFxKinds[base] = "";
			return "";
		}
		kind = selected;
	}
	if ( kind == "" )
	{
		if ( base == "scarsaprtesla_mp" )
			kind = "tesla";
		else if ( base == "gpas12slick_mp" )
			kind = "sliquifier";
	}
	// The two authored blue irradiated roots share the goo attribute.
	if ( kind == "goo" && ( base == "ak47irradiatedblue_mp" || base == "miniuziirradiatedblue_mp" ) )
		kind = "goo_blue";
	if ( kind != "" && !isDefined( level.codolWeaponDeathFx[kind] ) )
		codolprintln( "CoDOL weapon death fx: unmapped kind " + kind + " for " + base );
	level.codolWeaponDeathFxKinds[base] = kind;
	return kind;
}

beginBody( body )
{
	// Every clone, including ordinary/faux deaths, invalidates work belonging
	// to the previous occupant of this rotating corpse slot.
	body notify( "codol_weapon_deathfx_replaced" );
	if ( !isDefined( level.codolWeaponDeathFxSequence ) )
		level.codolWeaponDeathFxSequence = 0;
	level.codolWeaponDeathFxSequence++;
	body.codolWeaponDeathFxSequence = level.codolWeaponDeathFxSequence;
	body.codolWeaponDeathFxOwnsAnimation = false;
	body.codolWeaponDeathFxAttachments = [];
	body.codolWeaponDeathFxStopRequested = false;
}

meleeOwnsDeathFx( weapon )
{
	type = weaponType( weapon );
	if ( type == "melee" || type == "riotshield" )
		return true;
	return type == "projectile" && weaponClass( weapon ) == "pistol";
}

play( victim, attacker, weapon, meansOfDeath, hitLoc, isFauxDeath, friendlyFire )
{
	if ( isFauxDeath || friendlyFire || !isDefined( level.codolWeaponDeathFx ) )
		return;
	if ( !isDefined( victim ) || !isDefined( victim.body ) || isDefined( victim.switching_teams ) )
		return;
	if ( !isDefined( attacker ) || !isPlayer( attacker ) || attacker == victim )
		return;
	if ( meansOfDeath == "MOD_FALLING" || meansOfDeath == "MOD_SUICIDE" )
		return;
	// The normal callback can credit recent enemy damage for a world/self
	// death. That score attribution must not turn it into a weapon effect.
	if ( isDefined( attacker.assistedSuicide ) && attacker.assistedSuicide )
		return;
	if ( level.teamBased && attacker.team == victim.team )
		return;
	if ( !isDefined( weapon ) || weapon == "" || weapon == "none" )
		return;
	if ( meansOfDeath == "MOD_MELEE" && !meleeOwnsDeathFx( weapon ) )
		return;

	kind = weaponKind( weapon );
	if ( kind == "" || !isDefined( level.codolWeaponDeathFx[kind] ) )
		return;

	body = victim.body;
	action = level.codolWeaponDeathFxActions[kind];
	// Body replacement, singularity and freeze/shatter own their visual
	// lifetime. Immediate and delayed generic ragdoll must both yield.
	body.codolWeaponDeathFxOwnsAnimation = ( action != "retain" );
	entries = level.codolWeaponDeathFx[kind];
	if ( kind == "halloween" )
	{
		// The authored effect lights the fatal hit part, not always the torso.
		entry = spawnStruct();
		entry.fx = entries[0].fx;
		entry.tag = hitLocationTag( hitLoc );
		entries = [];
		entries[0] = entry;
	}
	// Capture the fallback before the victim respawns. A missing tag must
	// not call the strict getTagOrigin builtin and abort the death callback.
	origins = [];
	foreach ( entry in entries )
	{
		origin = victim.origin + ( 0, 0, 40 );
		if ( victim codol_hasTag( entry.tag ) )
			origin = victim getTagOrigin( entry.tag );
		origins[origins.size] = origin;
	}
	codolprintln( "CoDOL weapon death fx: victim " + victim getEntityNumber() + " body " + body getEntityNumber() + " weapon " + weapon + " kind " + kind + " action " + action );
	body thread emit( kind, action, entries, origins, body.codolWeaponDeathFxSequence );
	if ( action == "replace" )
	{
		// Allow the initial replacement burst to enter snapshots first. This
		// is shared project timing, not recovered retail dissolve/shader timing.
		body thread hideBodyAfter( 0.2, body.codolWeaponDeathFxSequence );
	}
	else if ( action == "animated" || action == "shatter" )
	{
		deathAnim = body getCorpseAnim();
		duration = getAnimLength( deathAnim );
		if ( action == "shatter" )
		{
			// These are whole-body effects. Use the current corpse root when
			// they fire, without adding a standing torso offset to it again.
			body thread shatterBodyAfter( duration, level.codolWeaponDeathFxFinal[kind], body.codolWeaponDeathFxSequence );
		}
		else
			body thread hideBodyAfter( duration, body.codolWeaponDeathFxSequence );
	}
}

hitLocationTag( hitLoc )
{
	switch ( hitLoc )
	{
		case "helmet":
		case "head": return "j_head";
		case "neck": return "j_neck";
		case "torso_upper": return "j_spineupper";
		case "right_arm_upper": return "j_shoulder_ri";
		case "left_arm_upper": return "j_shoulder_le";
		case "right_arm_lower":
		case "right_hand": return "j_elbow_ri";
		case "left_arm_lower":
		case "left_hand": return "j_elbow_le";
		case "right_leg_upper": return "j_hip_ri";
		case "left_leg_upper": return "j_hip_le";
		case "right_leg_lower":
		case "right_foot": return "j_knee_ri";
		case "left_leg_lower":
		case "left_foot": return "j_knee_le";
	}
	return "j_spine4";
}

isCurrentBody( body, sequence )
{
	return isDefined( body ) && isDefined( body.codolWeaponDeathFxSequence ) && body.codolWeaponDeathFxSequence == sequence;
}

canRagdoll( body, sequence )
{
	return isCurrentBody( body, sequence ) && !body.codolWeaponDeathFxOwnsAnimation;
}

emit( kind, action, entries, origins, sequence )
{
	self endon( "codol_weapon_deathfx_replaced" );
	for ( index = 0; index < entries.size; index++ )
	{
		// Ice attachments cannot share a four-entry native event queue.
		// Leave one slot for other corpse events and yield between batches.
		if ( index && index % 3 == 0 )
			wait 0.05;
		if ( !isCurrentBody( self, sequence ) || self.codolWeaponDeathFxStopRequested )
			return;
		entry = entries[index];
		// Replacement particles outlive the visible body. Start them at the
		// captured real bone origin so they need no hidden corpse DObj updates.
		if ( action == "replace" )
		{
			playfx( entry.fx, origins[index] );
			continue;
		}
		if ( codol_playCorpseFx( entry.fx, self, entry.tag ) )
		{
			self.codolWeaponDeathFxAttachments[self.codolWeaponDeathFxAttachments.size] = entry;
			if ( kind == "blhole" && index == 0 )
				self playSound( "weap_cheydeath_reload_lyr" );
		}
		else
			// A linked effect without a valid attachment must not become an
			// unowned world effect that stays at the victim's old height.
			codolprintln( "CoDOL weapon death fx: attachment unavailable body " + self getEntityNumber() + " kind " + kind + " tag " + entry.tag );
	}
}

hideBodyAfter( duration, sequence )
{
	self endon( "codol_weapon_deathfx_replaced" );
	wait duration;
	if ( !isCurrentBody( self, sequence ) )
		return;
	if ( !stopAttachedFx( sequence ) )
		return;
	// Keep the corpse entity and its death-camera identity; never delete it.
	self codol_setCorpseVisualHidden( true );
	codolprintln( "CoDOL weapon death fx: hidden body " + self getEntityNumber() + " sequence " + sequence );
}

shatterBodyAfter( duration, effects, sequence )
{
	self endon( "codol_weapon_deathfx_replaced" );
	wait duration;
	if ( !isCurrentBody( self, sequence ) )
		return;
	if ( !stopAttachedFx( sequence ) )
		return;
	origin = self.origin + ( 0, 0, 36 );
	foreach ( effect in effects )
		playfx( effect, origin );
	self codol_setCorpseVisualHidden( true );
	codolprintln( "CoDOL weapon death fx: shattered body " + self getEntityNumber() + " sequence " + sequence );
}

stopAttachedFx( sequence )
{
	if ( !isCurrentBody( self, sequence ) )
		return false;
	self.codolWeaponDeathFxStopRequested = true;
	entries = self.codolWeaponDeathFxAttachments;
	self.codolWeaponDeathFxAttachments = [];
	stopped = true;
	for ( index = 0; index < entries.size; index++ )
	{
		// Match the start batching: five ice stops cannot share four slots.
		if ( index && index % 3 == 0 )
			wait 0.05;
		if ( !isCurrentBody( self, sequence ) )
			return false;
		entry = entries[index];
		if ( !codol_killCorpseFx( entry.fx, self, entry.tag ) )
		{
			self.codolWeaponDeathFxAttachments[self.codolWeaponDeathFxAttachments.size] = entry;
			stopped = false;
			codolprintln( "CoDOL weapon death fx: stop unavailable body " + self getEntityNumber() + " tag " + entry.tag );
		}
	}
	// Publish the final stop batch before hiding the model. All callers
	// recheck identity after this yield through the returned result.
	if ( entries.size )
		wait 0.05;
	return isCurrentBody( self, sequence ) && stopped;
}
