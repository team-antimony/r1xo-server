// Clean-room boss health HUD publisher for r1xo-server Zarena.
// SPDX-License-Identifier: AGPL-3.0-or-later

publish_health( boss, active )
{
	level endon( "game_ended" );
	if ( !isDefined( boss ) )
		return;
	boss endon( "death" );
	while ( isDefined( boss ) && isAlive( boss ) && isDefined( active ) && active )
	{
		maxhp = 1000;
		if ( isDefined( boss.maxhealth ) && boss.maxhealth > 0 )
			maxhp = boss.maxhealth;
		hp = 0;
		if ( isDefined( boss.health ) && boss.health > 0 )
			hp = boss.health;
		boss codol_setZhuntHealthBar( hp, maxhp, -1 );
		wait 0.25;
	}
	if ( isDefined( boss ) )
		boss codol_setZhuntHealthBar( 0, 0, 0 );
}
