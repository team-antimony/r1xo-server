// CoDOL 1649370 official mp_radiation_sh PvP fog (verified across 6 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 128, 6100, 0.325491, 0.501961, 0.627451, 0.460806, 0, 1, 0, 90 );
	VisionSetNaked( "mp_radiation_sh", 0 );
}
