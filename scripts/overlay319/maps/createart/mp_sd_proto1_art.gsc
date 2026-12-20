// CoDOL 1649370 official mp_sd_proto1 PvP fog (verified across 3 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 2111.19, 14134.2, 0.729412, 0.792157, 0.890197, 0.5, 0,
		0.89804, 0.89804, 0.850981, ( 0.405204, 1, 0.832407 ),
		0, 117.207, 1, 1, 15.8447, 69.5624 );
	VisionSetNaked( "mp_sd_proto1", 0 );
}
