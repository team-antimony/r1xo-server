// r1xo independent 3.19 map-art wrapper for mp_raid.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 343.536, 36144.5, 0.639216, 0.709804, 0.776471, 0.138355, 0,
		0.886275, 0.886275, 0.815687, ( -0.262385, -0.763411, 0.590218 ),
		0, 180, 1.01795, 0.999999, 45.2399, 90.7497 );
	VisionSetNaked( "mp_raid", 0 );
}
