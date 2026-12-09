CodeCallback_StartGameType()
{
    map = getMapCustom("map");
    environment = getMapCustom("environment");
    allies = getMapCustom("allieschar");
    print("R1XO_MAP_CUSTOM_ENV=" + environment + " ALLIES=" + allies + "\n");
    if(map == "mp_bog_sh" && environment != "" && allies != "" && getMapCustom("r1xo_absent_key") == "")
        print("R1XO_MAP_CUSTOM_VM_PASS\n");
    else
        print("R1XO_MAP_CUSTOM_VM_FAIL\n");
}
CodeCallback_PlayerConnect() {}
CodeCallback_PlayerDisconnect() {}
CodeCallback_PlayerDamage() {}
CodeCallback_PlayerKilled() {}
CodeCallback_PlayerLastStand() {}
CodeCallback_ScriptCommand() {}
