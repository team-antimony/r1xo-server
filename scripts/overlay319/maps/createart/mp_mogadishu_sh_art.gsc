// CoDOL 1649370 official mp_mogadishu_sh PvP fog (verified across 5 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 3556.48, 1811.95, 0.811765, 0.74902, 0.635295, 0.291455, 0,
		0.49804, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 0, 0.0605098, -90, 180 );
	VisionSetNaked( "mp_mogadishu_sh", 0 );
}
