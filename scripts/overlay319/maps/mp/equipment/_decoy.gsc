// Decoy Grenade (decoy_mp).
// Re-engineered from BO2 maps/mp/_decoy.gsc for CoDOL 3.19: simulates gunfire bursts
// and enemy minimap firing blips for 30s, then self-destructs.
#include maps\mp\_utility;
#include common_scripts\utility;

init()
{
	if ( isDefined( level.decoyGrenades ) )
		return;
	level.decoyGrenades = [];
	precacheShader( "compassping_enemyfiring" );
	setDvarIfUninitialized( "scr_decoyDuration", 30 );

	level.decoyFireSounds = [];
	level.decoyFireSounds[0] = "weap_ak47_fire_npc";
	level.decoyFireSounds[1] = "weap_m4_fire_npc";
	level.decoyFireSounds[2] = "weap_mp5_fire_npc";
	level.decoyFireSounds[3] = "weap_usp45_fire_npc";

	level thread onConnect();
}

onConnect()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		level waittill( "connected", player );
		player thread monitorUse();
	}
}

monitorUse()
{
	self notify( "codol_decoy_monitor" );
	self endon( "codol_decoy_monitor" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	for ( ;; )
	{
		self waittill( "grenade_fire", missile, weapon );
		if ( !isDefined( missile ) || !isDefined( weapon ) )
			continue;
		if ( maps\mp\gametypes\_weapons::equipmentFamily( weapon ) == "decoy_mp" )
			missile thread runDecoy( self );
	}
}

runDecoy( owner )
{
	self endon( "death" );
	level endon( "game_ended" );

	wait 1.0;
	if ( !isDefined( self ) || !isDefined( owner ) )
		return;

	duration = getDvarInt( "scr_decoyDuration" );
	if ( duration <= 0 )
		duration = 30;

	decoy = spawn( "script_origin", self.origin );
	decoy.owner = owner;
	decoy.team = owner.pers["team"];
	level.decoyGrenades[level.decoyGrenades.size] = decoy;

	soundAlias = level.decoyFireSounds[ randomInt( level.decoyFireSounds.size ) ];
	decoy thread decoyBurstLoop( self, soundAlias, duration );
	decoy thread decoyWatchMissile( self );
	owner thread decoyWatchOwner( decoy );
	level thread decoyWatchEnd( decoy );
}

decoyBurstLoop( missile, soundAlias, duration )
{
	self endon( "death" );
	level endon( "game_ended" );

	endTime = getTime() + duration * 1000;
	while ( getTime() < endTime && isDefined( self.owner ) && isDefined( missile ) )
	{
		if ( level.teamBased && self.owner.pers["team"] != self.team )
			break;
		if ( self.owner.sessionteam == "spectator" )
			break;

		self.origin = missile.origin;

		burstShots = randomIntRange( 3, 7 );
		enemyTeam = undefined;
		if ( level.teamBased )
			enemyTeam = level.otherTeam[ self.team ];

		for ( i = 0; i < burstShots; i++ )
		{
			if ( getTime() >= endTime || !isDefined( missile ) || !isDefined( self.owner ) )
				break;
			self playSound( soundAlias );
			level thread spawnDecoyBlip( self.origin, self.owner, enemyTeam );
			wait randomFloatRange( 0.08, 0.16 );
		}
		wait randomFloatRange( 0.8, 2.2 );
	}

	destroyDecoy( self );
}

spawnDecoyBlip( pos, owner, targetTeam )
{
	if ( level.teamBased )
	{
		if ( !isDefined( targetTeam ) )
			return;
		name = "decoy_" + getTime() + "_" + randomInt( 99999 );
		obj = maps\mp\gametypes\_objpoints::createTeamObjpoint( name, pos, targetTeam, "compassping_enemyfiring", 1.0, 1.0 );
		if ( !isDefined( obj ) )
			return;
		level waittill_any_timeout( 0.45, "game_ended" );
		if ( isDefined( obj ) )
			maps\mp\gametypes\_objpoints::deleteObjPoint( obj );
		return;
	}

	foreach ( player in level.players )
	{
		if ( !isDefined( player ) || player == owner || player.sessionteam == "spectator" )
			continue;
		player thread spawnDecoyClientBlip( pos );
	}
}

spawnDecoyClientBlip( pos )
{
	self endon( "disconnect" );
	elem = newClientHudElem( self );
	elem.x = pos[0];
	elem.y = pos[1];
	elem.z = pos[2];
	elem.alpha = 1.0;
	elem.archived = false;
	elem setShader( "compassping_enemyfiring", level.objPointSize, level.objPointSize );
	elem setWayPoint( true, true );
	level waittill_any_timeout( 0.45, "game_ended" );
	if ( isDefined( elem ) )
		elem destroy();
}

decoyWatchMissile( missile )
{
	self endon( "death" );
	if ( isDefined( missile ) )
		missile waittill( "death" );
	destroyDecoy( self );
}

decoyWatchOwner( decoy )
{
	decoy endon( "death" );
	self waittill_any( "disconnect", "joined_team", "joined_spectators" );
	destroyDecoy( decoy );
}

decoyWatchEnd( decoy )
{
	decoy endon( "death" );
	level waittill( "game_ended" );
	if ( isDefined( decoy ) )
		destroyDecoy( decoy );
}

destroyDecoy( decoy )
{
	if ( !isDefined( decoy ) || isDefined( decoy.r1Destroying ) )
		return;
	decoy.r1Destroying = true;
	level thread destroyDecoyDetached( decoy );
}

destroyDecoyDetached( decoy )
{
	if ( !isDefined( decoy ) )
		return;
	decoy notify( "death" );
	decoy delete();

	remaining = [];
	foreach ( item in level.decoyGrenades )
	{
		if ( isDefined( item ) )
			remaining[remaining.size] = item;
	}
	level.decoyGrenades = remaining;
}
