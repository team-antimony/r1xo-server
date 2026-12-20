// CoDOL 1649370 official mp_cha_quad PvP fog (verified across 24 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 1144.99, 8474.74, 0.839216, 0.850981, 0.870589, 0.48, 0, 0.88, 13, 86 );
	VisionSetNaked( "mp_cha_quad", 0 );
}
