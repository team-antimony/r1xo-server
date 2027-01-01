// r1xo independent 3.19 map-art wrapper for mp_qadeem_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 1886.38, 5665.2, 0.627451, 0.717648, 0.745099, 0.2445, 0,
		0.839216, 0.690197, 0.568628, ( 0.7875, -0.5897, 0.179 ),
		40.0377, 72.0691, 0.524, 0, 0, 90 );
	VisionSetNaked( "mp_qadeem_sh", 0 );
}
