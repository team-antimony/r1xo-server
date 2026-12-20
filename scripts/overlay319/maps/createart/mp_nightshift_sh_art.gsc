// CoDOL 1649370 official mp_nightshift_sh PvP fog (verified across 2 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 1024, 10241, 0.607844, 0.709804, 0.866667, 0.6, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 1, 1, 0, 90 );
	VisionSetNaked( "mp_nightshift_sh", 0 );
}
