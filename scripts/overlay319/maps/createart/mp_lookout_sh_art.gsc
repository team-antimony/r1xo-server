// CoDOL 1649370 official mp_lookout_sh PvP fog (verified across 6 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 3236.28, 594.997, 0.541177, 0.584314, 0.607844, 0.22836, 0,
		0.8, 0.839216, 0.850981, ( -0.408, 0.855, 0.318 ),
		0, 51.4445, 0.5599, 1, -71.6751, 82.6073 );
	VisionSetNaked( "mp_lookout_sh", 0 );
}
