// r1xo independent 3.19 map-art wrapper for mp_streamline.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 4250.2, 47349.7, 0.117648, 0.121569, 0.215687, 0.485723, 0,
		0.886275, 0.886275, 0.815687, ( 0.11, -0.055, 0.03 ),
		0, 147.281, 1.1, 0.999999, 45.9144, 59.42 );
	VisionSetNaked( "mp_streamline", 0 );
}
