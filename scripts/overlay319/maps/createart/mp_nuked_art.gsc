// CoDOL 1649370 official mp_nuked PvP fog (verified across 37 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 555, 7253, 0.542157, 0.576471, 0.611765, 0.25, 0,
		1.0, 0.937255, 0.819608, ( -0.666079, -0.524775, 0.530048 ),
		40, 60, 1, 0.7, 60, 80 );
	VisionSetNaked( "mp_nuked", 0 );
}
