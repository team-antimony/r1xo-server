// Juggernaut (3.19 catalogue ids 23 juggernaut, 24 juggernaut_kingpin, 37 juggernaut_pro, 47 juggernaut_wargod;
// activation weapons killstreak_juggernaut_mp / _kingpin_mp / _mp_pro). 1.1.1.13 ships no handler for it, so the
// reward was owned but "not implemented".
//
// 3.19's own text says what it is: "heavy armour, a light machine gun and a Desert Eagle" (KILLSTREAKS_JUGGERNAUT_DESC).
// The structure follows the Ghosts / Advanced Warfare _juggernaut.gsc (IW6-GSC, S1X-GSC): swap the loadout, mark the
// player isJuggernaut, slow him to 0.8, give specialty_radarjuggernaut-style tracking, undo it all on death. The
// armour is the server's own specialty_armorvest perk -- _damage.gsc and _perks.gsc already treat it as the Juggernaut
// perk (bullet damage x level.armorVestMod, "hitjuggernaut" feedback), vip.gsc uses it the same way -- plus a bigger
// health pool.
//
// All four rows run this handler (getKillstreakBaseRef in _killstreaks.gsc).
#include common_scripts\utility;
#include maps\mp\_utility;

init()
{
	level.juggWeaponPrimary = "mg4juggernaut_mp";
	level.juggWeaponSecondary = "deserteagle_mp";

	if ( codol_isWeaponMounted( level.juggWeaponPrimary ) )
		precacheItem( level.juggWeaponPrimary );
	else
		level.juggWeaponPrimary = undefined;
	if ( codol_isWeaponMounted( level.juggWeaponSecondary ) )
		precacheItem( level.juggWeaponSecondary );
	else
		level.juggWeaponSecondary = undefined;

	// The 3.19 client names these through its own net-const model list; a model it cannot number is not drawn.
	level.juggModels = [];
	level.juggModels["allies"] = juggModelPair( "mp_fullbody_juggernaut_wargod_tf_s", "viewhands_juggernaut_ally_wargod_tf_s" );
	level.juggModels["axis"] = juggModelPair( "mp_fullbody_juggernaut_wargod_sc_s", "viewhands_juggernaut_ally_wargod_sc_s" );
	level.juggModelFallback = juggModelPair( "mp_fullbody_opforce_juggernaut", "viewhands_juggernaut_ally" );

	precacheString( &"SPLASHES_GOT_JUGGERNAUT_DESC" );

	// 3.19 rifle bullets are heavy (about 50 each before the perk's 0.75), so 300 fell in 8 hits; 500 takes about 13.
	setDvarIfUninitialized( "scr_juggernaut_health", 500 );
	setDvarIfUninitialized( "scr_juggernaut_speed", 80 );

	level.killstreakFuncs["juggernaut"] = ::tryUseJuggernaut;
}

// body and arms of one look; undefined unless both are mounted on the server
juggModelPair( body, arms )
{
	if ( !codol_isModelMounted( body ) || !codol_isModelMounted( arms ) )
		return undefined;

	precacheModel( body );
	precacheModel( arms );

	pair = [];
	pair["body"] = body;
	pair["arms"] = arms;
	return pair;
}

isJuggernautPlayer()
{
	return isDefined( self.isJuggernaut ) && self.isJuggernaut;
}

tryUseJuggernaut( lifeId )
{
	if ( !isAlive( self ) || level.gameEnded )
		return false;

	if ( !isDefined( level.juggWeaponPrimary ) && !isDefined( level.juggWeaponSecondary ) )
		return false;

	if ( self isJuggernautPlayer() || ( isDefined( self.r1JuggernautPending ) && self.r1JuggernautPending ) )
		return false;

	if ( self isUsingRemote() )
		return false;

	self.r1JuggernautPending = true;
	self thread juggPendingCleanup();
	self thread giveJuggernaut();
	return true;
}

juggPendingCleanup()
{
	self endon( "disconnect" );
	self endon( "jugg_equipped_local" );
	self waittill_any( "death", "joined_team", "joined_spectators" );
	self.r1JuggernautPending = undefined;
}

giveJuggernaut()
{
	self notify( "give_juggernaut" );
	self endon( "give_juggernaut" );
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "joined_team" );
	self endon( "joined_spectators" );
	level endon( "game_ended" );

	// let the activation weapon finish being consumed by the reward code first
	wait( 0.05 );

	self.r1JuggernautPending = undefined;
	self notify( "jugg_equipped_local" );
	self.isJuggernaut = true;

	// out of the old loadout, but not the streak items waiting on the d-pad
	foreach ( weapon in self getWeaponsListAll() )
	{
		if ( isKillstreakWeapon( weapon ) || ( isDefined( level.killstreakWeapons ) && isDefined( level.killstreakWeapons[ weapon ] ) ) )
			continue;
		self takeWeapon( weapon );
	}

	if ( isDefined( level.juggWeaponPrimary ) )
	{
		self giveWeapon( level.juggWeaponPrimary );
		self giveStartAmmo( level.juggWeaponPrimary );
		self.primaryWeapon = level.juggWeaponPrimary;
	}
	if ( isDefined( level.juggWeaponSecondary ) )
	{
		self giveWeapon( level.juggWeaponSecondary );
		self giveStartAmmo( level.juggWeaponSecondary );
		self.secondaryWeapon = level.juggWeaponSecondary;
	}
	if ( isDefined( level.juggWeaponPrimary ) )
		self thread juggRaisePrimary();

	self setJuggernautModel();

	juggHealth = getDvarInt( "scr_juggernaut_health" );
	if ( juggHealth <= 0 )
		juggHealth = 500;
	self.maxhealth = juggHealth;
	self.health = self.maxhealth;

	self _setPerk( "specialty_armorvest" );

	// Clear any prior timed speed modifiers so their expiry does not overwrite Juggernaut speed.
	self.r1ConsumableAppliedSpeed = undefined;
	self.r1SuperKatanaAppliedSpeed = undefined;
	juggSpeed = getDvarInt( "scr_juggernaut_speed" );
	if ( juggSpeed <= 0 )
		juggSpeed = 80;
	self.moveSpeedScaler = juggSpeed / 100;
	if ( isDefined( level.juggWeaponPrimary ) )
		self maps\mp\gametypes\_weapons::updateMoveSpeedScale( level.juggWeaponPrimary );
	else
		self maps\mp\gametypes\_weapons::updateMoveSpeedScale( self getCurrentWeapon() );

	self iPrintLnBold( &"SPLASHES_GOT_JUGGERNAUT_DESC" );
	self thread juggRemover();

	level notify( "juggernaut_equipped", self );
}

// The activation weapon was in hand when the old loadout went, so the engine may still be between weapons: ask again
// until the machine gun is the current weapon (about 3 s at most).
juggRaisePrimary()
{
	self endon( "death" );
	self endon( "disconnect" );
	self endon( "jugg_removed" );

	for ( i = 0; i < 6; i++ )
	{
		// the class code's way of putting a gun in hand (_class.gsc giveLoadout) once the plain switch is not taken
		if ( i < 2 )
			self switchToWeapon( level.juggWeaponPrimary );
		else
			self setSpawnWeapon( level.juggWeaponPrimary );
		wait( 0.5 );
		cur = self getCurrentWeapon();
		if ( cur == level.juggWeaponPrimary || ( isDefined( level.juggWeaponSecondary ) && cur == level.juggWeaponSecondary ) )
			return;
	}
}

setJuggernautModel()
{
	look = undefined;
	if ( isDefined( self.team ) )
		look = level.juggModels[self.team];
	if ( !isDefined( look ) )
		look = level.juggModelFallback;
	if ( !isDefined( look ) )
		return;

	self maps\mp\gametypes\_class::_detachAll();
	self setModel( look["body"] );
	self setViewModel( look["arms"] );
}

juggRemover()
{
	self endon( "disconnect" );
	self endon( "jugg_removed" );

	self waittill_any( "death", "joined_team", "joined_spectators", "lost_juggernaut" );

	self.isJuggernaut = false;
	self.r1JuggernautPending = undefined;
	self.moveSpeedScaler = 1;
	self _unsetPerk( "specialty_armorvest" );
	if ( isAlive( self ) )
		self maps\mp\gametypes\_weapons::updateMoveSpeedScale( self getCurrentWeapon() );
	self notify( "jugg_removed" );
}
