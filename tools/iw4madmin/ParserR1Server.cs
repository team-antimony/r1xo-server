#:package RaidMax.IW4MAdmin.SharedLibraryCore@2026.1.6.1

using System.Globalization;
using SharedLibraryCore;
using SharedLibraryCore.Interfaces;

/// <summary>
/// r1-server parser for IW4M-Admin (https://github.com/RaidMax/IW4M-Admin), modelled on its CoD4x parser:
/// r1-server answers rcon in CoD4x's formats. Copy this file into IW4M-Admin's Plugins folder and set
/// "RConParserVersion" and "EventParserVersion" of the server entry in IW4MAdminSettings.json to "r1-server".
///
/// Differences from the CoD4x parser:
///  - the player id column of status is the guid the game log uses: 16 hex digits for a player (the xuid its
///    connect carried), bot&lt;slot&gt; for a test client, so guids are read as hex
///  - weapons in K and D log lines can be composed gun names ("*a 47 21 153 0 39 ..."), which the stock
///    pattern rejects, so the weapon field takes anything up to the next ';'
/// </summary>
public class ParserR1Server : IParserDefinition
{
    public string Name => "r1-server Parser";

    public void Configure(IRConParser rconParser, IEventParser eventParser)
    {
        const string guid = @"(-?[A-Fa-f0-9_]{1,32}|bot[0-9]+|client[0-9]+|0)";
        const string team = @"(axis|allies|world|none|team\d+)?";

        var rcon = rconParser.Configuration;
        rcon.StatusHeader.Pattern =
            "num +score +ping +playerid +steamid +name +lastmsg +address +qport +rate *";
        rcon.Status.Pattern =
            @"^ *([0-9]+) +-?([0-9]+) +((?:[A-Z]+|[0-9]+)) +((?:[A-Fa-f0-9]{8,32})|bot[0-9]+|client[0-9]+|0) +([0-9]+) +(.{0,34}?)(?:\^7)? +([0-9]+) +(\d+\.\d+\.\d+.\d+\:-*\d{1,5}|0+.0+:-*\d{1,5}|loopback|bot) +(-*[0-9]+) +([0-9]+) *$";
        rcon.Status.AddMapping(ParserRegex.GroupType.RConName, 6);
        rcon.Status.AddMapping(ParserRegex.GroupType.RConIpAddress, 8);
        rcon.CommandPrefixes.RConResponse = "ÿÿÿÿprint\n";
        rcon.CommandPrefixes.Kick = "clientkick {0} \"{1}\"";
        rcon.CommandPrefixes.Ban = "clientkick {0} \"{1}\"";
        rcon.CommandPrefixes.TempBan = "tempbanclient {0} \"{1}\"";
        rcon.CommandPrefixes.Say = "say {0}";
        rcon.CommandPrefixes.Tell = "tell {0} {1}";

        rcon.Dvar.Pattern = @"^""(.+)"" is: ""(.+)?"" default: ""(.+)?"" info: ""(.+)?""$";
        rcon.Dvar.AddMapping(ParserRegex.GroupType.RConDvarLatchedValue, 2);
        rcon.Dvar.AddMapping(ParserRegex.GroupType.RConDvarDomain, 4);
        rcon.GuidNumberStyle = NumberStyles.HexNumber;
        rcon.NoticeLineSeparator = ". "; // one line per notice, as CoD4x
        rcon.DefaultRConPort = 28960;

        rconParser.Version = "r1-server";
        rconParser.GameName = Server.Game.IW4;

        var log = eventParser.Configuration;
        log.GameDirectory = "main";
        log.GuidNumberStyle = NumberStyles.HexNumber;
        log.Damage.Pattern =
            "^(D);" + guid + ";(-?[0-9]+);" + team + ";([^;]{1,32});" + guid + "?;(-?[0-9]+);" + team +
            ";([^;]{1,32})?;([^;]*);([0-9]+);((?:[A-Z]|_)+);((?:[a-z]|_)+)$";
        log.Kill.Pattern =
            "^(K);" + guid + ";(-?[0-9]+);" + team + ";([^;]{1,32});" + guid + "?;(-?[0-9]+);" + team +
            ";([^;]{1,32})?;([^;]*);([0-9]+);((?:[A-Z]|_)+);((?:[a-z]|_)+)$";
        eventParser.Version = "r1-server";
        eventParser.GameName = Server.Game.IW4;
        eventParser.URLProtocolFormat = "r1mod://{{ip}}:{{port}}";
    }
}
