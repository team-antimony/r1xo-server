// Clean-room Zarena 5-branch skill ladders, profile perks, levelup UI, and wire sync.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;

init_player_skills()
{
	if ( isDefined( self.za_skills ) )
	{
		return;
	}
	self.za_skills = [];
	for ( slot = 0; slot < 7; slot++ )
	{
		self.za_skills[ slot ] = 0;
		self setZarenaSkill( 0, slot, 0 );
	}
	self.za_skill_level = 0;
	self.za_armor = 0;
	self.za_ult_ready_at = 0;
	self.za_owned_skill_ids = [];
}

has_skill( skillId )
{
	if ( !isDefined( self.za_owned_skill_ids ) )
	{
		return false;
	}
	return isDefined( self.za_owned_skill_ids[ "" + skillId ] ) && self.za_owned_skill_ids[ "" + skillId ];
}

// Re-applies all owned skill modifiers and profile perks after ClientSpawn clears them.
reapply_skills_and_perks()
{
	self maps\mp\gametypes\_zarena_laststand::grant_downed_ability( self );
	self apply_profile_perks();
	if ( !isDefined( self.za_skills ) )
	{
		return;
	}
	for ( i = 0; i < self.za_skills.size; i++ )
	{
		id = self.za_skills[ i ];
		if ( isDefined( id ) && id > 0 )
		{
			self setZarenaSkill( id, i, 0 );
			self apply_skill_stat_effect( id );
		}
	}
	self publish_skill_slots();
}

apply_profile_perks()
{
	self.za_revive_rate = 1.0;
	if ( isDefined( self.isbot ) && self.isbot )
	{
		return;
	}
	bag = 0;
	if ( isDefined( self.zarena_backpack_bag ) )
	{
		bag = self.zarena_backpack_bag;
	}
	for ( slot = 0; slot < 6; slot++ )
	{
		perkName = self codol_getLoadoutPerk( bag, slot );
		if ( !isDefined( perkName ) || perkName == "" || perkName == "none" || perkName == "specialty_pistoldeath" )
		{
			continue;
		}
		self setPerk( perkName );
		proName = tableLookup( "mp/coPerkStatsTable.csv", 1, perkName, 6 );
		if ( isDefined( proName ) && proName != "" && proName != "none" && proName != "specialty_pistoldeath" )
		{
			self setPerk( proName );
		}
	}
	reviveVal = self getSelectedPerkModifierValue( "modReviveRate" );
	if ( isDefined( reviveVal ) && reviveVal > 0 )
	{
		self.za_revive_rate = reviveVal;
	}
}

branch_base_id( branch )
{
	if ( branch == 1 )
	{
		return 100;
	}
	if ( branch == 2 )
	{
		return 200;
	}
	if ( branch == 3 )
	{
		return 300;
	}
	if ( branch == 4 )
	{
		return 400;
	}
	return 0;
}

skill_label_for_id( id )
{
	if ( id == 1 ) return "Reactive Armor";
	if ( id == 2 ) return "Heavy Strikes";
	if ( id == 3 ) return "Shock Aura";
	if ( id == 4 ) return "Taunt Presence";
	if ( id == 5 ) return "Tactical Supply";
	if ( id == 6 ) return "Elite Guard";
	if ( id == 7 ) return "Aegis Shield (Ult)";
	if ( id == 101 ) return "Combat Medic";
	if ( id == 102 ) return "Squad Inspire";
	if ( id == 103 ) return "Suppressing Aura";
	if ( id == 104 ) return "Fleet Footwork";
	if ( id == 105 ) return "Rapid Recovery";
	if ( id == 106 ) return "Instant Revive";
	if ( id == 107 ) return "Mass Revival (Ult)";
	return skill_label_offense( id );
}

skill_label_offense( id )
{
	if ( id == 201 ) return "Precision Eye";
	if ( id == 202 ) return "Piercing Round";
	if ( id == 203 ) return "Steady Hands";
	if ( id == 204 ) return "Fast Handling";
	if ( id == 205 ) return "Marksman Edge";
	if ( id == 206 ) return "Critical Focus";
	if ( id == 207 ) return "Quad Damage (Ult)";
	if ( id == 301 ) return "Concussive Shot";
	if ( id == 302 ) return "Blast Stockpile";
	if ( id == 303 ) return "Frag Resupply";
	if ( id == 304 ) return "Shrapnel Rounds";
	if ( id == 305 ) return "Heavy Ordnance";
	if ( id == 306 ) return "Chain Detonation";
	if ( id == 307 ) return "Carpet Barrage (Ult)";
	return skill_label_gambler( id );
}

skill_label_gambler( id )
{
	if ( id == 401 ) return "Ramming Sprint";
	if ( id == 402 ) return "Flaming Melee";
	if ( id == 403 ) return "Lucky Draw";
	if ( id == 404 ) return "Static Finisher";
	if ( id == 405 ) return "Blinding Counter";
	if ( id == 406 ) return "Gun Loan";
	if ( id == 407 ) return "BlastWard";
	if ( id == 408 ) return "Frost Immunity";
	return "Talent " + id;
}

grant_skill( slot, skillId, label )
{
	if ( slot < 0 || slot >= 7 )
	{
		return;
	}
	self init_player_skills();
	self.za_skills[ slot ] = skillId;
	self.za_owned_skill_ids[ "" + skillId ] = true;
	self setZarenaSkill( skillId, slot, 0 );
	self apply_skill_stat_effect( skillId );
	self publish_skill_slots();
	maps\mp\gametypes\_zarena_hud::play_skill_fx( self.origin );
	if ( isDefined( label ) && label != "" )
	{
		self iprintlnbold( "Skill Unlocked: " + label );
	}
}

apply_skill_stat_effect( id )
{
	if ( id == 104 )
	{
		self.za_speed_scale = 1.10;
		if ( za_is_coliseum() )
		{
			self.za_speed_scale = 1.30;
		}
		self setMoveSpeedScale( self.za_speed_scale );
	}
	else if ( id == 106 )
	{
		self.za_instant_revive = true;
	}
	else if ( id == 203 )
	{
		scale = 80;
		if ( za_is_coliseum() )
		{
			scale = 60;
		}
		self player_recoilScaleOn( scale );
	}
	else if ( id == 3 )
	{
		self thread maps\mp\gametypes\_zarena_skill_procs::tank_aura_loop();
	}
	else if ( id == 5 )
	{
		self thread maps\mp\gametypes\_zarena_skill_procs::resupply_offhand_loop( 2, 12.0 );
	}
	else if ( id == 303 )
	{
		self thread maps\mp\gametypes\_zarena_skill_procs::resupply_offhand_loop( 0, 20.0 );
	}
	else if ( id == 401 )
	{
		self thread maps\mp\gametypes\_zarena_skill_procs::gambler_sprint_knockback_loop();
	}
	else if ( id == 406 )
	{
		self thread maps\mp\gametypes\_zarena_skill_procs::gambler_gun_loan_loop();
	}
}

encode_skill_stream( player )
{
	if ( !isDefined( player ) || !isPlayer( player ) )
	{
		return "";
	}
	c = player getEntityNumber();
	if ( c < 0 || c > 3 || !isDefined( player.za_skills ) )
	{
		return "";
	}
	stream = "" + c + "1";
	for ( i = 0; i < player.za_skills.size; i++ )
	{
		id = player.za_skills[ i ];
		if ( isDefined( id ) && id > 0 )
		{
			hundreds = int( id / 100 );
			stream = stream + hundreds + ( id - hundreds * 100 );
		}
	}
	return stream;
}

publish_skill_slots()
{
	players = za_get_players();
	used = [];
	for ( i = 0; i < players.size; i++ )
	{
		player = players[ i ];
		if ( !isDefined( player ) )
		{
			continue;
		}
		c = player getEntityNumber();
		if ( c < 0 || c > 3 )
		{
			continue;
		}
		slot = c + 1;
		used[ used.size ] = slot;
		maps\mp\gametypes\_zarena_waves::set_dvar( "ui_zarena_skill_list_" + slot, encode_skill_stream( player ) );
	}
	for ( slot = 1; slot <= 4; slot++ )
	{
		if ( !list_contains_int( used, slot ) )
		{
			maps\mp\gametypes\_zarena_waves::set_dvar( "ui_zarena_skill_list_" + slot, "" );
		}
	}
}

list_contains_int( list, value )
{
	for ( i = 0; i < list.size; i++ )
	{
		if ( list[ i ] == value )
		{
			return true;
		}
	}
	return false;
}

is_skill_wave( clearedWave )
{
	waves = maps\mp\gametypes\_zarena_hooks::hook_skill_waves();
	return list_contains_int( waves, clearedWave );
}

rank_for_skill_wave( clearedWave )
{
	waves = maps\mp\gametypes\_zarena_hooks::hook_skill_waves();
	for ( i = 0; i < waves.size; i++ )
	{
		if ( waves[ i ] == clearedWave )
		{
			return i;
		}
	}
	return -1;
}

award_wave_skills( clearedWave )
{
	rank = rank_for_skill_wave( clearedWave );
	if ( rank < 0 )
	{
		return;
	}
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		players[ i ] grant_rank_for_bag( rank );
	}
}

grant_rank_for_bag( rank )
{
	if ( rank < 0 || rank >= 7 )
	{
		return;
	}
	self init_player_skills();
	if ( isDefined( self.za_skills[ rank ] ) && self.za_skills[ rank ] > 0 )
	{
		return;
	}
	self.za_pending_skill_rank = rank;
	self.za_skill_level = rank + 1;
	if ( isDefined( self.isbot ) && self.isbot )
	{
		bag = 0;
		if ( isDefined( self.zarena_backpack_bag ) )
		{
			bag = self.zarena_backpack_bag;
		}
		id = branch_base_id( bag % 4 ) + rank + 1;
		self grant_skill( rank, id, skill_label_for_id( id ) );
		return;
	}
	self openMenuNoMouse( "zombiearena_levelup" );
}

handle_levelup_response( response )
{
	rank = self.za_skill_level - 1;
	if ( isDefined( self.za_pending_skill_rank ) )
	{
		rank = self.za_pending_skill_rank;
	}
	if ( rank < 0 || rank >= 7 )
	{
		return;
	}
	numId = int( response );
	if ( numId >= 1 && numId <= 408 && "" + numId == response )
	{
		self.za_pending_skill_rank = undefined;
		self grant_skill( rank, numId, skill_label_for_id( numId ) );
		self closeMenu( "zombiearena_levelup" );
		return;
	}
	branch = resolve_branch_from_response( response );
	if ( branch < 0 )
	{
		return;
	}
	id = branch_base_id( branch ) + rank + 1;
	self.za_pending_skill_rank = undefined;
	self grant_skill( rank, id, skill_label_for_id( id ) );
	self closeMenu( "zombiearena_levelup" );
}

resolve_branch_from_response( response )
{
	if ( response == "tank" || response == "0" ) return 0;
	if ( response == "support" || response == "1" ) return 1;
	if ( response == "sniper" || response == "2" ) return 2;
	if ( response == "rampager" || response == "3" ) return 3;
	if ( response == "35" ) return int_or_zero_local( self.zarena_backpack_bag ) % 4;
	return -1;
}

int_or_zero_local( val )
{
	if ( !isDefined( val ) ) return 0;
	return int( val );
}

print_talent_summary( player, target )
{
	if ( !isDefined( target ) || !isDefined( target.za_skills ) )
	{
		return;
	}
	line = target.name + ": ";
	count = 0;
	for ( i = 0; i < target.za_skills.size; i++ )
	{
		id = target.za_skills[ i ];
		if ( isDefined( id ) && id > 0 )
		{
			if ( count > 0 )
			{
				line = line + ", ";
			}
			line = line + skill_label_for_id( id );
			count = count + 1;
		}
	}
	if ( count == 0 )
	{
		line = line + "none";
	}
	player iprintln( line );
}
