// SPDX-License-Identifier: AGPL-3.0-or-later
// Authenticated hardness rows supply both numbers. Interpreting the pair as
// body HP / part durability is a reconstruction of the missing server script.
// It preserves the weapon-specific weak-point advantage without a flat bonus.
hit( actor, weapon, hitloc )
{
	result = spawnStruct();
	result.body = 1;
	result.part = 1;
	if ( !isDefined( weapon ) || weapon == "" || weapon == "none" || !isDefined( actor.zhunt_classname ) )
		return result;
	col = hitLocationColumn( hitloc );
	if ( col == 0 ) return result;
	table = "mp/zhunt_zombie_bodypart_hardness.csv";
	if ( actor.zhunt_parts.size == 0 ) table = "mp/zhunt_zombie_bodypart_hardness_simple.csv";
	cell = tableLookup( table, 0, actor.zhunt_classname, col );
	if ( cell == "" ) return result;
	values = strTok( cell, "|" );
	hardness = int( values[0] );
	if ( values.size >= 6 )
	{
		index = int( values[1] ) - 1;
		if ( index >= 0 && index < actor.zhunt_parts.size && actor.zhunt_parts[index].broken )
			hardness = int( values[5] );
	}
	if ( hardness <= 0 ) return result;
	base = codol_getWeaponBaseName( weapon );
	damageTable = "mp/zhunt_zombie_hardness_damage.csv";
	cell = tableLookup( damageTable, 0, base, hardness );
	if ( cell == "" ) cell = tableLookup( damageTable, 0, weaponClass( weapon ), hardness );
	if ( cell == "" ) return result;
	pair = strTok( cell, "|" );
	if ( pair.size != 2 ) return result;
	result.body = max( 0, float( pair[0] ) );
	result.part = max( 0, float( pair[1] ) );
	return result;
}

// Engine damage callbacks provide full names in the CSV's column order.
hitLocationColumn( hitloc )
{
	locations = strTok( "none|helmet|head|neck|torso_upper|torso_lower|right_arm_upper|left_arm_upper|right_arm_lower|left_arm_lower|right_hand|left_hand|right_leg_upper|left_leg_upper|right_leg_lower|left_leg_lower|right_foot|left_foot|gun|shield", "|" );
	for ( i = 0; i < locations.size; i++ )
		if ( locations[i] == hitloc )
			return i + 1;
	return 0;
}

// Retail weapon-money rows have one six-value vector per enemy group.
// The four hardness cutoffs reproduce the recorded Gaia body/head payouts.
creditHit( actor, weapon, multiplier )
{
	if ( !isDefined( weapon ) || weapon == "" || weapon == "none" ) return;
	group = tableLookup( "mp/zhunt_zombie_stats.csv", 0, actor.zhunt_id, 9 );
	if ( group == "" ) return;
	column = 2 + int( group );
	table = "mp/zhunt_weapon_money.csv";
	cell = tableLookup( table, 0, codol_getWeaponBaseName( weapon ), column );
	if ( cell == "" ) cell = tableLookup( table, 0, weaponClass( weapon ), column );
	amounts = strTok( cell, "|" );
	if ( amounts.size != 6 ) return;

	tier = 1;
	while ( tier <= 4 && multiplier >= level.zhunt_bounty_cutoffs[tier - 1] )
		tier++;
	style = 5;
	if ( tier == 4 ) style = 6;
	if ( tier == 5 ) style = 7;
	self maps\mp\gametypes\_zhunt_player::creditBounty( actor, int( amounts[tier] ), "enemy_hit", style );
}
