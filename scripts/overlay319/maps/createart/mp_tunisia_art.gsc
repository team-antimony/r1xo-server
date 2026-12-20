// CoDOL 1649370 official mp_tunisia PvP fog (verified across 22 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 300, 51908.3, 0.729412, 0.792157, 0.890197, 0.482049, 0,
		0.89804, 0.89804, 0.850981, ( 0.405204, 1, 0.832407 ),
		0, 117.207, 0.99777, 1, 38.3343, 92.2561 );
	VisionSetNaked( "mp_tunisia", 0 );
}
