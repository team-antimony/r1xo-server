// Armor locker (3.19 catalogue rows 25 "locker" and 29 "armor_locker", activation weapon killstreak_locker_mp in
// common_gametype_mp; KILLSTREAKS_ARMOR_LOCKER_DESC "place a pack of wearable body armour").
//
// Placement and pickup follow Ember Forge's _armor_locker.gsc (native-scripts.zip, project licence
// LicenseRef-CODOL-Ember-NonCommercial-1.0, attribution kept): the pack (3.19 survival_armor_drop) is put on the ground
// in front of the owner; the owner and teammates hold Use on it once per life (SDP_AMMO_LOCKER_HINT). EF grants armour
// points through its native codol_setarmor; this server has no armour pool, so the pack grants the server's own body
// armour perk instead (specialty_armorvest, bullet damage x level.armorVestMod, what the juggernaut wears) until death.
// The pack lasts scr_armorLockerSeconds (90) or until its owner dies. "locker" (row 25, no name of its own) runs
// the same handler.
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

	pack = spawn( "script_model", ground["position"] + ( 0, 0, 2 ) );
	pack setModel( level.armorLockerModel );
	pack.angles = ( 0, self.angles[1], 0 );
	pack.owner = self;
	pack.team = self.pers["team"];
	pack.claimed = [];
	pack setCursorHint( "HINT_NOICON" );
	pack setHintString( &"SDP_AMMO_LOCKER_HINT" );
	pack makeUsable();
	pack thread armorLockerPickup();
	pack thread armorLockerLifetime( getDvarInt( "scr_armorLockerSeconds" ) );
	self thread armorLockerOwner( pack );
	return true;
}

armorLockerPickup()
{
	self endon( "death" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( !isPlayer( player ) || !isAlive( player ) )
			continue;
		if ( player != self.owner && ( !level.teamBased || player.pers["team"] != self.team ) )
			continue;
		id = player getEntityNumber();
		if ( isDefined( self.claimed[id] ) && self.claimed[id] == player.spawnTime )
			continue;
		if ( player _hasPerk( "specialty_armorvest" ) )
			continue;
		self.claimed[id] = player.spawnTime;
		player _setPerk( "specialty_armorvest" );
		player playLocalSound( "scavenger_pack_pickup" );
		player thread armorLockerRemoveOnDeath();
	}
}

armorLockerRemoveOnDeath()
{
	self endon( "disconnect" );
	self waittill( "death" );
	if ( !( isDefined( self.isJuggernaut ) && self.isJuggernaut ) )
		self _unsetPerk( "specialty_armorvest" );
}

armorLockerLifetime( seconds )
{
	self endon( "death" );
	level endon( "game_ended" );
	wait seconds;
	self armorLockerRemove();
}

armorLockerOwner( pack )
{
	pack endon( "death" );
	self waittill_any( "death", "disconnect", "joined_team", "joined_spectators" );
	pack armorLockerRemove();
}

armorLockerRemove()
{
	if ( isDefined( self.r1Removed ) )
		return;
	self.r1Removed = true;
	self makeUnusable();
	self delete();
}
