// CoDOL 1649370 official mp_awp_arena PvP fog (verified across 2 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 1078, 19635.8, 0.670589, 0.807844, 1, 1, 0,
		1, 0.607844, 0.113726, ( 1, 0.110764, 0.108179 ),
		9.4644, 56.2518, 5.99168, 0.28457, 50.8077, 73.289 );
	VisionSetNaked( "mp_awp_arena", 0 );
}
