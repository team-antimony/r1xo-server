// 3.19 molotov cocktail: ported from Ember Forge native-scripts (AGPL-3.0 + its non-commercial terms), 2026-11-17
// MP lifecycle for the qualified native molotov projectile. Its source owns
// the200ms fuse and missile; this module owns the persistent fire area.
#include maps\mp\_utility;
#include common_scripts\utility;

init()
{
    if ( isDefined( level.codolMolotovAreas ) ) return;
    level.codolMolotovAreas=[];
    level.codolMolotovEnded=false;
    level.codolMolotovFX=loadFx( "weapon/grenade/fx_molotov_mp" );
    // Explicit local gameplay tuning, shared with the existing molotov area:
    // six one-second ticks,25 damage,150 radius and72 vertical tolerance.
    // These are policy defaults, not values inferred from zero splash fields.
    level.codolMolotovDuration=max( 0, min( 60, getIntProperty( "scr_molotovDuration", 6 ) ) );
    level.codolMolotovDamage=max( 0, min( 1000, getIntProperty( "scr_molotovDamage", 25 ) ) );
    level.codolMolotovRadius=max( 0, min( 2048, getIntProperty( "scr_molotovRadius", 150 ) ) );
    level.codolMolotovHeight=max( 0, min( 256, getIntProperty( "scr_molotovHeight", 72 ) ) );
    codolprintln( "codol_molotov stage=initialized duration=" + level.codolMolotovDuration +
        " damage=" + level.codolMolotovDamage + " radius=" + level.codolMolotovRadius +
        " height=" + level.codolMolotovHeight );
    level thread connected();
    level thread endGame();
}

connected()
{
    level endon( "game_ended" );
    for ( ;; )
    {
        level waittill( "connected", player );
        player thread throws();
    }
}

throws()
{
    self endon( "disconnect" );
    level endon( "game_ended" );
    for ( ;; )
    {
        self waittill( "grenade_fire", missile, weapon );
        codolprintln( "codol_molotov stage=grenade_fire time=" + getTime() + " weapon=" + weapon );
        if ( maps\mp\gametypes\_weapons::equipmentFamily( weapon ) == "molotovcocktail_mp" )
        {
            codolprintln( "codol_molotov stage=launched time=" + getTime() + " weapon=" + weapon );
            level thread detonation( missile, self, weapon );
        }
    }
}

detonation( missile, owner, weapon )
{
    level endon( "game_ended" );
    // Native notifications queue VM waiters. G_ExplodeMissile sends explode
    // and death before the VM resumes, so a missile death endon cancels the
    // already queued explosion handler. Own this waiter on level; retire an
    // unexploded missile after one scheduling turn instead of cancelling it
    // synchronously. The resolved notification also retires a queued death
    // watcher when the two native notifications arrive in the same frame.
    pending=spawnStruct();
    pending endon( "cancelled" );
    level thread cancelUnexploded( missile, pending );
    missile waittill( "explode", position );
    pending notify( "resolved" );
    codolprintln( "codol_molotov stage=exploded time=" + getTime() + " position=" + position );
    if ( !isDefined( position ) || !isDefined( owner ) || !isDefined( owner.team ) || level.codolMolotovEnded ||
         codol_isPointInWater( position ) || level.codolMolotovDuration==0 ||
         level.codolMolotovRadius==0 || level.codolMolotovHeight==0 )
    {
        codolprintln( "codol_molotov stage=area_rejected" );
        return;
    }
    // The native explode notifier may delete its missile immediately after
    // returning. Keep a separate finite area/killcam entity and a level worker.
    area=spawnStruct();
    area.owner=owner;
    area.team=owner.team;
    area.weapon=weapon;
    area.origin=position;
    area.endsAt=getTime()+1000*level.codolMolotovDuration;
    area.inflictor=spawn( "script_model", position );
    area.inflictor.startTime=getTime();
    area.inflictor.birthtime=area.inflictor.startTime;
    area.fx=spawnFx( level.codolMolotovFX, position );
    triggerFx( area.fx );
    level.codolMolotovAreas[level.codolMolotovAreas.size]=area;
    codolprintln( "codol_molotov stage=area_created time=" + getTime() + " position=" + position );
    level thread burn( area );
}

cancelUnexploded( missile, pending )
{
    level endon( "game_ended" );
    pending endon( "resolved" );
    missile waittill( "death" );
    wait .05;
    codolprintln( "codol_molotov stage=death_without_explosion time=" + getTime() );
    pending notify( "cancelled" );
}

burn( area )
{
    nextDamage=getTime();
    while ( !level.codolMolotovEnded && !isDefined( area.removed ) &&
            getTime()<area.endsAt && isDefined( area.owner ) && area.owner.team==area.team )
    {
        if ( getTime()>=nextDamage )
        {
            nextDamage=getTime()+1000;
            foreach ( player in getEntArray( "player", "classname" ) )
            {
                if ( !isAlive( player ) || player.sessionstate!="playing" ||
                     abs( player.origin[2]-area.origin[2] )>level.codolMolotovHeight ||
                     distanceSquared( player.origin, area.origin )>level.codolMolotovRadius*level.codolMolotovRadius ) continue;
                if ( level.friendlyfire==0 && player!=area.owner && level.teambased && player.team==area.team ) continue;
                if ( !bulletTracePassed( area.origin+(0,0,8), player.origin+(0,0,40), false, player ) ) continue;
                if ( level.codolMolotovDamage>0 )
                    player DoDamage( level.codolMolotovDamage, area.origin, area.owner,
                        area.inflictor, 0, "MOD_EXPLOSIVE", 0, area.weapon );
            }
        }
        wait .1;
    }
    removeArea( area );
}

removeArea( area )
{
    if ( isDefined( area.removed ) ) return;
    area.removed=true;
    codolprintln( "codol_molotov stage=area_removed time=" + getTime() + " deadline=" + area.endsAt );
    if ( isDefined( area.fx ) ) area.fx delete();
    if ( isDefined( area.inflictor ) ) area.inflictor delete();
    remaining=[];
    foreach ( other in level.codolMolotovAreas )
        if ( other!=area ) remaining[remaining.size]=other;
    level.codolMolotovAreas=remaining;
}

endGame()
{
    level waittill( "game_ended" );
    level.codolMolotovEnded=true;
    areas=level.codolMolotovAreas;
    foreach ( area in areas ) removeArea( area );
}
