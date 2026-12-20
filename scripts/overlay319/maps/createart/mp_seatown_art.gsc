// CoDOL 1649370 official mp_seatown PvP fog (verified across 6 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 300, 19000, 0.741177, 0.847059, 0.870589, 0.875, 0,
		0.886275, 0.886275, 0.815687, ( -0.262385, -0.763411, 0.590218 ),
		0, 180, 1.01795, 0.999999, 45.2399, 90.7497 );
	VisionSetNaked( "mp_seatown", 0 );
}
