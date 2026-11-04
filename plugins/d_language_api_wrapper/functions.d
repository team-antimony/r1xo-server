module functions;

import std.string;
import iw4ol.functions;
import misc;

int Plugin_Milliseconds() {
	return iw4ol.functions.Plugin_Milliseconds();
}

auto Plugin_GetPlayerUID(int slot)
{
	return iw4ol.functions.Plugin_GetPlayerUID(slot);
}

auto Plugin_GetPlayerName(int slot)
{
	char* rawname = iw4ol.functions.Plugin_GetPlayerName(slot);
	import std.conv : to;
	return fromStringz(rawname).to!string;
}

GUID Plugin_GetPlayerGUID(int slot)
{
	immutable(char)* erg = iw4ol.functions.Plugin_GetPlayerGUID(slot);
	GUID g;
	for(int i = 0; i < 32; i++)
		g[i] = *(erg+i);
	return g;
}

void Plugin_Printf(string str)
{
	iw4ol.functions.Plugin_Printf(str.toStringz());
}

void Plugin_Printf(string str, int i)
{
	iw4ol.functions.Plugin_Printf(str.toStringz(), i);
}

void Plugin_ChatPrintf(int slot, string str)
{
	iw4ol.functions.Plugin_ChatPrintf(slot, str.toStringz());
}

void Plugin_BoldPrintf(int slot, string str)
{
	iw4ol.functions.Plugin_BoldPrintf(slot, str.toStringz());
}

void Plugin_DropClient(int slot, string reason)
{
	iw4ol.functions.Plugin_DropClient(slot, reason.toStringz());
}

string Plugin_Cvar_GetString(string var)
{
	immutable(char)* arg = toStringz(var);
	immutable(char)* erg = iw4ol.functions.Plugin_Cvar_GetString(arg);
	return fromStringz(erg);
}

int Plugin_Cvar_VariableIntegerValue(string var)
{
	immutable(char)* arg = toStringz(var);
	return iw4ol.functions.Plugin_Cvar_VariableIntegerValue(arg);
}
/*
Mimi please fix
string Plugin_Cvar_VariableString(string var)
{
	immutable(char)* arg = toStringz(var);
	char* erg = iw4ol.functions.Plugin_Cvar_VariableString(arg);

	import std.conv;
	return fromStringz(erg).to!string;
}
*/
/*void Plugin_Cvar_SetString(string var, string val)
{
	import std.conv;
	iw4ol.functions.Plugin_Cvar_SetString(toStringz(var), toStringz(val));
}*/

void Plugin_Exec(string cmd)
{
	char* arg = cast(char*)toStringz(cmd);
	Plugin_Cbuf_AddText(arg);
}

void Plugin_Scr_AddString(string str)
{
	iw4ol.functions.Plugin_Scr_AddString(str.toStringz);
}

void Plugin_Scr_AddInt(int value)
{
	iw4ol.functions.Plugin_Scr_AddInt(value);
}

void PluginNotifyPlayer(int slot, ushort str, int args)
{
	iw4ol.server.gentity_t* ent = iw4ol.functions.Plugin_GetGentityForEntityNum(slot);
	iw4ol.functions.Plugin_Scr_Notify(ent, str, args);
}

/*void PluginNotifyLevel(ushort str, int args)
{
	iw4ol.functions.Plugin_Scr_Notify(str, args);
}*/

ushort Plugin_Scr_AllocString(string message)
{
	return iw4ol.functions.Plugin_Scr_AllocString(message.toStringz);
}

/*void PluginNotifyPlayer(int slot, ushort str, int args)
{
	iw4ol.server.gentity_t* ent = iw4ol.functions.Plugin_GetGentityForEntityNum(slot);
	iw4ol.functions.Plugin_Scr_Notify(ent, str, args);
}*/

/*void Plugin_Scr_NotifyLevel(ushort str, int numArgs)
{
	iw4ol.functions.Plugin_Scr_NotifyLevel(str, numArgs);
}*/

void Cvar_RegisterString(string variable, string value, string desc)
{
    iw4ol.functions.Plugin_Cvar_RegisterString(variable.toStringz,value.toStringz,0,desc.toStringz);
}
