// Clean-room multiplayer combat event hooks (assist, multi-kill, revenge, streak tracking).
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level thread onPlayerConnect();
}

onPlayerConnect()
{
	for ( ;; )
	{
		level waittill( "connected", player );
		player.recentKillCount = 0;
		player.lastKillTime = 0;
	}
}

damagedPlayer( victim, damage, weapon )
{
}

killedPlayer( killId, victim, weapon, meansOfDeath )
{
	if ( !isDefined( self ) || !isPlayer( self ) )
		return;

	curTime = gettime();
	if ( isDefined( self.lastKillTime ) && ( curTime - self.lastKillTime ) < 4000 )
		self.recentKillCount++;
	else
		self.recentKillCount = 1;

	self.lastKillTime = curTime;
}

disconnected()
{
}
