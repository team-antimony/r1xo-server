// CoDOL 1649370 official mp_mission_sh PvP fog (verified across 4 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 1024, 5000, 0.513726, 0.439216, 0.305883, 1, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 1, 0.695313, 66, 86 );
	VisionSetNaked( "mp_mission_sh", 0 );
}
