// SPDX-License-Identifier: AGPL-3.0-or-later
// Category-isolated r1-server entry point for zarena matches.
// Intentionally omits MP-only overlay modules so zarena never compiles the
// multiplayer gamelogic/damage/weapons chain.

init()
{
	if ( isDefined( level.r1MainStarted ) )
		return;
	level.r1MainStarted = true;
	maps\mp\gametypes\_r1xo_motd::init();
}
