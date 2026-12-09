// Clean-room multiplayer battlechatter controller.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.isTeamSpeaking[ "allies" ] = false;
	level.isTeamSpeaking[ "axis" ] = false;
	level.speakers[ "allies" ] = [];
	level.speakers[ "axis" ] = [];
	level.bcSounds = [];
	level.bcSounds[ "reload" ] = "inform_reloading_generic";
	level.bcSounds[ "frag_out" ] = "inform_attack_grenade";
	level.bcSounds[ "flash_out" ] = "inform_attack_flashbang";
	level.bcSounds[ "smoke_out" ] = "inform_attack_smoke";
	level.bcSounds[ "conc_out" ] = "inform_attack_stun";
	level.bcSounds[ "c4_plant" ] = "inform_attack_threwc4";
	level.bcSounds[ "claymore_plant" ] = "inform_plant_claymore";
	level.bcSounds[ "kill" ] = "inform_killfirm_infantry";
	level.bcSounds[ "casualty" ] = "inform_casualty_generic";
}

sayLocalSoundDelayed( player, soundType, delay )
{
	if ( !isDefined( player ) || !isAlive( player ) )
		return;
	if ( !isDefined( level.bcSounds[ soundType ] ) )
		return;

	player endon( "death" );
	player endon( "disconnect" );

	if ( isDefined( delay ) && delay > 0 )
		wait( delay );

	team = player.pers[ "team" ];
	if ( !isDefined( team ) || ( team != "allies" && team != "axis" ) )
		return;
	if ( !isDefined( game[ "voice" ] ) || !isDefined( game[ "voice" ][ team ] ) )
		return;

	player playSoundToTeam( game[ "voice" ][ team ] + level.bcSounds[ soundType ], team );
}

onKillstreakUsed( killstreak, team )
{
}
