// SPDX-License-Identifier: AGPL-3.0-or-later
// Island and Coliseum share threat selection and wave supply. No map-specific
// animation or player module may be pulled into the other map by this file.
selectTarget( bot, down )
{
	// Peel nearby adds first. Keep the boss in view between rushes.
	if ( bot common_scripts\_pve_companion::scanDue( down ) )
	{
		target = undefined;
		best = 1200 * 1200;
		eye = bot getEye();
		anchor = self.origin;
		if ( isDefined( bot.pveOrder ) && bot.pveOrder.code == 12 )
			anchor = bot.pveOrder.point;
		previous = bot.pveTarget;
		blockedFocus = bot.pveFocus;
		bot.pveBossVisible = false;
		if ( isDefined( level.zarena_boss ) && level.zarena_boss_alive && level.zarena_boss.health > 0 &&
		     ( !isDefined( blockedFocus ) || level.zarena_boss != blockedFocus ) &&
		     bulletTracePassed( eye, level.zarena_boss.origin + ( 0, 0, 32 ), false, bot ) )
		{
			target = level.zarena_boss;
			best = 300 * 300;
			bot.pveBossVisible = true;
		}
		addLimit = best;
		if ( isDefined( level.zarena_enemies ) )
		{
			foreach ( add in level.zarena_enemies )
			{
				if ( !isDefined( add ) || add.health <= 0 )
					continue;
				d = distanceSquared( anchor, add.origin );
				if ( !down && isDefined( previous ) && add == previous && d < addLimit )
					d *= 0.81;
				if ( d < best && ( !isDefined( blockedFocus ) || add != blockedFocus ) &&
				     bulletTracePassed( eye, add.origin + ( 0, 0, 24 ), false, bot ) )
				{
					target = add;
					best = d;
				}
			}
		}
		bot.pveTarget = target;
		bot.pveHadTarget = isDefined( target );
	}
	target = bot.pveTarget;
	if ( isDefined( bot.pveFocus ) && isDefined( target ) && target == bot.pveFocus )
		bot.pveBossVisible = isDefined( level.zarena_boss ) && target == level.zarena_boss;
	if ( bot.pveSupply != level.zarena_current_wave )
	{
		bot.pveSupply = level.zarena_current_wave;
		bot common_scripts\_pve_companion::resupply();
	}
	return target;
}

focus( menu )
{
	common_scripts\_pve_companion::focusActor( menu, level.zarena_enemies );
	if ( isDefined( level.zarena_boss ) && level.zarena_boss_alive && level.zarena_boss.health > 0 &&
	     ( ( isDefined( menu.hit ) && menu.hit == level.zarena_boss ) ||
	       ( !isDefined( menu.enemy ) && isDefined( menu.point ) &&
	         distanceSquared( menu.point, level.zarena_boss.origin ) <= 100 * 100 &&
	         bulletTracePassed( menu.eye, level.zarena_boss.origin + ( 0, 0, 32 ), false, menu.owner ) ) ) )
	{
		menu.enemy = level.zarena_boss;
		menu.focusHeight = 32;
	}
}
