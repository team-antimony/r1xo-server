// aitype\enemy_so_rpg -- the survival RPG carrier. The shipped 3.19 tree has
// no aitype for this classname (mp/survival_ai_types.csv row rpg maps it to
// actor_enemy_so_rpg); this is the same _survival::setupActor contract as the
// shipped enemy_so_* files, with the "rpg" token so the AI table supplies the
// weapon and health. Body/head are the regular survivor's.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	self maps\mp\gametypes\_survival::setupActor( "rpg", "body_work_civ_male_a" );
	self attach( "head_airport_a", "", true );
}

precache()
{
	maps\mp\gametypes\_survival::precacheActor( "rpg", "body_work_civ_male_a" );
	precacheModel( "head_airport_a" );
}

spawner()
{
	self setSpawnerTeam( "axis" );
}
