// SPDX-License-Identifier: AGPL-3.0-or-later
// Original chapter-one meshes, effects, splash rows and dialogue. The missing
// retail GSC's event/tag binding is reconstructed; damage/rewards live elsewhere.
precache()
{
	level.zhunt_part_effects = [];
	if ( level.zhunt_chapter != 1 )
		return;
	if ( level.zhunt_stage == 0 )
	{
		models = "c_zh_miniboss_tank_upperbody_clean|c_zh_miniboss_tank_upperbody_broken|c_zh_miniboss_tank_lowerbody_clean|c_zh_miniboss_tank_head|c_zh_miniboss_tank_behead";
		level.zhunt_part_effects[0] = loadFx( "zombie/fx_miniboss_hurt_small" );
		level.zhunt_part_effects[1] = loadFx( "zombie/fx_miniboss_hurt_big" );
	}
	else
	{
		models = "c_zh_zombie_titan_upperbody|c_zh_zombie_titan_leftarm_broken|c_zh_zombie_titan_lowerbody|c_zh_zombie_titan_lowerbody_broken|c_zh_zombie_titan_head|c_zh_zombie_titan_behead";
		level.zhunt_part_effects[0] = loadFx( "zombie/fx_finalboss_hurt_head" );
		level.zhunt_part_effects[1] = loadFx( "zombie/fx_finalboss_hurt_arm" );
		level.zhunt_part_effects[2] = loadFx( "zombie/fx_finalboss_hurt_feet" );
	}
	foreach ( model in strTok( models, "|" ) )
		precacheModel( model );
}

broken( index, attacker, payout )
{
	if ( self.zhunt_id != "5001" && self.zhunt_id != "5002" )
		return false;
	if ( index < 0 || index >= self.zhunt_parts.size || !self.zhunt_parts[index].broken )
		return false;
	if ( !isDefined( self.zhunt_parts_presented ) )
		self.zhunt_parts_presented = [];
	if ( isDefined( self.zhunt_parts_presented[index] ) )
		return false;
	self.zhunt_parts_presented[index] = true;

	if ( self.zhunt_id == "5001" )
	{
		splashes = strTok( "zhunt_miniboss_head_broke|zhunt_miniboss_belly_broke", "|" );
		rows = strTok( "69|70", "|" );
	}
	else
	{
		splashes = strTok( "zhunt_finalboss_head_broke|zhunt_finalboss_hand_broke|zhunt_finalboss_foot_broke", "|" );
		rows = strTok( "43|44|45", "|" );
	}
	// Rebuilding attachments can renumber bones. Stop existing emitters on
	// the old DObj, then resolve the visible wounds on the new one.
	self woundEffects( false );
	self compose();
	if ( self.health > 0 )
		self woundEffects( true );
	maps\mp\gametypes\_zhunt_story::queue( rows[index] );
	if ( isDefined( attacker ) && isPlayer( attacker ) && isDefined( attacker.zhunt ) )
		attacker maps\mp\gametypes\_zhunt_hud::showPartBroken( splashes[index], payout );
	return true;
}

woundEffects( start )
{
	if ( !isDefined( self.zhunt_wound_tags ) )
		self.zhunt_wound_tags = [];
	if ( self.zhunt_id == "5001" )
		tags = strTok( "head_vfx_01|stomach_vfx_01", "|" );
	else
		tags = strTok( "head_vfx_01|j_elbow_le|tag_foot_rt", "|" );
	for ( i = 0; i < self.zhunt_parts.size; i++ )
	{
		if ( start && self.zhunt_parts[i].broken && codol_hasTag( self, tags[i] ) )
		{
			playFxOnTag( level.zhunt_part_effects[i], self, tags[i] );
			self.zhunt_wound_tags[i] = tags[i];
		}
		else if ( !start && isDefined( self.zhunt_wound_tags[i] ) )
		{
			stopFxOnTag( level.zhunt_part_effects[i], self, self.zhunt_wound_tags[i] );
			self.zhunt_wound_tags[i] = undefined;
		}
	}
}

compose()
{
	// C1 actor composition carries a base plus four attachments; generic
	// hidePart bits are skipped for actors. These are the original severed
	// meshes with matching bone names, composed through that real channel.
	if ( self.zhunt_id == "5001" )
	{
		upper = "c_zh_miniboss_tank_upperbody_clean";
		if ( self.zhunt_parts[1].broken )
			upper = "c_zh_miniboss_tank_upperbody_broken";
		lower = "c_zh_miniboss_tank_lowerbody_clean";
		head = "c_zh_miniboss_tank_head";
		if ( self.zhunt_parts[0].broken )
			head = "c_zh_miniboss_tank_behead";
	}
	else
	{
		upper = "c_zh_zombie_titan_upperbody";
		if ( self.zhunt_parts[1].broken )
			upper = "c_zh_zombie_titan_leftarm_broken";
		lower = "c_zh_zombie_titan_lowerbody";
		if ( self.zhunt_parts[2].broken )
			lower = "c_zh_zombie_titan_lowerbody_broken";
		head = "c_zh_zombie_titan_head";
		if ( self.zhunt_parts[0].broken )
			head = "c_zh_zombie_titan_behead";
	}
	self detachAll();
	self setModel( upper );
	self attach( lower, "", true );
	self attach( head, "", true );
	self.zhunt_part_models = [];
	self.zhunt_part_models[0] = upper;
	self.zhunt_part_models[1] = lower;
	self.zhunt_part_models[2] = head;
}
