// Super Katana (3.19 catalogue row 28 "super_katana", activation weapon superkatanagold_mp).
// Grants a timed high-mobility melee katana state (falling back to a mounted 3.19 melee sword
// when superkatanagold_mp is not mounted in the current zone set), with clean restore on expiry or death.
#include common_scripts\utility;
#include maps\mp\_utility;

init()
{
	setDvarIfUninitialized( "scr_superKatanaSeconds", 20 );
	level.superKatanaWeapon = undefined;
	candidates = strTok( "superkatanagold_mp cnsword_mp ringsword_mp nailbat_mp", " " );
	foreach ( w in candidates )
	{
		if ( codol_isWeaponMounted( w ) )
		{
			precacheItem( w );
			level.superKatanaWeapon = w;
			break;
		}
	}
	if ( isDefined( level.superKatanaWeapon ) )
		level.killstreakFuncs["super_katana"] = ::useSuperKatana;
}

useSuperKatana( lifeId )
{
	if ( !isAlive( self ) || level.gameEnded || !isDefined( level.superKatanaWeapon ) )
		return false;
	if ( isDefined( self.r1SuperKatanaActive ) && self.r1SuperKatanaActive )
		return false;
	self thread superKatanaRun();
	return true;
}

superKatanaRun()
{
	self endon( "disconnect" );
	self endon( "death" );
	self endon( "joined_team" );
	self endon( "joined_spectators" );
	self endon( "super_katana_done" );
	level endon( "game_ended" );

	duration = getDvarInt( "scr_superKatanaSeconds" );
	if ( duration <= 0 )
		duration = 20;

	self.r1SuperKatanaActive = true;
	self thread superKatanaCleanupOnDeath();
	self thread superKatanaGameEndCleanup();

	// Let the reward dispatcher finish putting away the activation weapon
	// (codolRunRewardUse switches back to lastWeapon right after useSuperKatana
	// returns true; waiting 0.25s matches _sparrow::sparrowRun).
	wait 0.25;

	self.r1SuperKatanaHadArmor = self _hasPerk( "specialty_armorvest" );
	if ( !self.r1SuperKatanaHadArmor )
		self _setPerk( "specialty_armorvest" );

	if ( !isDefined( self.moveSpeedScaler ) )
		self.moveSpeedScaler = 1.0;
	self.moveSpeedScaler *= 1.22;
	self.r1SuperKatanaAppliedSpeed = true;

	prev = self getCurrentWeapon();
	if ( !isDefined( prev ) || prev == "none" || prev == level.superKatanaWeapon )
		prev = self.codolRewardReturnWeapon;
	self.r1SuperKatanaPrevWeapon = prev;
	self.r1SuperKatanaGaveWeapon = false;
	if ( !self hasWeapon( level.superKatanaWeapon ) )
	{
		self giveWeapon( level.superKatanaWeapon );
		self.r1SuperKatanaGaveWeapon = true;
	}
	if ( self hasWeapon( level.superKatanaWeapon ) )
		self switchToWeapon( level.superKatanaWeapon );

	self maps\mp\gametypes\_weapons::updateMoveSpeedScale( level.superKatanaWeapon );
	self playLocalSound( "mp_killstreak_super_katana" );

	wait duration;
	self superKatanaEnd();
}

superKatanaCleanupOnDeath()
{
	self endon( "disconnect" );
	self endon( "super_katana_done" );
	self waittill_any( "death", "joined_team", "joined_spectators" );
	self superKatanaEnd();
}

superKatanaGameEndCleanup()
{
	self endon( "disconnect" );
	self endon( "super_katana_done" );
	level waittill( "game_ended" );
	self superKatanaEnd();
}

superKatanaEnd()
{
	self notify( "super_katana_done" );
	if ( !isDefined( self.r1SuperKatanaActive ) || !self.r1SuperKatanaActive )
		return;
	self.r1SuperKatanaActive = undefined;

	if ( isDefined( self.r1SuperKatanaHadArmor ) && !self.r1SuperKatanaHadArmor )
	{
		if ( !( isDefined( self.isJuggernaut ) && self.isJuggernaut ) )
			self _unsetPerk( "specialty_armorvest" );
	}
	self.r1SuperKatanaHadArmor = undefined;

	if ( isDefined( self.r1SuperKatanaAppliedSpeed ) && self.r1SuperKatanaAppliedSpeed )
	{
		if ( isDefined( self.moveSpeedScaler ) )
			self.moveSpeedScaler = self.moveSpeedScaler / 1.22;
		else
			self.moveSpeedScaler = 1.0;
	}
	self.r1SuperKatanaAppliedSpeed = undefined;

	if ( isDefined( level.superKatanaWeapon ) && isDefined( self.r1SuperKatanaGaveWeapon ) && self.r1SuperKatanaGaveWeapon )
	{
		wasHeld = ( isAlive( self ) && self getCurrentWeapon() == level.superKatanaWeapon );
		if ( self hasWeapon( level.superKatanaWeapon ) )
			self takeWeapon( level.superKatanaWeapon );
		if ( wasHeld )
		{
			if ( isDefined( self.r1SuperKatanaPrevWeapon ) && self.r1SuperKatanaPrevWeapon != "none" && self hasWeapon( self.r1SuperKatanaPrevWeapon ) )
				self switchToWeapon( self.r1SuperKatanaPrevWeapon );
			else
			{
				fallback = self maps\mp\killstreaks\_killstreaks::getFirstPrimaryWeapon();
				if ( isDefined( fallback ) && self hasWeapon( fallback ) )
					self switchToWeapon( fallback );
			}
		}
	}
	if ( isAlive( self ) )
		self maps\mp\gametypes\_weapons::updateMoveSpeedScale( self getCurrentWeapon() );
	self.r1SuperKatanaGaveWeapon = undefined;
	self.r1SuperKatanaPrevWeapon = undefined;
}
