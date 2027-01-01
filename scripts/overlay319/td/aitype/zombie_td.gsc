// Clean-room Tower Defence (td) zombie aitype for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	self.type = "td_zombie";
	self.team = "axis";
	self.health = 150;
	self.maxhealth = 150;
	self.meleeattackdist = 64;
	self.weapon = "";
	self.primaryweapon = "";
	self.secondaryweapon = "";
	self.sidearm = "";
	self.grenadeweapon = "";
	self.grenadeammo = 0;
	self.voice = "american";
	if ( codol_isModelMounted( "body_zombie_civ_urban_male_01" ) )
		self setModel( "body_zombie_civ_urban_male_01" );
	else if ( codol_isModelMounted( "body_zombie_civ_female_01" ) )
		self setModel( "body_zombie_civ_female_01" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}

precache()
{
	if ( codol_isModelMounted( "body_zombie_civ_urban_male_01" ) )
		precacheModel( "body_zombie_civ_urban_male_01" );
	if ( codol_isModelMounted( "body_zombie_civ_female_01" ) )
		precacheModel( "body_zombie_civ_female_01" );
}
