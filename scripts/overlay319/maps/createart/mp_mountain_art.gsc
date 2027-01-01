// r1xo independent 3.19 map-art wrapper for mp_mountain.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 383.829, 10310, 0.513726, 0.607844, 0.709804, 0.716601, 0,
		0.984314, 0.996079, 1, ( -0.0833936, 0.0864485, 0.0932777 ),
		0, 180, 1, 1, 40.4695, 80.4154 );
	VisionSetNaked( "mp_mountain", 0 );
}
