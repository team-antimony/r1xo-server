// aitype\enemy_so_noob -- the survival pistolero. The shipped 3.19 tree has no
// aitype for this classname (mp/survival_ai_types.csv row noob maps it to
// actor_enemy_so_noob); same _survival::setupActor contract, with the "noob"
// token for the AI table's pistol and health.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	self maps\mp\gametypes\_survival::setupActor( "noob", "body_work_civ_male_a" );
	self attach( "head_airport_a", "", true );
}

precache()
{
	maps\mp\gametypes\_survival::precacheActor( "noob", "body_work_civ_male_a" );
	precacheModel( "head_airport_a" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
