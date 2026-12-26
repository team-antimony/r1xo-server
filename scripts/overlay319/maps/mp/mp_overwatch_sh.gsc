// SPDX-License-Identifier: AGPL-3.0-or-later
// Project MP initialization using this map's mounted effect definitions.
// The level wrapper is project code; the effect script remains in its Zone.
// Mode-specific attacking roles and map presentation require separate evidence.
main()
{
    maps\mp\mp_overwatch_sh_fx::main();
    maps\createart\mp_overwatch_sh_art::main();
    maps\mp\_load::main();

    game["attackers"] = "allies";
    game["defenders"] = "axis";
}
