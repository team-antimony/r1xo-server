// CoDOL 1649370 official mp_firingrange PvP fog (verified across 15 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 460, 5984, 0.454902, 0.490197, 0.537255, 0.359375, 0, 0.55, 70, 75 );
	VisionSetNaked( "mp_firingrange", 0 );
}
