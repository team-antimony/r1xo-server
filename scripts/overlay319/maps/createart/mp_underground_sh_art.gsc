// CoDOL 1649370 official mp_underground_sh PvP fog (verified across 6 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 1200, 8000, 0.741177, 0.780393, 0.82353, 0.28871, 0,
		0.866667, 0.858824, 0.74902, ( -0.713395, -0.188907, 0.67482 ),
		10, 40.7289, 1.85315, 0, 0, 90 );
	VisionSetNaked( "mp_underground_sh", 0 );
}
