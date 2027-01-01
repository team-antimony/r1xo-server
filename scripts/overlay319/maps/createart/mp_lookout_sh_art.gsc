// r1xo independent 3.19 map-art wrapper for mp_lookout_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 3236.28, 594.997, 0.541177, 0.584314, 0.607844, 0.22836, 0,
		0.8, 0.839216, 0.850981, ( -0.408, 0.855, 0.318 ),
		0, 51.4445, 0.5599, 1, -71.6751, 82.6073 );
	VisionSetNaked( "mp_lookout_sh", 0 );
}
