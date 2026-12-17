// Armor locker (3.19 catalogue rows 25 "locker" and 29 "armor_locker").
// The reward places a wearable-armor pack in front of the owner. The server
// has no native armor pool, so the pack grants the existing body-armor perk
// until that player dies or the pack ends.
//
// Independent overlay implementation from the catalogue row and observed
// placement behavior; no external script source.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include common_scripts\utility;
#include maps\mp\_utility;

init()
{
	if ( !codol_isWeaponMounted( "killstreak_locker_mp" ) )
		return;
	level.armorLockerModel = "com_plasticcase_friendly";
	if ( codol_isModelMounted( "survival_armor_drop" ) )
		level.armorLockerModel = "survival_armor_drop";
	precacheModel( level.armorLockerModel );
	precacheString( &"SDP_AMMO_LOCKER_HINT" );
	setDvarIfUninitialized( "scr_armorLockerSeconds", 90 );
	level.killstreakFuncs["armor_locker"] = ::tryUseArmorLocker;
	level.killstreakFuncs["locker"] = ::tryUseArmorLocker;
}

tryUseArmorLocker( lifeId )
{
	if ( !isAlive( self ) || !self isOnGround() || level.gameEnded )
		return false;

	forward = anglesToForward( ( 0, self.angles[1], 0 ) );
	target = self.origin + forward * 64;
	path = bulletTrace( self.origin + ( 0, 0, 24 ), target + ( 0, 0, 24 ), false, self );
	if ( path["fraction"] < 1 )
		return false;
	ground = bulletTrace( target + ( 0, 0, 24 ), target - ( 0, 0, 64 ), false, self );
	if ( ground["fraction"] >= 1 || ground["normal"][2] < 0.7 )
		return false;

	seconds = getDvarInt( "scr_armorLockerSeconds" );
	if ( seconds <= 0 )
		seconds = 90;

	pack = spawn( "script_model", ground["position"] + ( 0, 0, 2 ) );
	pack setModel( level.armorLockerModel );
	pack.angles = ( 0, self.angles[1], 0 );
	pack.owner = self;
	pack.team = self.pers["team"];
	pack.claimed = [];
	pack setCursorHint( "HINT_NOICON" );
	pack setHintString( &"SDP_AMMO_LOCKER_HINT" );
	if ( level.teamBased )
	{
		pack maps\mp\_utility::makeTeamUsable( pack.team );
	}
	else
	{
		pack makeUsable();
		foreach ( player in level.players )
		{
			if ( player == self )
				pack enablePlayerUse( player );
			else
				pack disablePlayerUse( player );
		}
	}
	pack thread watchArmorPickup();
	pack thread expireLocker( seconds );
	pack thread expireLockerOnGameEnd();
	self thread watchLockerOwner( pack );
	return true;
}

watchArmorPickup()
{
	self endon( "death" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isPlayer( player ) || !isAlive( player ) )
			continue;
		if ( player != self.owner && ( !level.teamBased || !isDefined( player.pers["team"] ) || player.pers["team"] != self.team ) )
			continue;
		slot = player getEntityNumber();
		if ( isDefined( player.spawnTime ) && isDefined( self.claimed[slot] ) && self.claimed[slot] == player.spawnTime )
			continue;
		if ( player _hasPerk( "specialty_armorvest" ) )
			continue;
		if ( isDefined( player.spawnTime ) )
			self.claimed[slot] = player.spawnTime;
		player _setPerk( "specialty_armorvest" );
		player playLocalSound( "scavenger_pack_pickup" );
		player thread dropArmorOnDeath();
	}
}

dropArmorOnDeath()
{
	self notify( "armor_locker_watch" );
	self endon( "armor_locker_watch" );
	self endon( "disconnect" );
	self waittill_any( "death", "joined_team", "joined_spectators" );
	if ( !( isDefined( self.isJuggernaut ) && self.isJuggernaut ) )
		self _unsetPerk( "specialty_armorvest" );
}

expireLocker( seconds )
{
	self endon( "death" );
	level endon( "game_ended" );
	wait seconds;
	self disposeLocker();
}

expireLockerOnGameEnd()
{
	self endon( "death" );
	level waittill( "game_ended" );
	self disposeLocker();
}

watchLockerOwner( pack )
{
	pack endon( "death" );
	self waittill_any( "death", "disconnect", "joined_team", "joined_spectators" );
	pack disposeLocker();
}

disposeLocker()
{
	if ( isDefined( self.r1Removed ) )
		return;
	self.r1Removed = true;
	self makeUnusable();
	self delete();
}
