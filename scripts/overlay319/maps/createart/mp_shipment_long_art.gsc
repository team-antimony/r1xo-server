// CoDOL 1649370 official mp_shipment_long PvP fog (verified across 10 official .demo gamestates).
main()
{
	level.tweakfile = true;

	setDevDvar( "scr_fog_disable", "0" );

	setExpFog( 512, 5010, 0.509804, 0.588236, 0.658824, 0.09375, 0,
		0.741177, 0.721569, 0.631373, ( 0.611679, 0.747816, 0.258109 ),
		0, 120, 0.6875, 1, 70, 80 );
	VisionSetNaked( "mp_shipment_long", 0 );
}
