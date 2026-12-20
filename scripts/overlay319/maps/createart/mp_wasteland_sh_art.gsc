// CoDOL 1649370 official mp_wasteland_sh PvP fog (verified across 1 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 643, 9821, 0.921569, 0.937255, 0.984314, 0.148438, 0,
		1, 0.87451, 0.803922, ( 0, 0, 0 ),
		0, 55, 1.625, 0, 0, 54 );
	VisionSetNaked( "mp_wasteland_sh", 0 );
}
