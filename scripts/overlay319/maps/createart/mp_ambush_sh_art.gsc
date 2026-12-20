// CoDOL 1649370 official mp_ambush_sh PvP fog (verified across 3 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 300, 4000, 0.741177, 0.62353, 0.505883, 0.705168, 0, 1, 58, 120 );
	VisionSetNaked( "mp_ambush_sh", 0 );
}
