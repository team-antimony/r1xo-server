// CoDOL 1649370 official mp_district PvP fog (verified across 6 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 1024, 5000, 0.501961, 0.501961, 0.501961, 0.710938, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 1, 1, 0, 90 );
	VisionSetNaked( "mp_district", 0 );
}
