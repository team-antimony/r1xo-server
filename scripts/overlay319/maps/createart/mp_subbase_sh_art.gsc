// CoDOL 1649370 official mp_subbase_sh PvP fog (verified across 34 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 400, 5233.4, 0.525491, 0.552942, 0.57255, 0.322, 0,
		0.94902, 0.870589, 0.670589, ( -0.693325, -0.704178, 0.153081 ),
		2, 36.7513, 0.391181, 0, 0, 90 );
	VisionSetNaked( "mp_subbase_sh", 0 );
}
