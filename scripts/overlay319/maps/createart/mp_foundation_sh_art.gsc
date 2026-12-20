// CoDOL 1649370 official mp_foundation_sh PvP fog (verified across 3 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 256, 5000, 0.49804, 0.341177, 0.203922, 0.757813, 0,
		0.662746, 0.517648, 0.235295, ( 0.09375, 0.078125, 0.21875 ),
		0, 88, 0.5, 1, 0, 80 );
	VisionSetNaked( "mp_foundation_sh", 0 );
}
