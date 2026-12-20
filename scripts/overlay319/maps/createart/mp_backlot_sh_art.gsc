// CoDOL 1649370 official mp_backlot_sh PvP fog (verified across 7 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 1536, 4097, 0.639216, 0.560785, 0.345099, 0.320313, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 1, 1, 45, 80 );
	VisionSetNaked( "mp_backlot_sh", 0 );
}
