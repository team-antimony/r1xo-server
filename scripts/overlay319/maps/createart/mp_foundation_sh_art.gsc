// r1xo independent 3.19 map-art wrapper for mp_foundation_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 256, 5000, 0.49804, 0.341177, 0.203922, 0.757813, 0,
		0.662746, 0.517648, 0.235295, ( 0.09375, 0.078125, 0.21875 ),
		0, 88, 0.5, 1, 0, 80 );
	VisionSetNaked( "mp_foundation_sh", 0 );
}
