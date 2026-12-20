// Clean-room Zarena 7-slot skill wire integration and wave milestone upgrades.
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
}

grant_skill( slot, skillId, label )
{
	if ( slot < 0 || slot >= 7 )
	{
		return;
	}
	if ( !isDefined( self.za_skills ) )
	{
		self.za_skills = [];
		for ( i = 0; i < 7; i++ )
		{
			self.za_skills[ i ] = 0;
		}
	}
	self.za_skills[ slot ] = skillId;
	self setZarenaSkill( skillId, slot, 0 );
	self publish_skill_slots();
	maps\mp\gametypes\_zarena_hud::play_skill_fx( self.origin );
	if ( isDefined( label ) && label != "" )
	{
		self iprintlnbold( "Skill Unlocked: " + label );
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
		taken = false;
		for ( j = 0; j < used.size; j++ )
		{
			if ( used[ j ] == slot )
			{
				taken = true;
			}
		}
		if ( !taken )
		{
			maps\mp\gametypes\_zarena_waves::set_dvar( "ui_zarena_skill_list_" + slot, "" );
		}
	}
}

award_wave_skills( clearedWave )
{
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		p init_skill_award( clearedWave );
	}
}

init_skill_award( clearedWave )
{
	if ( !isDefined( self.za_skill_level ) )
	{
		self.za_skill_level = 0;
	}
	if ( clearedWave <= self.za_skill_level )
	{
		return;
	}
	self.za_skill_level = clearedWave;
	if ( clearedWave == 1 )
	{
		self grant_skill( 0, 101, "Vitality Boost" );
		self.maxhealth = 150;
		self.health = self.maxhealth;
	}
	else if ( clearedWave == 2 )
	{
		self grant_skill( 1, 102, "Rapid Reload" );
		self setAbilityModifier( "modReloadSpeedScale" );
		self setAbilityModifierValue( "modReloadSpeedScale", 2 );
	}
	else if ( clearedWave == 3 )
	{
		self grant_skill( 2, 103, "Heavy Rounds" );
	}
	else if ( clearedWave == 4 )
	{
		self grant_skill( 3, 104, "Combat Mobility" );
	}
	else if ( clearedWave == 5 )
	{
		self grant_skill( 4, 105, "Team Field Medic" );
		self thread team_heal_aura();
	}
	else if ( clearedWave == 6 )
	{
		self grant_skill( 5, 106, "Squad Overdrive" );
		self setAbilityModifier( "modRateOfFire" );
		self setAbilityModifierValue( "modRateOfFire", 1.33 );
		self grant_skill( 6, 107, "Apex Survivor" );
		self.maxhealth = 200;
		self.health = self.maxhealth;
	}
}

team_heal_aura()
{
	self endon( "disconnect" );
	level endon( "zarena_end_game" );
	for ( ;; )
	{
		wait( 4.0 );
		if ( !isAlive( self ) || ( isDefined( self.za_downed ) && self.za_downed ) )
		{
			continue;
		}
		self heal_nearby_allies();
	}
}

heal_nearby_allies()
{
	players = za_get_alive_players();
	for ( i = 0; i < players.size; i++ )
	{
		t = players[ i ];
		if ( distanceSquared( self.origin, t.origin ) > 90000 || t.health >= t.maxhealth )
		{
			continue;
		}
		newHp = t.health + 10;
		if ( newHp > t.maxhealth )
		{
			newHp = t.maxhealth;
		}
		t.health = newHp;
	}
}
