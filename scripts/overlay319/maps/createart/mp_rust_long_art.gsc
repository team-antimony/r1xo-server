// CoDOL 1649370 official mp_rust_long PvP fog (verified across 2 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 512, 2832, 0.54902, 0.466667, 0.380393, 0.5, 0, 1, 75, 80 );
	VisionSetNaked( "mp_rust_long", 0 );
}
