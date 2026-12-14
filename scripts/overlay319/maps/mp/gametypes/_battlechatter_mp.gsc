// Clean-room multiplayer battlechatter controller.
// SPDX-License-Identifier: AGPL-3.0-or-later

#include common_scripts\utility;
#include maps\mp\_utility;

init()
{
	level.isTeamSpeaking[ "allies" ] = false;
	level.isTeamSpeaking[ "axis" ] = false;
	level.speakers[ "allies" ] = [];
	level.speakers[ "axis" ] = [];

	// Sound suffixes verified against 3.19 NCS (uk_{m,f}{1,2}_*, ab_{m,f}{1,2}_*).
	level.bcSounds = [];
	level.bcSounds[ "reload" ] = "inform_reloading_generic";
	level.bcSounds[ "frag_out" ] = "inform_attack_grenade";
	level.bcSounds[ "flash_out" ] = "inform_attack_flashbang";
	level.bcSounds[ "smoke_out" ] = "inform_attack_smoke";
	level.bcSounds[ "conc_out" ] = "inform_attack_stun";
	level.bcSounds[ "c4_plant" ] = "inform_attack_thwc4";
	level.bcSounds[ "claymore_plant" ] = "inform_plant_claymore";
	level.bcSounds[ "kill" ] = "inform_killfirm_infantry";
	level.bcSounds[ "casualty" ] = "reaction_casualty_generic";

	level thread watchPlayerConnect();
}

watchPlayerConnect()
{
	for ( ;; )
	{
		level waittill( "connected", player );
		player thread watchPlayerSpawn();
	}
}

watchPlayerSpawn()
{
	self endon( "disconnect" );

	for ( ;; )
	{
		self waittill( "spawned_player" );

		if ( level.splitscreen )
			continue;

		self thread trackClaymores();
		self thread trackReloads();
		self thread trackGrenades();
	}
}

trackClaymores()
{
	self endon( "death" );
	self endon( "disconnect" );

	for ( ;; )
	{
		self waittill( "begin_firing" );
		if ( maps\mp\gametypes\_weapons::equipmentFamily( self getCurrentWeapon() ) == "claymore_mp" )
			level thread sayLocalSound( self, "claymore_plant" );
	}
}

trackReloads()
{
	self endon( "death" );
	self endon( "disconnect" );

	for ( ;; )
	{
		self waittill( "reload_start" );
		level thread sayLocalSound( self, "reload" );
	}
}

trackGrenades()
{
	self endon( "death" );
	self endon( "disconnect" );

	for ( ;; )
	{
		self waittill( "grenade_fire", grenade, weaponName );
		family = maps\mp\gametypes\_weapons::equipmentFamily( weaponName );

		if ( family == "frag_grenade_mp" || family == "semtex_mp" )
			level thread sayLocalSound( self, "frag_out" );
		else if ( family == "flash_grenade_mp" )
			level thread sayLocalSound( self, "flash_out" );
		else if ( family == "concussion_grenade_mp" )
			level thread sayLocalSound( self, "conc_out" );
		else if ( family == "smoke_grenade_mp" )
			level thread sayLocalSound( self, "smoke_out" );
		else if ( family == "c4_mp" )
			level thread sayLocalSound( self, "c4_plant" );
	}
}

sayLocalSoundDelayed( player, soundType, delay )
{
	if ( !isDefined( player ) || !isAlive( player ) )
		return;

	player endon( "death" );
	player endon( "disconnect" );

	if ( isDefined( delay ) && delay > 0 )
		wait( delay );

	sayLocalSound( player, soundType );
}

sayLocalSound( player, soundType )
{
	if ( !isDefined( player ) || !isAlive( player ) )
		return;
	if ( !isDefined( level.bcSounds[ soundType ] ) )
		return;

	player endon( "death" );
	player endon( "disconnect" );

	team = player.pers[ "team" ];
	if ( !isDefined( team ) || ( team != "allies" && team != "axis" ) )
		return;

	if ( hasNearbySpeaker( player, team ) )
		return;

	// CoDOL player battlechatter aliases include gender + voice index (e.g. UK_M1_).
	prefix = maps\mp\gametypes\_teams::getPlayerVoicePrefix( player );
	soundAlias = prefix + level.bcSounds[ soundType ];
	player thread emitChatterLine( soundAlias, team );
}

emitChatterLine( soundAlias, team )
{
	level registerSpeaker( self, team );
	self playSoundToTeam( soundAlias, team, self );
	self thread releaseChatterTimer( soundAlias );
	self waittill_any( soundAlias, "death", "disconnect" );
	level unregisterSpeaker( self, team );
}

releaseChatterTimer( soundAlias )
{
	self endon( "death" );
	self endon( "disconnect" );

	wait( 2.0 );
	self notify( soundAlias );
}

hasNearbySpeaker( player, team )
{
	maxDistSq = 1000 * 1000;
	speakers = level.speakers[ team ];

	for ( i = 0; i < speakers.size; i++ )
	{
		teammate = speakers[ i ];
		if ( !isDefined( teammate ) )
			continue;
		if ( teammate == player )
			return true;
		if ( distancesquared( teammate.origin, player.origin ) < maxDistSq )
			return true;
	}

	return false;
}

registerSpeaker( player, team )
{
	level.speakers[ team ][ level.speakers[ team ].size ] = player;
}

unregisterSpeaker( player, team )
{
	remaining = [];
	speakers = level.speakers[ team ];

	for ( i = 0; i < speakers.size; i++ )
	{
		if ( !isDefined( speakers[ i ] ) || speakers[ i ] == player )
			continue;
		remaining[ remaining.size ] = speakers[ i ];
	}

	level.speakers[ team ] = remaining;
}

onKillstreakUsed( killstreak, team )
{
}
