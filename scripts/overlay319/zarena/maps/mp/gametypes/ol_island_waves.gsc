// Clean-room Zarena wave schedule for za_island (uses C host recorder builtins).
// SPDX-License-Identifier: AGPL-3.0-or-later

configure()
{
	campaignwaves( 6 );
	beachwave( 6, 2, 120 );
	beachwave( 8, 2, 160 );
	beachwave( 10, 1, 210 );
	beachwave( 12, 1, 270 );
	beachwave( 14, 1, 340 );
	beachwave( 16, 1, 420 );

	beachspecial( 2, "dog" );
	beachspecial( 3, "goliath" );
	beachspecial( 4, "keggernaut" );
	beachspecial( 5, "cannoneer" );
	beachspecial( 6, "wraith" );
}
