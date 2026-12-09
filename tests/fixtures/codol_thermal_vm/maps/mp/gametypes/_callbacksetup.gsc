CodeCallback_StartGameType()
{
    effect = loadFx("misc/thermal_beacon_inverted");
    PrecacheFxTeamThermal(effect, "J_Spine4");
    PrecacheFxTeamThermal(effect, "j_spine4");
    // Distinct diagnostic tag exercises an override, not model attachment rendering.
    PrecacheFxTeamThermal(effect, "r1xo_thermal_probe");
    PrecacheFxTeamThermal(effect, "R1XO_THERMAL_PROBE");
    effectConstant = tableLookup("mp/constConfigStrings_mp.csv", 1, "misc/thermal_beacon_inverted", 0);
    print("R1XO_THERMAL_EFFECT_CONSTANT=" + effectConstant + "\n");
    print("R1XO_THERMAL_VM_PASS\n");
}
CodeCallback_PlayerConnect() {}
CodeCallback_PlayerDisconnect() {}
CodeCallback_PlayerDamage() {}
CodeCallback_PlayerKilled() {}
CodeCallback_PlayerLastStand() {}
CodeCallback_ScriptCommand() {}
