// coop soldier animation script set: the 3.19 server's humanoid actor.
//
// Clean-room, category-clean minimal set matching the contract in
// codol_actor_scripts.cpp (nine <prefix>_init.._jump modules, every main()).
// The server registers no scripted-animation builtins (setanim/setanimknob/
// animscripted), so a soldier is oriented and parked exactly as the zm
// humanoid set is; the species row's native state backend is NULL. This
// module carries #using_animtree("generic_human"), which is what registers the
// server's generic_human tree for the species (as zombie_init.gsc does for the
// zombie row).
//
// SPDX-License-Identifier: AGPL-3.0-or-later
#using_animtree ("generic_human");

main()
{
	self endon( "killanimscript" );
}
