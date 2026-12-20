// CoDOL 1649370 official mp_mideast PvP fog (verified across 18 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 1100, 10000, 0.850981, 0.878432, 0.94902, 1, 0, 0, 0, 90 );
	VisionSetNaked( "mp_mideast", 0 );
}
