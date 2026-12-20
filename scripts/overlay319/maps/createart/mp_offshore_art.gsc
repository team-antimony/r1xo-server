// CoDOL 1649370 official mp_offshore PvP fog (verified across 4 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 924, 16568, 0.792157, 0.729412, 0.462746, 0.382, 0,
		0.819608, 0.811765, 0.776471, ( -0.121023, -0.0223075, 0.396421 ),
		68.6327, 125.656, 1.1201, 0.917492, 60.4289, 86.8405 );
	VisionSetNaked( "mp_offshore", 0 );
}
