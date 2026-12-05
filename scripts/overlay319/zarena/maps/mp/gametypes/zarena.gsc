// zarena -- the Zombie Arena (island) rules script.
//
// This is the script name the client contracts for: mp_playlists' zarena
// playlists carry `gametype zarena` / `script zarena` (13 of them in the
// shipped resource, including the za_island recruit/hero/unlimited trio at
// playlist ids 135/140/143), the client's g_gametype comparison is a
// case-insensitive fixed-length match against "zarena" with its own boolean
// (mutually exclusive with the "zsurv" flag), and the wave/skill HUD chain
// gates on that same boolean. The island map is za_island; its asset category
// is zarena, which is a distinct zone type from zm in the retained server
// (codol_gametype_policy in src/scr_vm_main.c) and therefore compiles this
// category root (scripts/codol/zarena/), never the zm one.
//
// SCOPE. This is the boot chain plus the wave/skill data contract: load,
// publish a gamestate, accept and spawn a player, do not fatally error, do not
// compile or precache anything multiplayer, and drive the wave dvars the
// client's HUD consumes. Zombie actor spawning, the five skill ladders, boss
// specials and the random events are the follow-on workstream; the wave table
// below carries the shipped recruit/hero/unlimited compositions extracted
// from the za_island zone so the follow-on work starts from real data.

main()
{
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_zarena::init();
}
