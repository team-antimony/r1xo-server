// Clean-room Zarena 7-slot skill wire integration (HudZombieArena sub_717960).
// SPDX-License-Identifier: AGPL-3.0-or-later

#include maps\mp\gametypes\_zarena_util;

init_player_skills()
{
	self.za_skills = [];
	for ( slot = 0; slot < 7; slot++ )
	{
		self.za_skills[ slot ] = 0;
		self setZarenaSkill( 0, slot, 0 );
	}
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
	}
	self.za_skills[ slot ] = skillId;
	self setZarenaSkill( skillId, slot, 0 );
	maps\mp\gametypes\_zarena_hud::play_skill_fx( self.origin );
	if ( isDefined( label ) && label != "" )
	{
		self iprintlnbold( "Skill Unlocked: " + label );
	}
}

award_wave_skills( clearedWave )
{
	players = za_get_players();
	for ( i = 0; i < players.size; i++ )
	{
		p = players[ i ];
		// NOTE: skill IDs 101..107 are placeholder non-zero wire IDs pending
		// extraction of retail 3.19 HudZombieArena skill icon mapping.
		if ( clearedWave == 1 )
		{
			p grant_skill( 0, 101, "Vitality Boost" );
			p.maxhealth = 150;
			p.health = 150;
		}
		else if ( clearedWave == 2 )
		{
			p grant_skill( 1, 102, "Rapid Reload" );
			p setPerk( "specialty_fastreload" );
		}
		else if ( clearedWave == 3 )
		{
			p grant_skill( 2, 103, "Heavy Rounds" );
			p setPerk( "specialty_bulletdamage" );
		}
		else if ( clearedWave == 4 )
		{
			p grant_skill( 3, 104, "Combat Mobility" );
			p setPerk( "specialty_marathon" );
		}
		else if ( clearedWave == 5 )
		{
			p grant_skill( 4, 105, "Team Field Medic" );
			p thread team_heal_aura();
		}
		else if ( clearedWave == 6 )
		{
			p grant_skill( 5, 106, "Squad Overdrive" );
			p setPerk( "specialty_rof" );
			p grant_skill( 6, 107, "Apex Survivor" );
			p.maxhealth = 200;
			p.health = 200;
		}
	}
}

team_heal_aura()
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	for ( ;; )
	{
		wait 4.0;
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
