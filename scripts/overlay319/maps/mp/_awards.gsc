// Clean-room post-match accolades/awards hook module.
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.awards = [];
}

initStatAward( ref, value, record, isHigh )
{
	level.awards[ ref ] = spawnStruct();
}

addAwardWinner( ref, clientId )
{
}

assignAwards()
{
}

getKillstreakAwardRef( killstreak )
{
	return undefined;
}

highestWins( ref )
{
	return true;
}
