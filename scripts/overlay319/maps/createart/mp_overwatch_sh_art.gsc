// CoDOL 1649370 official mp_overwatch_sh PvP fog (verified across 5 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 10240, 74632, 0.501961, 0.501961, 0.501961, 1, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 1, 0.492188, 48, 90 );
	VisionSetNaked( "mp_overwatch_sh", 0 );
}
