// CoDOL 1649370 official mp_liberation_sh PvP fog (verified across 1 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 1053.84, 23677.5, 0.568628, 0.701961, 0.827451, 0.135068, 0,
		1, 0.960785, 0.878432, ( -0.0564, 0.347, 0.936 ),
		0, 63.15, 0.1, 0, 0, 90 );
	VisionSetNaked( "mp_liberation_sh", 0 );
}
