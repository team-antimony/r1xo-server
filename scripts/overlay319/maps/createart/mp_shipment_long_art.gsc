// r1xo independent 3.19 map-art wrapper for mp_shipment_long.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 512, 5010, 0.509804, 0.588236, 0.658824, 0.09375, 0,
		0.741177, 0.721569, 0.631373, ( 0.611679, 0.747816, 0.258109 ),
		0, 120, 0.6875, 1, 70, 80 );
	VisionSetNaked( "mp_shipment_long", 0 );
}
