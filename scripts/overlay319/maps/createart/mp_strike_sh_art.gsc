// CoDOL 1649370 official mp_strike_sh PvP fog (verified across 5 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 495, 66666, 0.560785, 0.854902, 0.988236, 0.31272, 0,
		0.458824, 0.737255, 1, ( -0.262385, -0.763411, 0.590218 ),
		0, 180, 1.1858, 0, 18.8208, 0.641683 );
	VisionSetNaked( "mp_strike_sh", 0 );
}
