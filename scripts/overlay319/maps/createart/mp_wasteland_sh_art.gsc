// r1xo independent 3.19 map-art wrapper for mp_wasteland_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 643, 9821, 0.921569, 0.937255, 0.984314, 0.148438, 0,
		1, 0.87451, 0.803922, ( 0, 0, 0 ),
		0, 55, 1.625, 0, 0, 54 );
	VisionSetNaked( "mp_wasteland_sh", 0 );
}
