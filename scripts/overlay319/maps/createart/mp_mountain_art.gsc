// CoDOL 1649370 official mp_mountain PvP fog (verified across 28 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 383.829, 10310, 0.513726, 0.607844, 0.709804, 0.716601, 0,
		0.984314, 0.996079, 1, ( -0.0833936, 0.0864485, 0.0932777 ),
		0, 180, 1, 1, 40.4695, 80.4154 );
	VisionSetNaked( "mp_mountain", 0 );
}
