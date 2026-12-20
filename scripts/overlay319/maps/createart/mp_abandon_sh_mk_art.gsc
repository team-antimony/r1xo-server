// CoDOL 1649370 official mp_abandon_sh_mk PvP fog (verified across 2 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 531.024, 4571.55, 0.207844, 0.215687, 0.278432, 0.302374, 0,
		0.486275, 0.266667, 0.262746, ( 1, -0.746559, 0.105169 ),
		0.726707, 109.921, 1, 1, 72.5858, 87.6471 );
	VisionSetNaked( "mp_abandon_sh_mk", 0 );
}
