// Modified for r1xo-server (2026-12): guard optional survival models with codol_isModelMounted and drop MP-only killstreakTable lookup.
// Modified for r1xo-server (2026-12-28): replace invalid numeric hudelem font "1" with named font "bigfixed" and publish live wallet cash on change.
// SPDX-License-Identifier: AGPL-3.0-or-later

initMountedTurrets()
{
	price = 10;
	level.survival_mounted_turrets = [];
	foreach ( classname in strTok( "misc_turret misc_mg42", " " ) )
	{
		foreach ( turret in getEntArray( classname, "classname" ) )
		{
			turret.survival_turret_round_price = price;
			level.survival_mounted_turrets[level.survival_mounted_turrets.size] = turret;
		}
	}
	if ( level.survival_mounted_turrets.size )
		codol_setSurvivalTurretDebit( ::debitMountedRound );
}

debitMountedRound( turret )
{
	if ( !isDefined( turret.survival_turret_round_price ) )
		return true;
	price = turret.survival_turret_round_price;
	if ( !isDefined( self.survival_cash ) || self.survival_cash < price )
		return false;
	self.survival_cash -= price;
	self codol_publishSurvivalWallet( self.survival_cash, -1 );
	self maps\mp\gametypes\_survival::updateCornerCash();
	return true;
}

playerReady()
{
	// Apply the price after native use selection retains the gun's icon and target.
	foreach ( turret in level.survival_mounted_turrets )
		if ( isDefined( turret ) )
			turret setHintString( &"SURVIVAL_TURRET_MONEY_HINT", turret.survival_turret_round_price );
	if ( !isDefined( self.survival_multiplier_quarters ) )
	{
		self.survival_multiplier_quarters = 4;
		self.survival_cash_meter_end = 0;
		if ( level.coop_survival_plus )
			self.survival_plus_combo = 0;
		self updateCashMeter();
	}
}

beginWave()
{
	foreach ( player in level.players )
		if ( isDefined( player.survival_cash ) )
		{
			player.survival_multiplier_quarters = 4;
			if ( level.coop_survival_plus )
			{
				player.survival_plus_combo = 0;
				player.survival_plus_last_kill = undefined;
			}
			if ( player.survival_cash_meter_end > getTime() )
			{
				player notify( "survival_cash_meter_refresh" );
				player.survival_cash_meter_end = 0;
				player updateCashMeter();
			}
		}
}

scaledCash( amount )
{
	// Keep quarter increments exact and truncate the final result, as seen
	// with a $150 payout at x1.25 in the ordinary Crash reference.
	scaled = amount * self.survival_multiplier_quarters / 4.0;
	if ( level.coop_survival_plus && isDefined( level.survival_plus_extra_money_wave ) &&
		level.survival_plus_extra_money_wave == level.survival_wave )
		scaled *= 1.5;
	return int( scaled );
}

dropWallet()
{
	floor = bulletTrace( self.origin + ( 0, 0, 16 ), self.origin - ( 0, 0, 128 ), false, self );
	if ( floor["fraction"] == 1 )
		return;

	origin = floor["position"];
	hover = origin + ( 0, 0, 32 );
	wallet = spawn( "script_model", hover );
	if ( codol_isModelMounted( "ex_money_stack_01" ) )
		wallet setModel( "ex_money_stack_01" );
	wallet.angles = ( 0, self.angles[1], 0 );
	wallet notSolid();
	pickup = spawn( "trigger_radius", origin, 0, 48, 72 );
	pickup.survival_wallet = wallet;
	pickup.targetname = "pve_survival_cash";
	if ( isDefined( level.survival_wallet_glow ) )
	{
		pickup.survival_wallet_fx = spawnFx( level.survival_wallet_glow, hover );
		triggerFx( pickup.survival_wallet_fx );
	}
	pickup thread collectWallet();
	pickup thread expireWallet();
	pickup thread removeWalletOnMatchEnd();
}

collectWallet()
{
	self endon( "death" );
	for ( ;; )
	{
		self waittill( "trigger", player );
		if ( level.gameEnded || !isPlayer( player ) ||
			!( player maps\mp\gametypes\_survival_laststand::standing() ) )
			continue;

		self grantWallet( player );
		return;
	}
}

grantWallet( player )
{
	before = player.survival_cash;
	player playLocalSound( "scavenger_pack_pickup" );
	player bounty( "cash_pickup_event" );
	player thread showKillReward( player.survival_cash - before, 0 );
	self removeWallet();
}

escortWallet( menu )
{
	best = -1;
	foreach ( pickup in getEntArray( "pve_survival_cash", "targetname" ) )
	{
		if ( !isDefined( pickup ) || !isDefined( pickup.survival_wallet ) )
			continue;
		cost = self common_scripts\_pve_companion::aimCost( menu, pickup.survival_wallet.origin, 48 );
		if ( cost < 0 || ( best >= 0 && cost >= best ) )
			continue;
		best = cost;
		menu.interact = common_scripts\_pve_companion::offer( "拾取现金", pickup.origin, 44 );
		menu.interact.pickup = pickup;
	}
}

escortCollect( job, bot )
{
	pickup = job.pickup;
	if ( !isDefined( pickup ) || !isDefined( pickup.survival_wallet ) || !bot isTouching( pickup ) ||
	     !bulletTracePassed( bot getEye(), pickup.survival_wallet.origin, false, bot ) ||
	     !self maps\mp\gametypes\_survival_laststand::standing() )
		return false;
	pickup grantWallet( self );
	return true;
}

expireWallet()
{
	self endon( "death" );
	wait 30;
	self removeWallet();
}

removeWalletOnMatchEnd()
{
	self endon( "death" );
	level waittill( "survival_over" );
	self removeWallet();
}

removeWallet()
{
	if ( isDefined( self.survival_wallet_fx ) )
		self.survival_wallet_fx delete();
	if ( isDefined( self.survival_wallet ) )
		self.survival_wallet delete();
	self delete();
}

bounty( event )
{
	if ( !isDefined( self.survival_cash ) )
		return;
	cash = int( tableLookup( "mp/survivalbounties.csv", 0, event, 1 ) );
	boost = float( tableLookup( "mp/survivalbounties.csv", 0, event, 2 ) );
	if ( cash <= 0 )
	{
		if ( event == "cash_pickup_event" )
		{
			cash = 250;
			if ( boost <= 0 )
				boost = 0.25;
		}
		else if ( event == "coin_dropper_pickup" )
			cash = 100;
	}
	if ( boost > 0 )
		self addMultiplier( int( boost * 4 ) );
	if ( cash > 0 )
	{
		self.survival_cash += self scaledCash( cash );
		self codol_publishSurvivalWallet( self.survival_cash, -1 );
		self maps\mp\gametypes\_survival::updateCornerCash();
	}
	if ( event == "cash_pickup_event" || event == "coin_dropper_pickup" )
		self thread restartCashMeter();
}

addMultiplier( quarters )
{
	previous = self.survival_multiplier_quarters;
	self.survival_multiplier_quarters += quarters;
	if ( !level.coop_survival_plus )
		return;

	// Local tuning until a reference recording exposes the cap clearly.
	cap = 16;
	self.survival_multiplier_quarters = int( min( self.survival_multiplier_quarters, cap ) );
	if ( previous < cap && self.survival_multiplier_quarters == cap )
		self maps\mp\gametypes\_survival_match::recordChallengeProgress( "ch_survival_plus_max_multiplier", 1 );
}

updatePlusCombo()
{
	now = getTime();
	if ( !isDefined( self.survival_plus_last_kill ) || now - self.survival_plus_last_kill > 2000 )
		self.survival_plus_combo = 1;
	else
		self.survival_plus_combo++;
	self.survival_plus_last_kill = now;
	if ( self.survival_plus_combo == 2 )
		self bounty( "double_kill" );
	else if ( self.survival_plus_combo > 2 )
		self bounty( "multi_kill" );
}

creditKill( base, hitLoc, weapon, meansOfDeath, escort )
{
	before = self.survival_cash;
	headshot = isDefined( hitLoc ) && ( hitLoc == "head" || hitLoc == "helmet" );
	if ( level.coop_survival_plus )
	{
		if ( !isDefined( escort ) )
			self updatePlusCombo();
		if ( headshot && level.survival_plus_bling && !level.survival_plus_headshot_off )
			base += int( base / 2 );
		headshot = headshot && !level.survival_plus_headshot_off;
	}
	if ( headshot )
	{
		self bounty( "headshot_kill" );
		shooter = self;
		if ( isDefined( escort ) )
			shooter = escort;
		if ( isDefined( meansOfDeath ) && meansOfDeath == "MOD_HEAD_SHOT" &&
			isDefined( shooter.survival_pve_set_count ) && shooter.survival_pve_set_count >= 4 )
			self.survival_cash += 30;
	}
	if ( isDefined( meansOfDeath ) && meansOfDeath == "MOD_MELEE" )
		self bounty( "melee_kill" );
	// Mortar shells and the SAM missile use their own damage weapon names.
	if ( isDefined( weapon ) && ( weapon == "mortar_mp" || weapon == "tow_turret_mp" ||
		maps\mp\_utility::isKillstreakWeapon( weapon ) ) )
		base *= 0.2;
	self.survival_cash += self scaledCash( base );
	self codol_publishSurvivalWallet( self.survival_cash, -1 );
	self maps\mp\gametypes\_survival::updateCornerCash();
	if ( !isDefined( escort ) && !isDefined( level.survival_first_blood ) )
	{
		// The first normal kill is paid at the old rate, then grants x0.25.
		level.survival_first_blood = true;
		self addMultiplier( 1 );
	}
	self thread restartCashMeter();
	return self.survival_cash - before;
}

showKillReward( cash, score )
{
	if ( cash <= 0 && score <= 0 )
		return;

	self endon( "disconnect" );
	level endon( "survival_over" );
	self notify( "survival_kill_reward_refresh" );
	self endon( "survival_kill_reward_refresh" );

	if ( !isDefined( self.survival_kill_reward_hud ) )
	{
		self.survival_kill_reward_hud = [];
		self.survival_kill_reward_hud[0] = self killRewardHud( -32, "hudbig", 0.75, ( 0.25, 0.90, 0.55 ), &"SURVIVAL_CURRENCY" );
		self.survival_kill_reward_hud[1] = self killRewardHud( 34, "hudsmall", 1.0, ( 0.45, 0.80, 1.0 ), &"MP_PLUS" );
		self.survival_kill_cash_total = 0;
		self.survival_kill_score_total = 0;
	}

	// Rapid kills share the same two slots, including kills in a single snapshot.
	self.survival_kill_cash_total += cash;
	self.survival_kill_score_total += score;
	self.survival_kill_reward_hud[0] setValue( self.survival_kill_cash_total );
	self.survival_kill_reward_hud[1] setValue( self.survival_kill_score_total );
	foreach ( popup in self.survival_kill_reward_hud )
	{
		popup.y = -28;
		popup.alpha = 1;
	}
	wait( 0.05 );
	foreach ( popup in self.survival_kill_reward_hud )
	{
		popup moveOverTime( 0.85 );
		popup.y = -76;
	}
	wait 0.95;
	self.survival_kill_cash_total = 0;
	self.survival_kill_score_total = 0;
	foreach ( popup in self.survival_kill_reward_hud )
	{
		popup fadeOverTime( 0.5 );
		popup.alpha = 0;
	}
	wait 0.5;
	self clearKillReward();
}

killRewardHud( x, font, scale, color, label )
{
	popup = newClientHudElem( self );
	popup.horzAlign = "center";
	popup.vertAlign = "middle";
	popup.alignX = "center";
	popup.alignY = "middle";
	popup.x = x;
	popup.y = -49;
	popup.font = font;
	popup.fontScale = scale;
	popup.color = color;
	popup.label = label;
	popup.archived = false;
	popup.hidewheninmenu = true;
	popup.sort = 13;
	return popup;
}

clearKillReward()
{
	if ( !isDefined( self.survival_kill_reward_hud ) )
		return;
	foreach ( popup in self.survival_kill_reward_hud )
		popup destroy();
	self.survival_kill_reward_hud = undefined;
}

restartCashMeter()
{
	self endon( "disconnect" );
	level endon( "game_ended" );
	self notify( "survival_cash_meter_refresh" );
	self endon( "survival_cash_meter_refresh" );
	self.survival_cash_meter_end = getTime() + 10000;
	self updateCashMeter();
	wait 10;
	if ( level.coop_survival_plus )
		self.survival_multiplier_quarters = 4;
	self updateCashMeter();
}

updateCashMeter()
{
	ms = max( 0, self.survival_cash_meter_end - getTime() );
	totalTenths = int( ( ms + 99 ) / 100 );
	holdTenths = int( ( max( 0, ms - 7000 ) + 99 ) / 100 );
	self codol_publishSurvivalMultiplier( self.survival_multiplier_quarters, totalTenths, holdTenths );
	// C1 HudSurvival consumes this one-shot dvar and animates the stock ring.
	self setClientDvar( "3439", 1 );
}

settleWave()
{
	foreach ( player in level.players )
	{
		if ( !isDefined( player.survival_cash ) || !player hasPerk( "specialty_hardline" ) )
			continue;
		// Only the active backpack perk awards this round's extra cash.
		player bounty( "hardline_round_reward" );
	}
}
