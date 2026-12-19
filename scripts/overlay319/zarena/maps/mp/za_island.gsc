// Clean-room za_island map entry point for r1xo-server 3.19.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	maps\mp\gametypes\ol_island_waves::configure();
	maps\mp\gametypes\ol_island_bosses::opening();
	maps\mp\gametypes\zarena::main();
}
