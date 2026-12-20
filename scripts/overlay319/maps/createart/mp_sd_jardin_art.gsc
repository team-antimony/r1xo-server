// CoDOL 1649370 official mp_sd_jardin PvP fog (verified across 4 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 30672, 56200, 0.670589, 0.792157, 0.890197, 0.25, 0,
		1, 0.960785, 0.819608, ( 0.405204, 1, 0.832407 ),
		0, 117.207, 1, 1, 15.8447, 69.5624 );
	VisionSetNaked( "mp_sd_jardin", 0 );
}
