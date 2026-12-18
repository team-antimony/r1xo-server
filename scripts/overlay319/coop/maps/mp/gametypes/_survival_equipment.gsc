// _survival_equipment -- the hooks the shipped 3.19 survival aitypes call.
//
// enemy_so_chemical threads watchThrows(); enemy_so_chemical_yellow threads
// watchActorGas(). Both are per-actor watchers for the retail gas/throwable
// systems. This server's actor path has no native gas or thrown-equipment
// surface yet (the same boundary that leaves humanoid actors without a native
// state backend), so the watchers end on death instead of inventing effects.
//
// SPDX-License-Identifier: AGPL-3.0-or-later
watchThrows()
{
	self endon( "death" );
	level endon( "game_ended" );

	for ( ;; )
		wait 1;
}

watchActorGas()
{
	self endon( "death" );
	level endon( "game_ended" );

	for ( ;; )
		wait 1;
}
