// CoDOL 3.19 Tactical Field Gear: Barbed Wire (barbwire_mp), Defense Panel (defense_panel_mp),
// and Black Hat PDA Hacker (pda_hack_mp / pda_hack_silver_mp / pda_hack_pink_mp).
// Re-engineered from BO2 _hacker_tool.gsc and deployable cover/wire mechanics.
#include maps\mp\_utility;
#include common_scripts\utility;

init()
{
	if ( isDefined( level.fieldGear ) )
		return;
	level.fieldGear = [];

	level.barbwireModel = pickMountedModel( "mp_barbwire com_plasticcase_enemy com_plasticcase_friendly" );
	level.defensePanelModel = pickMountedModel( "weapon_riot_shield_mp com_plasticcase_friendly" );
	precacheModel( level.barbwireModel );
	precacheModel( level.defensePanelModel );

	setDvarIfUninitialized( "scr_barbwireDuration", 60 );
	setDvarIfUninitialized( "scr_barbwireDamage", 12 );
	setDvarIfUninitialized( "scr_defensePanelDuration", 60 );
	setDvarIfUninitialized( "scr_defensePanelHealth", 350 );
	setDvarIfUninitialized( "scr_pdaHackRange", 750 );

	level thread onConnect();
}

pickMountedModel( list )
{
	models = strTok( list, " " );
	for ( i = 0; i < models.size; i++ )
	{
		if ( codol_isModelMounted( models[i] ) )
			return models[i];
	}
	return "com_plasticcase_friendly";
}

onConnect()
{
	level endon( "game_ended" );
	for ( ;; )
	{
		level waittill( "connected", player );
		player thread monitorGrenades();
		player thread monitorPdaHack();
	}
}

monitorGrenades()
{
	self notify( "codol_fieldgear_monitor" );
	self endon( "codol_fieldgear_monitor" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	for ( ;; )
	{
		self waittill( "grenade_fire", missile, weapon );
		if ( !isDefined( missile ) || !isDefined( weapon ) )
			continue;
		family = maps\mp\gametypes\_weapons::equipmentFamily( weapon );
		if ( family == "barbwire_mp" )
			missile thread deployBarbwire( self, weapon );
		else if ( family == "defense_panel_mp" )
			missile thread deployDefensePanel( self, weapon );
		else if ( isPdaHackWeapon( weapon ) )
			self thread tryPdaHack();
	}
}

monitorPdaHack()
{
	self notify( "codol_pdahack_monitor" );
	self endon( "codol_pdahack_monitor" );
	self endon( "disconnect" );
	level endon( "game_ended" );

	for ( ;; )
	{
		self waittill( "weapon_fired", weapon );
		if ( isPdaHackWeapon( weapon ) )
			self thread tryPdaHack();
	}
}

isPdaHackWeapon( weapon )
{
	if ( !isDefined( weapon ) )
		return false;
	return weapon == "pda_hack_mp" || weapon == "pda_hack_silver_mp" || weapon == "pda_hack_pink_mp";
}

deployBarbwire( owner, weapon )
{
	self endon( "death" );
	level endon( "game_ended" );
	self waittill( "stationary" );
	if ( !isDefined( owner ) )
	{
		self delete();
		return;
	}

	origin = snapToGround( self.origin, self );
	if ( isDefined( owner.deployedBarbwire ) )
		destroyGear( owner.deployedBarbwire );

	wire = spawn( "script_model", origin );
	wire setModel( level.barbwireModel );
	wire.angles = ( 0, owner.angles[1], 0 );
	wire.owner = owner;
	wire.team = owner.pers["team"];
	wire.weaponName = weapon;
	wire.gearKind = "barbwire";
	wire.health = 999999;
	wire.maxhealth = 150;
	wire.damageTaken = 0;
	wire setCanDamage( 1 );

	owner.deployedBarbwire = wire;
	level.fieldGear[level.fieldGear.size] = wire;

	wire thread barbwireHazardLoop();
	wire thread gearDamageLoop();
	wire thread gearLifetime( getDvarInt( "scr_barbwireDuration" ) );
	owner thread gearWatchOwner( wire );
	level thread gearWatchEnd( wire );
	self delete();
}

barbwireHazardLoop()
{
	self endon( "death" );
	level endon( "game_ended" );

	dmg = getDvarInt( "scr_barbwireDamage" );
	if ( dmg <= 0 )
		dmg = 12;
	radiusSq = 84 * 84;

	for ( ;; )
	{
		foreach ( player in level.players )
		{
			if ( !isDefined( player ) || !isAlive( player ) || player == self.owner )
				continue;
			if ( level.teamBased && player.pers["team"] == self.team )
				continue;
			if ( abs( player.origin[2] - self.origin[2] ) > 48 )
				continue;
			if ( distanceSquared( player.origin, self.origin ) > radiusSq )
				continue;

			player doDamage( dmg, self.origin, self.owner, self, 0, "MOD_MELEE", 0, self.weaponName );
			player shellshock( "concussion_grenade_mp", 0.75 );
		}
		wait 0.75;
	}
}

deployDefensePanel( owner, weapon )
{
	self endon( "death" );
	level endon( "game_ended" );
	self waittill( "stationary" );
	if ( !isDefined( owner ) )
	{
		self delete();
		return;
	}

	origin = snapToGround( self.origin, self );
	if ( isDefined( owner.deployedDefensePanel ) )
		destroyGear( owner.deployedDefensePanel );

	panel = spawn( "script_model", origin );
	panel setModel( level.defensePanelModel );
	panel.angles = ( 0, owner.angles[1], 0 );
	panel.owner = owner;
	panel.team = owner.pers["team"];
	panel.weaponName = weapon;
	panel.gearKind = "defense_panel";
	panel.health = 999999;
	panel.maxhealth = max( getDvarInt( "scr_defensePanelHealth" ), 100 );
	panel.damageTaken = 0;
	panel setCanDamage( 1 );

	owner.deployedDefensePanel = panel;
	level.fieldGear[level.fieldGear.size] = panel;

	panel thread gearDamageLoop();
	panel thread gearPickupLoop();
	panel thread gearLifetime( getDvarInt( "scr_defensePanelDuration" ) );
	owner thread gearWatchOwner( panel );
	level thread gearWatchEnd( panel );
	self delete();
}

tryPdaHack()
{
	if ( !isAlive( self ) || level.gameEnded )
		return;

	maxRange = getDvarInt( "scr_pdaHackRange" );
	if ( maxRange <= 0 )
		maxRange = 750;
	maxRangeSq = maxRange * maxRange;

	eye = self getEye();
	fwd = anglesToForward( self getPlayerAngles() );
	best = findBestHackTarget( eye, fwd, maxRangeSq );
	if ( !isDefined( best ) )
		return;

	self playLocalSound( "scavenger_pack_pickup" );
	self maps\mp\gametypes\_damagefeedback::updateDamageFeedback( "standard" );
	best notify( "damage", 99999, self, fwd, best.origin, "MOD_EXPLOSIVE", "", "", "", 0, "pda_hack_mp" );
	if ( isDefined( best.r1Trophy ) )
		best.r1Trophy notify( "r1_trophy_destroyed" );
}

findBestHackTarget( eye, fwd, maxRangeSq )
{
	candidates = collectHackableEntities();
	best = undefined;
	bestDot = 0.80;

	foreach ( ent in candidates )
	{
		if ( !isDefined( ent ) || !isDefined( ent.owner ) || ent.owner == self )
			continue;
		if ( level.teamBased && isDefined( ent.team ) && ent.team == self.pers["team"] )
			continue;
		delta = ent.origin - eye;
		distSq = lengthSquared( delta );
		if ( distSq < 1 || distSq > maxRangeSq )
			continue;
		dot = vectorDot( fwd, vectorNormalize( delta ) );
		if ( dot > bestDot )
		{
			bestDot = dot;
			best = ent;
		}
	}
	return best;
}

collectHackableEntities()
{
	list = [];
	list = appendDefined( list, level.scramblers );
	list = appendDefined( list, level.portableRadars );
	list = appendDefined( list, level.tacticalTraps );
	list = appendDefined( list, level.fieldGear );
	list = appendDefined( list, level.turrets );
	foreach ( p in level.players )
	{
		if ( isDefined( p ) && isDefined( p.equipmentMines ) )
			list = appendDefined( list, p.equipmentMines );
	}
	return list;
}

appendDefined( dest, src )
{
	if ( !isDefined( src ) )
		return dest;
	foreach ( item in src )
	{
		if ( isDefined( item ) )
			dest[dest.size] = item;
	}
	return dest;
}

snapToGround( pos, ignoreEnt )
{
	trace = bulletTrace( pos + ( 0, 0, 8 ), pos - ( 0, 0, 48 ), false, ignoreEnt );
	if ( trace["fraction"] < 1.0 )
		return trace["position"];
	return pos;
}

gearDamageLoop()
{
	self endon( "death" );
	for ( ;; )
	{
		self waittill( "damage", amount, attacker, direction, point, mod, model, tag, part, flags, weapon );
		if ( isDefined( attacker ) && !maps\mp\gametypes\_weapons::friendlyFireCheck( self.owner, attacker ) )
			continue;
		self.damageTaken += amount;
		if ( isDefined( attacker ) && isPlayer( attacker ) )
			attacker maps\mp\gametypes\_damagefeedback::updateDamageFeedback( "standard" );
		if ( self.damageTaken >= self.maxhealth )
		{
			destroyGear( self );
			return;
		}
	}
}

gearPickupLoop()
{
	pickedUp = self maps\mp\equipment\_pickup::waitForPickup( self, self.owner, self.weaponName, &"MP_PICKUP_DEFENSE_PANEL" );
	if ( isDefined( pickedUp ) && pickedUp )
		destroyGear( self );
}

gearLifetime( seconds )
{
	self endon( "death" );
	level endon( "game_ended" );
	if ( seconds <= 0 )
		seconds = 60;
	wait seconds;
	destroyGear( self );
}

gearWatchOwner( gear )
{
	gear endon( "death" );
	self waittill_any( "disconnect", "joined_team", "joined_spectators" );
	destroyGear( gear );
}

gearWatchEnd( gear )
{
	gear endon( "death" );
	level waittill( "game_ended" );
	destroyGear( gear );
}

destroyGear( gear )
{
	if ( !isDefined( gear ) || isDefined( gear.r1Destroying ) )
		return;
	gear.r1Destroying = true;
	gear maps\mp\equipment\_pickup::close();
	level thread destroyGearDetached( gear );
}

destroyGearDetached( gear )
{
	if ( !isDefined( gear ) )
		return;
	if ( isDefined( gear.owner ) )
	{
		if ( isDefined( gear.owner.deployedBarbwire ) && gear.owner.deployedBarbwire == gear )
			gear.owner.deployedBarbwire = undefined;
		if ( isDefined( gear.owner.deployedDefensePanel ) && gear.owner.deployedDefensePanel == gear )
			gear.owner.deployedDefensePanel = undefined;
	}
	gear notify( "death" );
	gear delete();

	remaining = [];
	foreach ( item in level.fieldGear )
	{
		if ( isDefined( item ) )
			remaining[remaining.size] = item;
	}
	level.fieldGear = remaining;
}
