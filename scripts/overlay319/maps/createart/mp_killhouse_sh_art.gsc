// CoDOL 1649370 official mp_killhouse_sh PvP fog (verified across 27 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 475, 7000, 0.37255, 0.509804, 0.509804, 0.209564, 0,
		0.741177, 0.784314, 0.862746, ( 0.262241, 0.859253, 0.439219 ),
		0, 60.9776, 0.371848, 0, 0, 90 );
	VisionSetNaked( "mp_killhouse_sh", 0 );
}
