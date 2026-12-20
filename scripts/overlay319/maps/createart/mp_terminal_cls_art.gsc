// CoDOL 1649370 official mp_terminal_cls PvP fog (verified across 20 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 510.545, 5560.9, 0.654902, 0.77255, 0.858824, 0.45, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 1, 0.460938, 44.5397, 86.3625 );
	VisionSetNaked( "mp_terminal_cls", 0 );
}
