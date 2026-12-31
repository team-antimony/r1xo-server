// r1xo independent 3.19 map-art wrapper for mp_hardhat_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 67.9506, 3283.63, 0.505883, 0.419608, 0.380393, 0.680687, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 1, 0, 0, 90 );
	VisionSetNaked( "mp_hardhat_sh", 0 );
}
