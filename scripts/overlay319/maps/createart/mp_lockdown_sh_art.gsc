// CoDOL 1649370 official mp_lockdown_sh PvP fog (verified across 4 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 690, 3378, 0.568628, 0.62353, 0.67451, 0.453, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 0, 0, 0, 90 );
	VisionSetNaked( "mp_lockdown_sh", 0 );
}
