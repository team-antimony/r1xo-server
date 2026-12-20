// CoDOL 1649370 official mp_interchange_sh PvP fog (verified across 2 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 921, 3727, 0.505883, 0.509804, 0.521569, 1, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 1, 0, 0, 90 );
	VisionSetNaked( "mp_interchange_sh", 0 );
}
