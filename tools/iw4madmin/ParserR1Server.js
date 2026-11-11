// r1-server parser for IW4M-Admin (https://github.com/RaidMax/IW4M-Admin), for releases that load script plugins as
// JavaScript (2026.2.4.1 and earlier); ParserR1Server.cs is the same parser for the C# plugin format.
// Modelled on the CoD4x parser that ships with IW4M-Admin: r1-server answers rcon in CoD4x's formats.
//
// Copy into IW4M-Admin's Plugins folder and set "RConParserVersion" and "EventParserVersion" of the server entry in
// Configuration/IW4MAdminSettings.json to "r1-server".
//
// Differences from the CoD4x parser:
//  - status' player id column is the guid of the game log: 16 hex digits for a player (the xuid of its connect),
//    bot<slot> for a test client, so guids are read as hex
//  - the weapon of a K or D log line can be a composed gun name ("*a 47 21 153 0 39 ..."), which the stock pattern
//    rejects, so the weapon field takes anything up to the next ';'
//  - status prints a name followed by "^7" (back to white), the game log prints it without: the "^7" is left out of
//    the status name, or IW4M-Admin takes "yulia^7" and "yulia" for two players and announces a leave and a join
//    every few seconds (seen 2026-11-11, which also inflated the connection count)

var rconParser;
var eventParser;

var plugin = {
    author: 'r1-server',
    version: 1.0,
    name: 'r1-server Parser',
    isParser: true,

    onEventAsync: function (gameEvent, server) {
    },

    onLoadAsync: function (manager) {
        var guid = '(-?[A-Fa-f0-9_]{1,32}|bot[0-9]+|client[0-9]+|0)';
        var team = '(axis|allies|world|none|team\\d+)?';

        rconParser = manager.GenerateDynamicRConParser(this.name);
        eventParser = manager.GenerateDynamicEventParser(this.name);

        rconParser.Configuration.StatusHeader.Pattern = 'num +score +ping +playerid +steamid +name +lastmsg +address +qport +rate *';
        rconParser.Configuration.Status.Pattern = '^ *([0-9]+) +-?([0-9]+) +((?:[A-Z]+|[0-9]+)) +((?:[A-Fa-f0-9]{8,32})|bot[0-9]+|client[0-9]+|0) +([0-9]+) +(.{0,34}?)(?:\\^7)? +([0-9]+) +(\\d+\\.\\d+\\.\\d+.\\d+\\:-*\\d{1,5}|0+.0+:-*\\d{1,5}|loopback|bot) +(-*[0-9]+) +([0-9]+) *$';
        rconParser.Configuration.Status.AddMapping(104, 6); // RConName
        rconParser.Configuration.Status.AddMapping(105, 8); // RConIPAddress
        rconParser.Configuration.CommandPrefixes.RConResponse = '\xff\xff\xff\xffprint\n';
        rconParser.Configuration.CommandPrefixes.Kick = 'clientkick {0} "{1}"';
        rconParser.Configuration.CommandPrefixes.Ban = 'clientkick {0} "{1}"';
        rconParser.Configuration.CommandPrefixes.TempBan = 'tempbanclient {0} "{1}"';
        rconParser.Configuration.CommandPrefixes.Say = 'say {0}';
        rconParser.Configuration.CommandPrefixes.Tell = 'tell {0} {1}';

        rconParser.Configuration.Dvar.Pattern = '^"(.+)" is: "(.+)?" default: "(.+)?" info: "(.+)?"$';
        rconParser.Configuration.Dvar.AddMapping(109, 2); // DVAR latched value
        rconParser.Configuration.Dvar.AddMapping(110, 4); // dvar info
        rconParser.Configuration.GuidNumberStyle = 515; // HexNumber
        rconParser.Configuration.NoticeLineSeparator = '. '; // one line per notice, as CoD4x
        rconParser.Configuration.DefaultRConPort = 28960;
        rconParser.Version = 'r1-server';
        rconParser.GameName = 2; // IW4

        eventParser.Configuration.GameDirectory = 'main';
        eventParser.Configuration.GuidNumberStyle = 515; // HexNumber
        eventParser.Configuration.Damage.Pattern = '^(D);' + guid + ';(-?[0-9]+);' + team + ';([^;]{1,32});' + guid + '?;(-?[0-9]+);' + team + ';([^;]{1,32})?;([^;]*);([0-9]+);((?:[A-Z]|_)+);((?:[a-z]|_)+)$';
        eventParser.Configuration.Kill.Pattern = '^(K);' + guid + ';(-?[0-9]+);' + team + ';([^;]{1,32});' + guid + '?;(-?[0-9]+);' + team + ';([^;]{1,32})?;([^;]*);([0-9]+);((?:[A-Z]|_)+);((?:[a-z]|_)+)$';
        eventParser.Version = 'r1-server';
        eventParser.GameName = 2; // IW4
        eventParser.URLProtocolFormat = 'r1mod://{{ip}}:{{port}}';
    },

    onUnloadAsync: function () {
    },

    onTickAsync: function (server) {
    }
};
