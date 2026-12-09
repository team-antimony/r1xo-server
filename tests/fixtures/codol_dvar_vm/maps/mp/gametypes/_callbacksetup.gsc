CodeCallback_StartGameType()
{
    setDvar("r1xo_vector_fixture", "(-1.5, 20, 3)");
    a = getDvarVector("r1xo_vector_fixture");
    b = getDvarVector("r1xo_missing_vector_fixture", "4 5 6");
    if(a == (-1.5, 20, 3) && b == (4, 5, 6))
        print("R1XO_DVAR_VECTOR_VM_PASS\n");
    else
        print("R1XO_DVAR_VECTOR_VM_FAIL\n");
}
CodeCallback_PlayerConnect() {}
CodeCallback_PlayerDisconnect() {}
CodeCallback_PlayerDamage() {}
CodeCallback_PlayerKilled() {}
CodeCallback_PlayerLastStand() {}
CodeCallback_ScriptCommand() {}
