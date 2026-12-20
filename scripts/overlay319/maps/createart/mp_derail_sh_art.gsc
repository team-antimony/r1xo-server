// CoDOL 1649370 official mp_derail_sh PvP fog (verified across 5 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 1001, 9240.96, 0.788236, 0.87451, 1, 0.99582, 0,
		1, 0.992157, 0.992157, ( 1, 0.110764, 0.108179 ),
		9.4644, 56.2518, 0.81134, 0.29788, 41.7195, 71.3882 );
	VisionSetNaked( "mp_derail_sh", 0 );
}
