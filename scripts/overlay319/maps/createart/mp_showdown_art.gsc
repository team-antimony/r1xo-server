// CoDOL 1649370 official mp_showdown PvP fog (verified across 4 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 512, 2952, 0.62353, 0.596079, 0.517648, 1, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 1, 0.734375, 18, 90 );
	VisionSetNaked( "mp_showdown", 0 );
}
