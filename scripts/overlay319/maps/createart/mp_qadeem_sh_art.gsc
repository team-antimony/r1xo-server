// CoDOL 1649370 official mp_qadeem_sh PvP fog (verified across 4 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 1886.38, 5665.2, 0.627451, 0.717648, 0.745099, 0.2445, 0,
		0.839216, 0.690197, 0.568628, ( 0.7875, -0.5897, 0.179 ),
		40.0377, 72.0691, 0.524, 0, 0, 90 );
	VisionSetNaked( "mp_qadeem_sh", 0 );
}
