// CoDOL 1649370 official mp_italy_sh PvP fog (verified across 1 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 6027, 38306, 0.509804, 0.54902, 0.588236, 0.91, 0,
		0.690197, 0.733334, 0.792157, ( -0.0355, -0.939, 0.34 ),
		25, 75, 3.07, 0.390625, 0, 90 );
	VisionSetNaked( "mp_italy_sh", 0 );
}
