// Build164 zarena KRAKEN (kaiju boss) — native species row "zombie_kaiju_boss".
//
// The map authors this as a plain actor spawner in
// zarena_addon_za_island.mapents:
//     classname  actor_zombie_kaiju_boss
//     model      za_island_zombieboss_kaiju
//     spawnflags 7            (spawner, same authoring as crab/juggernaut)
//     origin     -13592 -192 -60
//     targetname zombie_kaiju_boss
// so retail drove it through an aitype, exactly like the crab and the heavy.
// This is that aitype.
//
// Tree: the island ships animtrees/zombie_kaiju.atr, and the client's 4th
// actor composition slot is named "zombie_arena" (measured from
// codoMP_client_shipRetail; the four names are generic_human / dog /
// zombie_dog / zombie_arena). The clips this species plays are the shipped
// zom_kaiju_* set, declared in that .atr.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	self.animTree = "zombie_kaiju.atr";
	self.team = "axis";
	self.type = "zombie_kaiju_boss";
	self.zarena_boss_species = true;
	self.health = 5000;              // research-note test value, not retail
	self.weapon = "";
	self.secondaryweapon = "";
	self.sidearm = "";
	self.grenadeWeapon = "";
	self.grenadeAmmo = 0;
	self.csvInclude = "";
	if ( codol_isModelMounted( "za_island_zombieboss_kaiju" ) )
		self setModel( "za_island_zombieboss_kaiju" );
	self setEngagementMinDist( 0, 0 );
	self setEngagementMaxDist( 0, 0 );   // holds its authored waterline
}

spawner()
{
	self setspawnerteam( "axis" );
}

precache()
{
	if ( !codol_isModelMounted( "za_island_zombieboss_kaiju" ) )
		return;
	precacheModel( "za_island_zombieboss_kaiju" );
	precacheMpAnim( "zom_kaiju_idle" );
	precacheMpAnim( "zom_kaiju_intro" );
	precacheMpAnim( "zom_kaiju_intro_loop" );
	precacheMpAnim( "zom_kaiju_intro_p2" );
	precacheMpAnim( "zom_kaiju_atk_swipe" );
	precacheMpAnim( "zom_kaiju_atk_breath" );
	precacheMpAnim( "zom_kaiju_atk_breath_l" );
	precacheMpAnim( "zom_kaiju_atk_breath_r" );
	precacheMpAnim( "zom_kaiju_atk_rockthrow" );
	precacheMpAnim( "zom_kaiju_atk_slam_start" );
	precacheMpAnim( "zom_kaiju_atk_slam_hold_loop" );
	precacheMpAnim( "zom_kaiju_atk_slam_left" );
	precacheMpAnim( "zom_kaiju_atk_slam_mid" );
	precacheMpAnim( "zom_kaiju_atk_slam_right" );
	precacheMpAnim( "zom_kaiju_atk_slam_end" );
	precacheMpAnim( "zom_kaiju_outro" );
}
