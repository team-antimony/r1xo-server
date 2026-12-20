// CoDOL 1649370 official mp_raid PvP fog (verified across 11 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 343.536, 36144.5, 0.639216, 0.709804, 0.776471, 0.138355, 0,
		0.886275, 0.886275, 0.815687, ( -0.262385, -0.763411, 0.590218 ),
		0, 180, 1.01795, 0.999999, 45.2399, 90.7497 );
	VisionSetNaked( "mp_raid", 0 );
}
