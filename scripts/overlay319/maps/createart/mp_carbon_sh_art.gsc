// CoDOL 1649370 official mp_carbon_sh PvP fog (verified across 2 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 512, 6145, 0.360785, 0.37255, 0.376471, 0.715, 0,
		0.505883, 0.47451, 0.376471, ( 0.617, -0.783, 0.071 ),
		0, 28.1, 1.5, 0.28457, 50.8077, 73.289 );
	VisionSetNaked( "mp_carbon_sh", 0 );
}
