// aitype\enemy_so_claymore -- the survival claymore planter. The shipped 3.19
// tree has no aitype for this classname (mp/survival_ai_types.csv row claymore
// maps it to actor_enemy_so_claymore); same _survival::setupActor contract,
// with the "claymore" token for the AI table's weapon and health.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	self maps\mp\gametypes\_survival::setupActor( "claymore", "body_airborne_assault_a" );
	self attach( "head_airport_a", "", true );
}

precache()
{
	maps\mp\gametypes\_survival::precacheActor( "claymore", "body_airborne_assault_a" );
	precacheModel( "head_airport_a" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
