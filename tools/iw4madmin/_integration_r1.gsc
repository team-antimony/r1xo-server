// r1-server game functions for IW4M-Admin's Game Interface (https://github.com/RaidMax/IW4M-Admin).
//
// IW4M-Admin ships _integration_base.gsc and _integration_shared.gsc (the bus over the dvars sv_iw4madmin_in /
// sv_iw4madmin_out and the shared client commands) plus one script per game. This is the one for r1-server, written
// after its _integration_iw4x.gsc: the same commands, with r1-server's builtins where IW4x has its own.
//   - God / NoClip: r1-server's host commands (exec "god <slot>" / "noclip <slot>") instead of IW4x's God() and
//     clientflags
//   - IsTestClient: the player's isbot field
//   - PrintConsole: codolPrintLn
//   - the file bus (FileRead / FileWrite) is not offered; the bus stays on rcon, IW4M-Admin's default
//   - every command takes ( event, data ): the base script calls them all with both, and r1-server's script
//     engine rejects a call with more parameters than the function declares (IW4x allows it)
//   - IW4x's guid persistence in playerdata is left out: an r1-server guid is the player's stable xuid already
//
// Install: copy _integration_base.gsc and _integration_shared.gsc from IW4M-Admin's GameFiles/GameInterface and this
// file into <script root>/scripts/. r1-server's _r1_admin.gsc starts all three when sv_iw4madmin_integration is 1.

Init()
{
    thread Setup();
}

Setup()
{
    level endon( "game_ended" );
    waittillframeend;

    level waittill( level.notifyTypes.sharedFunctionsInitialized );
    level.eventBus.gamename = "IW4";

    scripts\_integration_base::RegisterLogger( ::Log2Console );

    level.overrideMethods[level.commonFunctions.getTotalShotsFired]                = ::GetTotalShotsFired;
    level.overrideMethods[level.commonFunctions.setDvar]                           = ::SetDvarIfUninitializedWrapper;
    level.overrideMethods[level.commonFunctions.isBot]                             = ::IsBotWrapper;
    level.overrideMethods[level.commonFunctions.getXuid]                           = ::GetXuidWrapper;
    level.overrideMethods[level.commonFunctions.changeTeam]                        = ::ChangeTeam;
    level.overrideMethods[level.commonFunctions.getTeamCounts]                     = ::CountPlayers;
    level.overrideMethods[level.commonFunctions.getMaxClients]                     = ::GetMaxClients;
    level.overrideMethods[level.commonFunctions.getTeamBased]                      = ::GetTeamBased;
    level.overrideMethods[level.commonFunctions.getClientTeam]                     = ::GetClientTeam;
    level.overrideMethods[level.commonFunctions.getClientKillStreak]               = ::GetClientKillStreak;
    level.overrideMethods[level.commonFunctions.backupRestoreClientKillStreakData] = ::BackupRestoreClientKillStreakData;
    level.overrideMethods[level.commonFunctions.waitTillAnyTimeout]                = ::WaitTillAnyTimeout;
    level.overrideMethods[level.commonFunctions.waittillNotifyOrTimeout]           = ::WaitillNotifyOrTimeoutWrapper;

    RegisterClientCommands();

    codolPrintLn( "r1 iw4madmin: game interface functions registered (bus over rcon)" );
    level notify( level.notifyTypes.gameFunctionsInitialized );

    if ( GetDvarInt( level.commonKeys.enabled ) != 1 )
    {
        return;
    }


}

RegisterClientCommands()
{
    scripts\_integration_base::AddClientCommand( "GiveWeapon",     true,  ::GiveWeaponImpl );
    scripts\_integration_base::AddClientCommand( "TakeWeapons",    true,  ::TakeWeaponsImpl );
    scripts\_integration_base::AddClientCommand( "SwitchTeams",    true,  ::TeamSwitchImpl );
    scripts\_integration_base::AddClientCommand( "Hide",           false, ::HideImpl );
    scripts\_integration_base::AddClientCommand( "Alert",          true,  ::AlertImpl );
    scripts\_integration_base::AddClientCommand( "Goto",           false, ::GotoImpl );
    scripts\_integration_base::AddClientCommand( "Kill",           true,  ::KillImpl );
    scripts\_integration_base::AddClientCommand( "SetSpectator",   true,  ::SetSpectatorImpl );
    scripts\_integration_base::AddClientCommand( "LockControls",   true,  ::LockControlsImpl );
    scripts\_integration_base::AddClientCommand( "PlayerToMe",     true,  ::PlayerToMeImpl );
    scripts\_integration_base::AddClientCommand( "NoClip",         false, ::NoClipImpl );
}

GetMaxClients()
{
    return level.maxClients;
}

GetTeamBased()
{
    return level.teamBased;
}

CountPlayers()
{
    return maps\mp\gametypes\_teams::CountPlayers();
}

GetClientTeam()
{
    if ( IsDefined( self.pers["team"] ) && self.pers["team"] == "allies" )
    {
        return "allies";
    }
    else if ( IsDefined( self.pers["team"] ) && self.pers["team"] == "axis" )
    {
        return "axis";
    }
    else
    {
        return "none";
    }
}

GetClientKillStreak()
{
    if ( !IsDefined( self.pers["cur_kill_streak"] ) )
    {
        return 0;
    }
    return int( self.pers["cur_kill_streak"] );
}

BackupRestoreClientKillStreakData( restore )
{
    if ( restore )
    {
        if ( !IsDefined( self.pers["killstreaks_backup"] ) )
        {
            return;
        }
        keys = getArrayKeys( self.pers["killstreaks_backup"] );
        for ( i = 0; i < keys.size; i++ )
        {
            self.pers["killstreaks"][keys[i]] = self.pers["killstreaks_backup"][keys[i]];
        }
    }
    else
    {
        self.pers["killstreaks_backup"] = [];
        if ( !IsDefined( self.pers["killstreaks"] ) )
        {
            return;
        }
        keys = getArrayKeys( self.pers["killstreaks"] );
        for ( i = 0; i < keys.size; i++ )
        {
            self.pers["killstreaks_backup"][keys[i]] = self.pers["killstreaks"][keys[i]];
        }
    }
}

WaitTillAnyTimeout( timeOut, string1, string2, string3, string4, string5 )
{
    return common_scripts\utility::waittill_any_timeout( timeOut, string1, string2, string3, string4, string5 );
}

ChangeTeam( team )
{
    switch ( team )
    {
        case "allies":
            self [[level.allies]]();
            break;

        case "axis":
            self [[level.axis]]();
            break;

        case "spectator":
            self [[level.spectator]]();
            break;
    }
}

GetTotalShotsFired()
{
    return maps\mp\_utility::getPlayerStat( "mostshotsfired" );
}

WaitillNotifyOrTimeoutWrapper( _notify, timeout )
{
    common_scripts\utility::waittill_notify_or_timeout( _notify, timeout );
}

Log2Console( logLevel, message )
{
    codolPrintLn( "[" + logLevel + "] " + message );
}

SetDvarIfUninitializedWrapper( dvar, value )
{
    SetDvarIfUninitialized( dvar, value );
}

GetXuidWrapper()
{
    return self GetGuid();
}

IsBotWrapper( client )
{
    return IsDefined( client.isbot ) && client.isbot;
}

// r1-server host commands (g_sv_cmds.c): they toggle, so the script keeps the state it asked for
ServerToggle( command )
{
    exec( command + " " + self getEntityNumber() );
}

//////////////////////////////////
// Command Implementations
/////////////////////////////////

GiveWeaponImpl( event, data )
{
    if ( !IsAlive( self ) )
    {
        return self.name + "^7 is not alive";
    }

    self IPrintLnBold( "You have been given a new weapon" );
    self GiveWeapon( data["weaponName"] );
    self SwitchToWeapon( data["weaponName"] );

    return self.name + "^7 has been given ^5" + data["weaponName"];
}

TakeWeaponsImpl( event, data )
{
    if ( !IsAlive( self ) )
    {
        return self.name + "^7 is not alive";
    }

    self TakeAllWeapons();
    self IPrintLnBold( "All your weapons have been taken" );

    return "Took weapons from " + self.name;
}

TeamSwitchImpl( event, data )
{
    if ( !IsAlive( self ) )
    {
        return self.name + "^7 is not alive";
    }

    team = level.allies;

    if ( self.team == "allies" )
    {
        team = level.axis;
    }

    self IPrintLnBold( "You are being team switched" );
    wait( 2 );
    self [[team]]();

    return self.name + "^7 switched to " + self.team;
}

LockControlsImpl( event, data )
{
    if ( !IsAlive( self ) )
    {
        return self.name + "^7 is not alive";
    }

    if ( !IsDefined ( self.isControlLocked ) )
    {
        self.isControlLocked = false;
    }

    if ( !self.isControlLocked )
    {
        self freezeControls( true );
        self ServerToggle( "god" );
        self Hide();

        info = [];
        info[ "alertType" ] = "Alert!";
        info[ "message" ] = "You have been frozen!";

        self AlertImpl( undefined, info );

        self.isControlLocked = true;

        return self.name + "\'s controls are locked";
    }
    else
    {
        self freezeControls( false );
        self ServerToggle( "god" );
        self Show();

        self.isControlLocked = false;

        return self.name + "\'s controls are unlocked";
    }
}

NoClipImpl( event, data )
{
    if ( !IsAlive( self ) )
    {
        self IPrintLnBold( "You are not alive" );
        return;
    }

    if ( !IsDefined ( self.isNoClipped ) )
    {
        self.isNoClipped = false;
    }

    if ( !self.isNoClipped )
    {
        self ServerToggle( "god" );
        self ServerToggle( "noclip" );
        self Hide();

        self.isNoClipped = true;

        self IPrintLnBold( "NoClip enabled" );
    }
    else
    {
        self ServerToggle( "god" );
        self ServerToggle( "noclip" );
        self Show();

        self.isNoClipped = false;

        self IPrintLnBold( "NoClip disabled" );
    }
}

HideImpl( event, data )
{
    if ( !IsAlive( self ) )
    {
        self IPrintLnBold( "You are not alive" );
        return;
    }

    if ( !IsDefined ( self.isHidden ) )
    {
        self.isHidden = false;
    }

    if ( !self.isHidden )
    {
        self ServerToggle( "god" );
        self Hide();

        self.isHidden = true;

        self IPrintLnBold( "Hide enabled" );
    }
    else
    {
        self ServerToggle( "god" );
        self Show();

        self.isHidden = false;

        self IPrintLnBold( "Hide disabled" );
    }
}

AlertImpl( event, data )
{
    self IPrintLnBold( "^1" + data["alertType"] + " ^7" + data["message"] );
    return "Sent alert to " + self.name;
}

GotoImpl( event, data )
{
    if ( IsDefined( event.target ) )
    {
        return self GotoPlayerImpl( event.target );
    }
    else
    {
        return self GotoCoordImpl( data );
    }
}

GotoCoordImpl( data )
{
    if ( !IsAlive( self ) )
    {
        self IPrintLnBold( "You are not alive" );
        return;
    }

    position = ( int( data["x"] ), int( data["y"] ), int( data["z"]) );
    self SetOrigin( position );
    self IPrintLnBold( "Moved to " + "("+ position[0] + "," + position[1] + "," + position[2] + ")" );
}

GotoPlayerImpl( target )
{
    if ( !IsAlive( target ) )
    {
        self IPrintLnBold( target.name + " is not alive" );
        return;
    }

    self SetOrigin( target GetOrigin() );
    self IPrintLnBold( "Moved to " + target.name );
}

PlayerToMeImpl( event, data )
{
    if ( !IsAlive( self ) )
    {
        return self.name + " is not alive";
    }

    self SetOrigin( event.origin GetOrigin() );
    return "Moved here " + self.name;
}

KillImpl( event, data )
{
    if ( !IsAlive( self ) )
    {
        return self.name + " is not alive";
    }

    self Suicide();
    self IPrintLnBold( "You were killed by an admin" );

    return "You killed " + self.name;
}

SetSpectatorImpl( event, data )
{
    if ( self.pers["team"] == "spectator" )
    {
        return self.name + " is already spectating";
    }

    self [[level.spectator]]();
    self IPrintLnBold( "You have been moved to spectator" );

    return self.name + " has been moved to spectator";
}
