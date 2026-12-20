// CoDOL 1649370 official mp_hardhat_sh PvP fog (verified across 5 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 67.9506, 3283.63, 0.505883, 0.419608, 0.380393, 0.680687, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 1, 0, 0, 90 );
	VisionSetNaked( "mp_hardhat_sh", 0 );
}
