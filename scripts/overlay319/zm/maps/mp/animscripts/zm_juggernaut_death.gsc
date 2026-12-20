// Clean-room zm_juggernaut_death wrapper.
// SPDX-License-Identifier: AGPL-3.0-or-later
main()
{
	self notSolid();
	self maps\mp\animscripts\zm_juggernaut::death();
}
