// za_coliseum gametype entry script (resolved via zarena/coliseum/ overlay).
// Keeps za_island's _zarena.gsc and island boss/crab/wraith animscripts
// completely out of za_coliseum's compile and animtree closure.
// SPDX-License-Identifier: AGPL-3.0-or-later

main()
{
	maps\mp\gametypes\_callbacksetup::SetupCallbacks();
	maps\mp\gametypes\_zarena_coliseum::init();
}
