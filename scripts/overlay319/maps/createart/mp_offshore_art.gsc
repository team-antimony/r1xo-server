// r1xo independent 3.19 map-art wrapper for mp_offshore.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 924, 16568, 0.792157, 0.729412, 0.462746, 0.382, 0,
		0.819608, 0.811765, 0.776471, ( -0.121023, -0.0223075, 0.396421 ),
		68.6327, 125.656, 1.1201, 0.917492, 60.4289, 86.8405 );
	VisionSetNaked( "mp_offshore", 0 );
}
