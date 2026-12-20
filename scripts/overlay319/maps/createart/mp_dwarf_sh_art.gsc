// CoDOL 1649370 official mp_dwarf_sh PvP fog (verified across 1 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 23100, 130513, 0.701961, 0.792157, 0.890197, 0.03047, 0,
		0.89804, 0.89804, 0.850981, ( 0.405204, 1, 0.832407 ),
		0, 117.207, 1, 1, 15.8447, 69.5624 );
	VisionSetNaked( "mp_dwarf_sh", 0 );
}
