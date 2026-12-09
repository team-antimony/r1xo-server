// Clean-room elevator entity handler (safe no-op on maps without elevator triggers).
// SPDX-License-Identifier: AGPL-3.0-or-later

init()
{
	level.elevators = [];
}

call_elevator( floor )
{
}

get_housing_mainframe()
{
	return undefined;
}

get_outer_leftdoor()
{
	return undefined;
}

get_outer_rightdoor()
{
	return undefined;
}
