// SPDX-License-Identifier: AGPL-3.0-or-later

wavePlayerCount()
{
	count = 0;
	foreach ( player in level.players )
		if ( isDefined( player.survival_cash ) )
			count++;
	return int( max( 1, min( 6, count ) ) );
}

initMapRoster()
{
	level.survival_endless_map_roster = [];
	for ( row = 0; row < level.survival_wave_count; row++ )
	{
		specialists = [];
		foreach ( type in maps\mp\gametypes\_survival::waveSpecialists( level.survival_map_wave_table, "" + row ) )
		{
			switch ( type )
			{
			case "wolf_reg":
			case "wolf_splode":
				level.survival_endless_wolves = true;
				break;
			case "sniper":
			case "stormtrooper":
			case "chemical":
			case "hazmat":
			case "riotshield":
			case "jug_riotshield":
				specialists[specialists.size] = type;
				break;
			}
		}
		level.survival_endless_map_roster[row] = specialists;
	}
}

canine( explosive )
{
	if ( isDefined( level.survival_endless_wolves ) )
	{
		if ( explosive )
			return "wolf_splode";
		return "wolf_reg";
	}
	if ( explosive )
		return "dog_splode";
	return "dog_reg";
}

applyMapRoster( wave, roster, regularHeavySlot )
{
	// Repeat the signed specialist schedule within the existing ground budget.
	specialists = level.survival_endless_map_roster[( wave - 1 ) % level.survival_wave_count];
	slot = 3;
	foreach ( type in specialists )
	{
		if ( type == "jug_riotshield" && isDefined( regularHeavySlot ) )
		{
			roster[regularHeavySlot] = type;
			regularHeavySlot = undefined;
			continue;
		}
		while ( slot < roster.size && roster[slot] != "hardened" && roster[slot] != "elite" &&
			roster[slot] != "veteran" && roster[slot] != "easy" )
			slot++;
		if ( slot >= roster.size )
			break;
		roster[slot] = type;
		slot += 3;
	}
	return roster;
}

groundRoster( wave, players )
{
	tail = wave % 10;
	base = min( 112, 40 + 8 * int( ( wave - 21 ) / 10 ) );
	if ( !level.coop_survival_plus )
		base *= 1.25;
	count = int( base * ( players + 2 ) / 4.0 + 0.5 );
	dogs = 0;
	if ( tail == 6 )
		count = int( count * 0.45 + 0.5 );
	else if ( tail == 8 )
	{
		count = int( count * 0.85 + 0.5 );
		dogs = int( count * 0.25 + 0.5 );
	}

	roster = [];
	regularHeavySlot = undefined;
	regularCanine = canine( false );
	explosiveCanine = canine( true );
	for ( i = 0; i < count; i++ )
	{
		type = "hardened";
		if ( tail == 6 )
			type = regularCanine;
		else if ( i < dogs )
			type = explosiveCanine;
		else if ( ( tail == 0 || tail == 7 ) && i == 2 )
		{
			type = "jug_regular";
			regularHeavySlot = i;
		}
		else if ( ( tail == 0 || tail == 7 ) && i == 10 )
			type = "jug_explosive";
		else if ( ( tail == 5 || tail == 7 || tail == 9 ) && i % 12 == 5 )
			type = "martyrdom";
		else if ( ( tail == 5 || tail == 7 || tail == 9 ) && i % 12 == 9 )
			type = "armored";
		else if ( wave >= 31 && tail == 1 )
			type = "easy";
		else if ( tail != 1 && i % 4 == 0 )
			type = "elite";
		else if ( !isDefined( level.survival_endless_map_roster ) && ( tail == 5 || tail == 0 ) && i % 8 == 3 )
			type = "sniper";
		else if ( wave >= 31 && tail != 1 && i % 2 == 1 )
			type = "veteran";
		roster[i] = type;
	}
	if ( isDefined( level.survival_endless_map_roster ) )
		return applyMapRoster( wave, roster, regularHeavySlot );
	return roster;
}

scaleHealth( wave, type )
{
	health = 100 + 18 * min( wave - 14, 14 ) + 8 * max( wave - 28, 0 ) + 20 * max( wave - 90, 0 );
	growth = health - 208; // Baseline at the end of the Hero roster, wave 20.
	if ( maps\mp\gametypes\_survival::isCanine( type ) )
		health = self.health + min( 60, growth * 0.08 );
	else if ( getSubStr( type, 0, 4 ) == "jug_" || type == "gs_kingpin" )
		health = self.health + growth * 0.85;
	else if ( type == "chopper" || type == "missile_chopper" || type == "bunkerbuster_chopper" || type == "transport" )
		health = self.health + growth * 0.75;
	else if ( getSubStr( type, 0, 3 ) == "gs_" )
		health = self.health + growth;
	else if ( wave == 21 && type == "hardened" )
		health *= 0.6;
	else if ( type == "easy" )
		health *= 0.65;
	else if ( type == "veteran" )
		health *= 1.35;
	self.health = int( health + 0.5 );
	self.maxhealth = self.health;
}

airRoster( wave )
{
	tail = wave % 10;
	count = 0;
	if ( tail == 0 || tail == 3 )
		count = 2;
	else if ( tail == 5 )
		count = 3 + int( wave >= 35 );
	else if ( tail == 2 || tail == 7 || tail == 9 )
		count = 1;
	roster = [];
	for ( i = 0; i < count; i++ )
	{
		type = "chopper";
		if ( i == 0 && ( tail == 5 || tail == 0 ) )
			type = "missile_chopper";
		roster[i] = type;
	}
	return roster;
}

announce( airCount, dog, transport, heavy )
{
	level endon( "survival_over" );
	voices = [];
	if ( isDefined( dog ) )
		voices[voices.size] = "so_hq_enemy_intel_" + dog;
	if ( airCount > 0 )
	{
		alias = "so_hq_boss_intel_chopper";
		if ( airCount > 1 )
			alias = "so_hq_boss_intel_chopper_many";
		voices[voices.size] = alias;
	}
	if ( heavy )
		voices[voices.size] = "so_hq_enemy_intel_boss_transport_many";
	else if ( transport )
		voices[voices.size] = "so_hq_enemy_intel_boss_transport";
	for ( index = 0; index < voices.size; index++ )
	{
		alias = voices[index];
		maps\mp\gametypes\_survival::announce( alias );
		if ( index + 1 < voices.size )
		{
			length = int( tableLookup( "sound/soundlength.csv", 0, alias, 1 ) );
			if ( length <= 0 )
				length = 4500;
			wait( ( length + 250 ) / 1000.0 );
		}
	}
}

countdownTime( cleared )
{
	if ( cleared >= 45 )
		return 30000;
	if ( cleared >= 35 )
		return 24000;
	if ( cleared >= 25 )
		return 19000;
	return 14000;
}

setupTime( cleared )
{
	// The clear sequence already spends three seconds settling the wave.
	if ( cleared >= 45 )
		return 40000;
	return 11000 + countdownTime( cleared );
}
