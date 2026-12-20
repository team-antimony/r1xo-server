// CoDOL 1649370 official mp_fallen_sh PvP fog (verified across 3 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 1034.32, 14869, 0.47451, 0.537255, 0.54902, 0.313545, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 0, 0, 0, 90 );
	VisionSetNaked( "mp_fallen_sh", 0 );
}
