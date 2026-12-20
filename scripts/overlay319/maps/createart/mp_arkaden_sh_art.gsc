// CoDOL 1649370 official mp_arkaden_sh PvP fog (verified across 2 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 1550, 13965, 0.631373, 0.69804, 0.721569, 0.264091, 0,
		0.850981, 0.741177, 0.611765, ( 0.230612, 0.972645, 0.0277892 ),
		0, 69, 0.96, 0, 0, 90 );
	VisionSetNaked( "mp_arkaden_sh", 0 );
}
