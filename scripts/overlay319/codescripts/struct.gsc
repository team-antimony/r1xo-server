// Clean-room engine script_struct registry.
// SPDX-License-Identifier: AGPL-3.0-or-later

initstructs()
{
	level.struct = [];
}

createstruct()
{
	s = spawnstruct();
	level.struct[ level.struct.size ] = s;
	return s;
}
