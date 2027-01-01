// r1xo independent 3.19 map-art wrapper for mp_lockdown_sh.
// SPDX-License-Identifier: AGPL-3.0-or-later
#include maps\createart\_r1xo_fog;

main()
{
	r1_art_prepare();

	setExpFog( 690, 3378, 0.568628, 0.62353, 0.67451, 0.453, 0,
		0.501961, 0.501961, 0.501961, ( 0, 0, 0 ),
		0, 0, 0, 0, 0, 90 );
	VisionSetNaked( "mp_lockdown_sh", 0 );
}
