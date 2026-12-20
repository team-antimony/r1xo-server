// CoDOL 1649370 official mp_bootleg_sh PvP fog (verified across 2 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 541, 5000, 0.509804, 0.560785, 0.568628, 1, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 0, 0, 0, 90 );
	VisionSetNaked( "mp_bootleg_sh", 0 );
}
